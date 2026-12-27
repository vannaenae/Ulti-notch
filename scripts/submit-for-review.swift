// Sends an uploaded App Store build to App Review. Apple publishes it by itself once approved.
// submit-for-review.swift <version> <build number>
// Needs KEY_P8 (base64), KEY_ID and ISSUER_ID. WHATS_NEW is the text people see with an update.
import CryptoKit
import Foundation

typealias JSON = [String: Any]
let env = ProcessInfo.processInfo.environment
let bundleID = "com.soulspce.UltiNotch", platform = "MAC_OS"

func stop(_ message: String) -> Never {
    print("::error::\(message)")
    exit(1)
}

guard CommandLine.arguments.count == 3 else { stop("Usage: submit-for-review.swift <version> <build number>") }
let version = CommandLine.arguments[1], buildNumber = CommandLine.arguments[2]
let whatsNew = (env["WHATS_NEW"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
let host = env["ASC_HOST"] ?? "https://api.appstoreconnect.apple.com" // changed only by the test
let pause = UInt32(env["ASC_PAUSE"] ?? "") ?? 30
guard let pem = Data(base64Encoded: env["KEY_P8"] ?? "", options: .ignoreUnknownCharacters),
      let key = try? P256.Signing.PrivateKey(pemRepresentation: String(decoding: pem, as: UTF8.self)),
      let keyID = env["KEY_ID"], let issuer = env["ISSUER_ID"]
else { stop("The App Store Connect key is missing or unreadable. Run scripts/setup-app-store.sh again.") }

func base64url(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}

func token() throws -> String {
    let now = Int(Date().timeIntervalSince1970)
    let head = try JSONSerialization.data(withJSONObject: ["alg": "ES256", "kid": keyID, "typ": "JWT"])
    let body = try JSONSerialization.data(withJSONObject: ["iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"] as JSON)
    let text = base64url(head) + "." + base64url(body)
    return try text + "." + base64url(key.signature(for: Data(text.utf8)).rawRepresentation)
}

@discardableResult
func call(_ method: String, _ path: String, _ query: [String: String] = [:], _ data: JSON? = nil) async throws -> JSON {
    var url = URLComponents(string: host + path)!
    if !query.isEmpty { url.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
    var request = URLRequest(url: url.url!)
    request.httpMethod = method
    request.setValue("Bearer \(try token())", forHTTPHeaderField: "Authorization")
    if let data {
        request.httpBody = try JSONSerialization.data(withJSONObject: ["data": data])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    // Only reads are repeated: a repeated write could act twice.
    for attempt in 1... {
        let (body, response) = try await URLSession.shared.data(for: request)
        let status = (response as! HTTPURLResponse).statusCode
        let answer = (try? JSONSerialization.jsonObject(with: body)) as? JSON ?? [:]
        if (200..<300).contains(status) { return answer }
        if method == "GET", status == 429 || status >= 500, attempt < 5 { sleep(pause); continue }
        // Apple lists each missing field separately, under "associatedErrors".
        let errors = answer["errors"] as? [JSON] ?? []
        let linked = errors.compactMap { ($0["meta"] as? JSON)?["associatedErrors"] as? [String: [JSON]] }.flatMap { $0.values.joined() }
        let why = (errors + linked).compactMap { $0["detail"] as? String }.joined(separator: " ")
        stop("Apple refused (\(status)) \(method) \(path): \(why)")
    }
    fatalError()
}

func list(_ answer: JSON) -> [JSON] { answer["data"] as? [JSON] ?? [] }
func id(_ item: JSON) -> String { item["id"] as? String ?? "" }
func value(_ item: JSON, _ name: String) -> String { (item["attributes"] as? JSON)?[name] as? String ?? "" }
func link(_ type: String, _ id: String) -> JSON { ["data": ["type": type, "id": id]] }

guard let app = list(try await call("GET", "/v1/apps", ["filter[bundleId]": bundleID])).first.map(id) else { stop("No app with the ID \(bundleID)") }

// Look before waiting for the build: a version already with Apple means there is nothing to do here.
let versions = list(try await call("GET", "/v1/apps/\(app)/appStoreVersions", ["filter[platform]": platform, "limit": "50"]))
let editable: Set = ["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"]
let finished: Set = ["READY_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_VERSION"]
if let busy = versions.first(where: { !editable.union(finished).contains(value($0, "appVersionState")) }) {
    stop("Version \(value(busy, "versionString")) is already with Apple (\(value(busy, "appVersionState"))). Wait for it to finish, then run this again.")
}
let isUpdate = versions.contains { finished.contains(value($0, "appVersionState")) }
if isUpdate, whatsNew.isEmpty { stop("Fill in what's new: Apple requires it for an update.") }

let submissions = list(try await call("GET", "/v1/reviewSubmissions", [
    "filter[app]": app, "filter[platform]": platform, "filter[state]": "READY_FOR_REVIEW,UNRESOLVED_ISSUES",
]))
if submissions.contains(where: { value($0, "state") == "UNRESOLVED_ISSUES" }) {
    stop("Apple rejected the last submission. Read its message in App Store Connect → App Review and answer it there first.")
}

print("Waiting for Apple to process build \(buildNumber)…")
var build = ""
for _ in 0..<90 {
    let found = list(try await call("GET", "/v1/builds", [
        "filter[app]": app, "filter[version]": buildNumber,
        "filter[preReleaseVersion.version]": version, "filter[preReleaseVersion.platform]": platform,
    ])).first
    let state = found.map { value($0, "processingState") } ?? ""
    if state == "VALID" { build = id(found!); break }
    if state == "FAILED" || state == "INVALID" { stop("Apple couldn't process the build (\(state)). It emails the reason.") }
    sleep(pause)
}
if build.isEmpty { stop("Apple is still processing the build. Submit it by hand in App Store Connect, or run this again.") }

let settings: JSON = ["versionString": version, "releaseType": "AFTER_APPROVAL"]
let versionID: String
if let draft = versions.first(where: { editable.contains(value($0, "appVersionState")) }) {
    versionID = id(draft)
    try await call("PATCH", "/v1/appStoreVersions/\(versionID)", [:], ["type": "appStoreVersions", "id": versionID, "attributes": settings])
} else {
    let made = try await call("POST", "/v1/appStoreVersions", [:], [
        "type": "appStoreVersions", "attributes": settings.merging(["platform": platform]) { old, _ in old },
        "relationships": ["app": link("apps", app)],
    ])
    versionID = id(made["data"] as? JSON ?? [:])
}
try await call("PATCH", "/v1/appStoreVersions/\(versionID)/relationships/build", [:], ["type": "builds", "id": build])

// The first version has no "What's New", and Apple refuses one.
if isUpdate {
    for text in list(try await call("GET", "/v1/appStoreVersions/\(versionID)/appStoreVersionLocalizations")) {
        try await call("PATCH", "/v1/appStoreVersionLocalizations/\(id(text))", [:],
                       ["type": "appStoreVersionLocalizations", "id": id(text), "attributes": ["whatsNew": whatsNew]])
    }
}

let submission: String
if let open = submissions.first {
    submission = id(open)
} else {
    let made = try await call("POST", "/v1/reviewSubmissions", [:], [
        "type": "reviewSubmissions", "attributes": ["platform": platform], "relationships": ["app": link("apps", app)],
    ])
    submission = id(made["data"] as? JSON ?? [:])
}
let items = list(try await call("GET", "/v1/reviewSubmissions/\(submission)/items", ["include": "appStoreVersion"]))
// Submitting sends everything in the draft, so anything but this version has to be dealt with by hand.
if items.contains(where: { (((($0["relationships"] as? JSON)?["appStoreVersion"] as? JSON)?["data"] as? JSON).map(id)) != versionID }) {
    stop("A draft submission in App Store Connect → App Review holds something else. Submit or remove it there, then run this again.")
}
if items.isEmpty {
    try await call("POST", "/v1/reviewSubmissionItems", [:], [
        "type": "reviewSubmissionItems",
        "relationships": ["reviewSubmission": link("reviewSubmissions", submission), "appStoreVersion": link("appStoreVersions", versionID)],
    ])
}
try await call("PATCH", "/v1/reviewSubmissions/\(submission)", [:],
               ["type": "reviewSubmissions", "id": submission, "attributes": ["submitted": true]])
print("UltiNotch \(version) (\(buildNumber)) is waiting for review. Apple publishes it once approved.")
