import Foundation
import CryptoKit

guard CommandLine.arguments.count == 4,
      let key = Data(base64Encoded: CommandLine.arguments[2]), key.count == 32,
      let signature = Data(base64Encoded: CommandLine.arguments[3]), signature.count == 64 else {
    fatalError("Invalid Ed25519 verification inputs")
}
let archive = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]), options: .alwaysMapped)
let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: key)
guard publicKey.isValidSignature(signature, for: archive) else {
    FileHandle.standardError.write(Data("Full update signature did not verify.\n".utf8))
    exit(1)
}
