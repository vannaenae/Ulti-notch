import AppKit
import CryptoKit
import NotchCore

/// Liked Songs. Spotify lets other apps change them only through its web service, so this needs
/// a sign-in and the ID of a Spotify developer app. Contacts Spotify only once connected.
@MainActor
public final class SpotifyService: ServiceLifecycle {
    public static let key = ServiceKey<SpotifyService>("spotify")
    public static let clientIDKey = "spotify.clientID"
    /// Register this in the Spotify developer dashboard. With PKCE the port may differ.
    public static let redirect = "http://127.0.0.1:8000/callback"

    public enum Failure: Error, Equatable { case signedOut, cancelled, message(String) }

    private struct Account: Codable {
        var clientID: String
        var access: String
        var refresh: String
        var expires: Date
    }

    private var account: Account?
    private var callback: SignInCallback?
    private var refreshing: Task<Void, any Error>?

    public init() {}

    public func start() { account = TokenStore.spotify.load().flatMap { try? JSONDecoder().decode(Account.self, from: $0) } }

    public func stop() {
        callback?.cancel()
        account = nil
    }

    public var isConnected: Bool { account != nil }

    public func disconnect() {
        refreshing?.cancel()
        TokenStore.spotify.save(nil)
        account = nil
    }

    public func isLiked(_ track: String) async throws -> Bool {
        let data = try await send(Self.request("GET", "me/library/contains", track))
        return (try? JSONDecoder().decode([Bool].self, from: data))?.first ?? false
    }

    public func setLiked(_ liked: Bool, _ track: String) async throws {
        _ = try await send(Self.request(liked ? "PUT" : "DELETE", "me/library", track))
    }

    nonisolated static func request(_ method: String, _ path: String, _ track: String) -> URLRequest {
        var url = URLComponents(string: "https://api.spotify.com/v1/\(path)")!
        url.queryItems = [URLQueryItem(name: "uris", value: track)]
        var request = URLRequest(url: url.url!, timeoutInterval: 15)
        request.httpMethod = method
        return request
    }

    private func send(_ request: URLRequest, isRetry: Bool = false) async throws -> Data {
        guard let account else { throw Failure.signedOut }
        if isRetry || account.expires < Date().addingTimeInterval(30) {
            // Each refresh token works once. So requests share one task, which goes on if the song
            // changes: a new token that never arrived would mean connecting again.
            if refreshing == nil {
                refreshing = Task {
                    defer { refreshing = nil }
                    try await requestToken(["grant_type": "refresh_token", "refresh_token": account.refresh], clientID: account.clientID, oldRefresh: account.refresh)
                }
            }
            try await refreshing?.value
        }
        var signed = request
        signed.setValue("Bearer \(self.account?.access ?? "")", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: signed)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return data
        case 401 where !isRetry: return try await send(request, isRetry: true)
        case 401:
            disconnect()
            throw Failure.signedOut
        case 403: throw Failure.message("Spotify refused. The developer app needs Premium, and your account on its user list.")
        case 429: throw Failure.message("Spotify is busy. Try again in a moment.")
        case let status: throw Failure.message("Spotify answered with error \(status)")
        }
    }

    // MARK: Sign in (PKCE, on Spotify's own page)

    public func connect(clientID: String) async throws {
        let clientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isClientID(clientID) else { throw Failure.message("A client ID is 32 letters and numbers.") }
        callback?.cancel()
        let callback = try SignInCallback()
        self.callback = callback
        defer { callback.cancel() }
        let redirect = "http://127.0.0.1:\(try await callback.start())/callback"
        let verifier = GranolaService.random(), state = GranolaService.random()
        var page = URLComponents(string: "https://accounts.spotify.com/authorize")!
        page.queryItems = [
            URLQueryItem(name: "response_type", value: "code"), URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "scope", value: "user-library-read user-library-modify"),
            URLQueryItem(name: "redirect_uri", value: redirect), URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: GranolaService.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        guard let url = page.url, NSWorkspace.shared.open(url) else { throw Failure.message("Couldn't open the browser") }
        let answer: [String: String]
        do { answer = try await callback.wait() } catch { throw Failure.cancelled }
        guard answer["state"] == state, let code = answer["code"] else { throw Failure.cancelled }
        try await requestToken(["grant_type": "authorization_code", "code": code, "redirect_uri": redirect, "code_verifier": verifier], clientID: clientID, oldRefresh: nil)
    }

    nonisolated static func isClientID(_ text: String) -> Bool { text.count == 32 && text.allSatisfy { $0.isASCII && $0.isHexDigit } }

    private func requestToken(_ fields: [String: String], clientID: String, oldRefresh: String?) async throws {
        var form = URLComponents()
        form.queryItems = fields.merging(["client_id": clientID]) { a, _ in a }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpBody = Data((form.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let reply = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard status == 200, let access = reply["access_token"] as? String, let refresh = reply["refresh_token"] as? String ?? oldRefresh else {
            // Refused, as opposed to Spotify having a bad moment.
            if oldRefresh != nil, status == 400 || status == 401 {
                disconnect()
                throw Failure.signedOut
            }
            throw Failure.message("Spotify answered with error \(status)")
        }
        let account = Account(clientID: clientID, access: access, refresh: refresh, expires: Date().addingTimeInterval((reply["expires_in"] as? NSNumber)?.doubleValue ?? 3600))
        self.account = account
        TokenStore.spotify.save(try? JSONEncoder().encode(account))
    }
}
