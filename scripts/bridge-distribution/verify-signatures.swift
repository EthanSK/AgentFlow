import CryptoKit
import Foundation

func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data((reason + "\n").utf8))
    exit(1)
}

func signature(_ encoded: String) -> Data {
    guard let value = Data(base64Encoded: encoded), value.count == 64,
          value.base64EncodedString() == encoded else {
        fail("Invalid Bridge Ed25519 signature.")
    }
    return value
}

let args = CommandLine.arguments
guard args.count == 3 || args.count == 5,
      let keyBytes = Data(base64Encoded: args[1]),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyBytes) else {
    fail("Provide a public key and signed feed, optionally with an archive signature and path.")
}

if args.count == 5 {
    let archive = try Data(contentsOf: URL(fileURLWithPath: args[3]), options: .mappedIfSafe)
    guard key.isValidSignature(signature(args[2]), for: archive) else {
        fail("Bridge archive signature does not match the pinned public key.")
    }
}

// Sparkle 2.10.1 signs the exact bytes preceding its terminal signature comment.
// Verify those bytes directly with the pinned public key, independent of signing secrets.
let feed = try Data(contentsOf: URL(fileURLWithPath: args.last!))
let marker = Data("<!-- sparkle-signatures:\n".utf8)
guard feed.count <= 256 * 1024,
      let boundary = feed.range(of: marker, options: .backwards),
      let footer = String(data: feed[boundary.upperBound...], encoding: .utf8) else {
    fail("Bridge appcast is missing its Sparkle signature.")
}
let lines = footer.split(separator: "\n", omittingEmptySubsequences: false)
guard lines.count == 4, lines[0].hasPrefix("edSignature: "), lines[1].hasPrefix("length: "),
      lines[2] == "-->", lines[3].isEmpty else {
    fail("Malformed Bridge appcast signature block.")
}
let body = feed[..<boundary.lowerBound]
guard Int(lines[1].dropFirst("length: ".count)) == body.count,
      key.isValidSignature(signature(String(lines[0].dropFirst("edSignature: ".count))), for: body) else {
    fail("Bridge appcast signature does not match the pinned public key.")
}
