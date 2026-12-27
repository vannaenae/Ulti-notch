import AppKit
import CryptoKit
import Network
import NotchCore
import Security

/// Reads the user's meeting notes from Granola's MCP server.
///
/// Sign-in happens in the browser on Granola's own page. The app only keeps the resulting
/// token, in the Keychain. It asks for notes when the page is opened, never in the background.
@MainActor
public final class GranolaService: ServiceLifecycle {
    public static let key = ServiceKey<GranolaService>("granola")

    public enum Failure: Error { case signedOut, cancelled, server(String) }

    private static let server = URL(string: "https://mcp.granola.ai/mcp")!

    private struct Account: Codable {
        var clientID: String
        var tokenEndpoint: URL
        var access: String
        var refresh: String?
        var expires: Date
    }

    private var account: Account?
    private var session: String?
    private var requestID = 0
    private var callback: SignInCallback?
    private var refreshing: Task<Void, any Error>?

    public init() {}

    public func start() { account = TokenStore.granola.load().flatMap { try? JSONDecoder().decode(Account.self, from: $0) } }

    public func stop() {
        callback?.cancel()
        account = nil
        session = nil
    }

    public var isSignedIn: Bool { account != nil }

    public func signOut() {
        refreshing?.cancel()
        TokenStore.granola.save(nil)
        account = nil
        session = nil
    }

    // MARK: Notes

    public func meetings() async throws -> [MeetingNote] {
        let from = Date().addingTimeInterval(-30 * 86_400), format = ISO8601DateFormatter()
        let reply = try await call("search_meetings", ["from_date": format.string(from: from), "to_date": format.string(from: Date()), "limit": 20, "max_participants": 0])
        return MeetingNote.list(from: reply)
    }

    public func notes(for id: String) async throws -> [NoteLine] {
        MeetingNote.lines(from: try await call("get_meetings", ["meeting_ids": [id], "attachments": "none", "max_participants": 0]))
    }

    /// Opens a new note in the Granola app, which is where recording happens.
    public static func startNote() -> Bool {
        URL(string: "granola://new-document?creation_source=ulti-notch").map { NSWorkspace.shared.open($0) } ?? false
    }

    // MARK: Requests

    private func call(_ tool: String, _ arguments: [String: Any]) async throws -> String {
        let hadSession = session != nil
        if session == nil {
            _ = try await send("initialize", ["protocolVersion": "2025-06-18", "capabilities": [String: Any](), "clientInfo": ["name": "UltiNotch", "version": "1"]])
            _ = try await send("notifications/initialized", nil)
        }
        let data: Data, id: Int
        do {
            (data, id) = try await send("tools/call", ["name": tool, "arguments": arguments])
        } catch Failure.server where hadSession && session == nil {
            // The session had run out, for example overnight. Once more, with a new one.
            return try await call(tool, arguments)
        }
        do { return try MCPReply.text(from: data, id: id) } catch let error as MCPReply.Failure { throw Failure.server(error.message) }
    }

    private func send(_ method: String, _ params: [String: Any]?, isRetry: Bool = false) async throws -> (Data, Int) {
        let token = try await accessToken(forceRefresh: isRetry)
        var body: [String: Any] = ["jsonrpc": "2.0", "method": method]
        requestID += 1
        let id = requestID
        if let params {
            body["params"] = params
            body["id"] = id
        }
        var request = URLRequest(url: Self.server, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let session, !session.isEmpty { request.setValue(session, forHTTPHeaderField: "Mcp-Session-Id") }
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        switch http?.statusCode ?? 0 {
        case 200..<300:
            // Servers without sessions send no header; the empty string marks "introduced".
            if method == "initialize" { session = http?.value(forHTTPHeaderField: "Mcp-Session-Id") }
            if method == "notifications/initialized", session == nil { session = "" }
            return (data, id)
        case 401 where !isRetry:
            return try await send(method, params, isRetry: true)
        case 401:
            signOut()
            throw Failure.signedOut
        case let status:
            // An expired session is forgotten here, so the next try starts a new one.
            session = nil
            throw Failure.server("Granola answered with error \(status)")
        }
    }

    private func accessToken(forceRefresh: Bool) async throws -> String {
        guard let account else { throw Failure.signedOut }
        guard forceRefresh || account.expires < Date().addingTimeInterval(30) else { return account.access }
        guard let refresh = account.refresh else { signOut(); throw Failure.signedOut }
        // Each refresh token works once. So requests share one task, which goes on if the page
        // closes: a new token that never arrived would mean signing in again.
        if refreshing == nil {
            refreshing = Task {
                defer { refreshing = nil }
                try await requestToken(["grant_type": "refresh_token", "refresh_token": refresh], clientID: account.clientID, endpoint: account.tokenEndpoint, oldRefresh: refresh)
            }
        }
        do {
            try await refreshing?.value
        } catch Failure.server { // Refused, as opposed to being offline.
            signOut()
            throw Failure.signedOut
        }
        return self.account?.access ?? ""
    }

    // MARK: Sign in (OAuth 2.1 with PKCE and automatic client registration)

    public func signIn() async throws {
        callback?.cancel()
        let resource = (try? await fetch(URL(string: "https://mcp.granola.ai/.well-known/oauth-protected-resource")!)) ?? [:]
        let issuer = (resource["authorization_servers"] as? [String])?.first ?? "https://mcp-auth.granola.ai"
        let metadata = try await fetch(try Self.secureURL(issuer + (issuer.hasSuffix("/") ? "" : "/") + ".well-known/oauth-authorization-server"))
        let authorize = try Self.secureURL(metadata["authorization_endpoint"])
        let token = try Self.secureURL(metadata["token_endpoint"])
        let register = try Self.secureURL(metadata["registration_endpoint"])

        let callback = try SignInCallback()
        self.callback = callback
        defer { callback.cancel() }
        let redirect = "http://localhost:\(try await callback.start())/callback"

        let client = try await fetch(register, json: [
            "client_name": "UltiNotch", "redirect_uris": [redirect], "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"], "token_endpoint_auth_method": "none",
        ])
        guard let clientID = client["client_id"] as? String else { throw Failure.server("Granola refused the sign-in request") }

        let verifier = Self.random(), state = Self.random()
        var scopes = resource["scopes_supported"] as? [String] ?? []
        if (metadata["scopes_supported"] as? [String])?.contains("offline_access") == true, !scopes.contains("offline_access") { scopes.append("offline_access") }
        var page = URLComponents(url: authorize, resolvingAgainstBaseURL: false)!
        page.queryItems = (page.queryItems ?? []) + [
            URLQueryItem(name: "response_type", value: "code"), URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirect), URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))),
            URLQueryItem(name: "code_challenge_method", value: "S256"), URLQueryItem(name: "resource", value: Self.server.absoluteString),
        ] + (scopes.isEmpty ? [] : [URLQueryItem(name: "scope", value: scopes.joined(separator: " "))])
        guard let url = page.url, NSWorkspace.shared.open(url) else { throw Failure.server("Couldn't open the browser") }

        let answer = try await callback.wait()
        guard answer["state"] == state, let code = answer["code"] else { throw Failure.cancelled }
        try await requestToken(["grant_type": "authorization_code", "code": code, "redirect_uri": redirect, "code_verifier": verifier],
                               clientID: clientID, endpoint: token, oldRefresh: nil)
        // Only here: a refreshed token carries on with the session it has.
        session = nil
    }

    private func requestToken(_ fields: [String: String], clientID: String, endpoint: URL, oldRefresh: String?) async throws {
        let form = fields.merging(["client_id": clientID, "resource": Self.server.absoluteString]) { a, _ in a }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let body = form.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&")
        let reply = try await fetch(endpoint, body: Data(body.utf8), type: "application/x-www-form-urlencoded")
        guard let access = reply["access_token"] as? String else { throw Failure.server("Granola sent no token") }
        let account = Account(clientID: clientID, tokenEndpoint: endpoint, access: access, refresh: reply["refresh_token"] as? String ?? oldRefresh,
                              expires: Date().addingTimeInterval((reply["expires_in"] as? NSNumber)?.doubleValue ?? 3600))
        self.account = account
        TokenStore.granola.save(try? JSONEncoder().encode(account))
    }

    private func fetch(_ url: URL, json: [String: Any]) async throws -> [String: Any] {
        try await fetch(url, body: JSONSerialization.data(withJSONObject: json), type: "application/json")
    }

    private func fetch(_ url: URL, body: Data? = nil, type: String? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: url, timeoutInterval: 20)
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue(type, forHTTPHeaderField: "Content-Type")
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            // A server fault is not a refusal, so it must not sign anyone out.
            if status >= 500 { throw URLError(.badServerResponse) }
            throw Failure.server("Granola answered with error \(status)")
        }
        return object
    }

    /// Endpoints come from the network, so never follow one that isn't encrypted.
    nonisolated static func secureURL(_ value: Any?) throws -> URL {
        guard let text = value as? String, let url = URL(string: text), url.scheme == "https", url.host != nil else { throw Failure.server("Granola's sign-in has changed") }
        return url
    }

    static func random() -> String { base64URL(Data(SymmetricKey(size: .bits256).withUnsafeBytes { Array($0) })) }

    nonisolated static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// Listens on this Mac only, for the one page load that ends a browser sign-in.
@MainActor
final class SignInCallback {
    private let listener: NWListener
    private var ready: CheckedContinuation<UInt16, any Error>?
    private var answer: CheckedContinuation<[String: String], any Error>?

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        listener = try NWListener(using: parameters)
    }

    func start() async throws -> UInt16 {
        listener.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch state {
                case .ready: self.ready?.resume(returning: self.listener.port?.rawValue ?? 0)
                case .failed(let error): self.ready?.resume(throwing: error)
                default: return
                }
                self.ready = nil
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.accept(connection) }
        }
        return try await withCheckedThrowingContinuation {
            ready = $0
            listener.start(queue: .main)
        }
    }

    /// Gives up after five minutes, in case the browser tab was simply closed.
    func wait() async throws -> [String: String] {
        let timeout = Task { [weak self] in
            try await Task.sleep(for: .seconds(300))
            self?.cancel()
        }
        defer { timeout.cancel() }
        return try await withCheckedThrowingContinuation { answer = $0 }
    }

    func cancel() {
        listener.cancel()
        ready?.resume(throwing: CancellationError())
        answer?.resume(throwing: GranolaService.Failure.cancelled)
        ready = nil
        answer = nil
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            MainActor.assumeIsolated {
                let query = data.flatMap { Self.query(from: String(decoding: $0, as: UTF8.self)) }
                let message = query == nil ? "Nothing here." : query?["code"] != nil ? "You’re signed in. You can close this tab." : "Sign-in was cancelled. You can close this tab."
                let html = "<!doctype html><meta charset=utf-8><title>UltiNotch</title><body style='font:20px system-ui;text-align:center;padding-top:30vh'>\(message)"
                let reply = "HTTP/1.1 \(query == nil ? "404 Not Found" : "200 OK")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
                connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
                guard let self, let query else { return }
                self.answer?.resume(returning: query)
                self.answer = nil
            }
        }
    }

    /// The query of "GET /callback?code=… HTTP/1.1". Nil for anything else a browser asks for.
    nonisolated static func query(from request: String) -> [String: String]? {
        let parts = request.prefix { !$0.isNewline }.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET", let url = URLComponents(string: String(parts[1])), url.path == "/callback" else { return nil }
        return (url.queryItems ?? []).reduce(into: [:]) { $0[$1.name] = $1.value }
    }
}

/// One item in the login Keychain per account.
struct TokenStore {
    static let granola = TokenStore(account: "Granola")
    static let spotify = TokenStore(account: "Spotify")
    let account: String
    private var query: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "Ulti Notch", kSecAttrAccount: account] }

    func load() -> Data? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData: true]) { a, _ in a } as CFDictionary, &result)
        return status == errSecSuccess ? result as? Data : nil
    }

    func save(_ data: Data?) {
        SecItemDelete(query as CFDictionary)
        if let data { SecItemAdd(query.merging([kSecValueData: data]) { a, _ in a } as CFDictionary, nil) }
    }
}
