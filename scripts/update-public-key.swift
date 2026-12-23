// Prints the public half of the update key in SPARKLE_PRIVATE_KEY, so only one thing is stored.
import CryptoKit
import Foundation

let text = (ProcessInfo.processInfo.environment["SPARKLE_PRIVATE_KEY"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
guard let seed = Data(base64Encoded: text), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: seed) else {
    FileHandle.standardError.write(Data("SPARKLE_PRIVATE_KEY is not an update key. Run scripts/setup-updates.sh again.\n".utf8))
    exit(1)
}
print(key.publicKey.rawRepresentation.base64EncodedString())
