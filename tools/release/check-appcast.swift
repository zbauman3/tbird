// Checks that installed copies of tbird will accept what an appcast offers, before anyone can see it. For every
// download in it, the address, the size, and the signature have to fit the file, and the key that is in the app.
//
//   swift check-appcast.swift <appcast> <folder with the files> <public key> <version> <start of the addresses>
import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count == 6, let keyData = Data(base64Encoded: arguments[3]) else { fail("Wrong arguments.") }
let folder = URL(filePath: arguments[2]), version = arguments[4], prefix = arguments[5]

func check() throws {
    let key = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
    let appcast = try XMLDocument(contentsOf: URL(filePath: arguments[1]))

    let versions = try appcast.nodes(forXPath: "/rss/channel/item/*[name()='sparkle:version']").compactMap(\.stringValue)
    guard versions == [version] else { fail("The appcast offers \(versions) instead of only \(version).") }

    let downloads = try appcast.nodes(forXPath: "//enclosure").compactMap { $0 as? XMLElement }
    guard !downloads.isEmpty else { fail("The appcast has no downloads.") }
    for download in downloads {
        func value(_ name: String) -> String { download.attribute(forName: name)?.stringValue ?? "" }
        let address = value("url")
        guard address.hasPrefix(prefix) else { fail("\(address) does not start with \(prefix)") }
        let name = String(address.dropFirst(prefix.count)).removingPercentEncoding ?? ""
        let file = try Data(contentsOf: folder.appending(path: name), options: .mappedIfSafe)
        guard Int(value("length")) == file.count else { fail("The size of \(name) is wrong.") }
        guard let signature = Data(base64Encoded: value("sparkle:edSignature")), key.isValidSignature(signature, for: file) else {
            fail("tbird would refuse \(name), because its signature does not fit the key in the app.")
        }
        print("\(name): \(file.count.formatted(.byteCount(style: .file)))")
    }
}

do { try check() } catch { fail(error.localizedDescription) }
