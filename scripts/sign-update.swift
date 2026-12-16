import Foundation
import CryptoKit

// Release maintainer tool. Private key bytes never enter the build directory.
let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/Alocal-release")
let keyFile = root.appendingPathComponent("ed25519.key")
if CommandLine.arguments.dropFirst().first == "--init" {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let key = Curve25519.Signing.PrivateKey()
    umask(0o077)
    try key.rawRepresentation.write(to: keyFile, options: .withoutOverwriting)
    print(key.publicKey.rawRepresentation.base64EncodedString())
    exit(0)
}
let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: keyFile))
let version = CommandLine.arguments[1]
let archive = URL(fileURLWithPath: ".build/Alocal-\(version)-macOS-arm64.zip")
let digest = Data(SHA256.hash(data: try Data(contentsOf: archive, options: .mappedIfSafe))).base64EncodedString()
let signature = try key.signature(for: Data("Alocal-arm64:\(version):\(digest)".utf8))
let manifest = ["version":version,"digest":digest,"signature":signature.base64EncodedString()]
try JSONEncoder().encode(manifest).write(to:URL(fileURLWithPath:".build/Alocal-update.json"),options:.atomic)
