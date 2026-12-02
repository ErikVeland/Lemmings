import CryptoKit
import Foundation
import NxlvKit

/// Public release pages and the exact archive revisions checked for 3.0.
public struct SequelFanSource: Sendable {
    public let title: String
    public let creator: String?
    public let engine: LevelSourceEngine
    public let page: URL
    let archiveHash: String
    let stockSlots: Set<Int>

    private init(_ title: String, _ creator: String?, _ engine: LevelSourceEngine, topic: Int,
                 archiveHash: String, stockSlots: Set<Int> = []) {
        self.title = title
        self.creator = creator
        self.engine = engine
        self.page = URL(string: "https://www.lemmingsforums.net/index.php?topic=\(topic).0")!
        self.archiveHash = archiveHash
        self.stockSlots = stockSlots
    }

    public static let catalogue: [Self] = [
        .init("Quest From Kieran 2", "Kieran Millar", .lemmings2, topic: 3655,
              archiveHash: "9e53949f2ac2482993adf28e4c9e7ad8e6ed5dc6afe3f3f278346c810b6ce46a"),
        .init("The Lost Tribe", "Kieran Millar", .lemmings2, topic: 3655,
              archiveHash: "fecf745a826e20709ba3badd0b527220443abfa11bcffba70659451686bb0112"),
        .init("Fun With Blockers", "Kieran Millar", .lemmings2, topic: 4113,
              archiveHash: "69fcc024676e1e335fd87b5c830a69af3b6e390b2b075714467020024f259732"),
        .init("Holiday Tribe 2017", "Kieran Millar", .lemmings2, topic: 3604,
              archiveHash: "513c46edc46d3ea792757c0a13ae51cfc27188f9afd540a5c4705a53eeb5a2ec"),
        .init("Holiday Tribe 2020", "Kieran Millar", .lemmings2, topic: 5247,
              archiveHash: "a3a6ce89677f4d77fd5752b2de463823bc41b526cbcea574caafabc6d3bca188"),
        .init("Lemmings ... In Space!", "Kieran Millar", .lemmings2, topic: 4135,
              archiveHash: "dd7121452fe93f8d6935f98902bcc4a7801cbe9c155229936513e589313daf1c"),
        .init("Tribes of Steel", "Ste Woz Ere", .lemmings2, topic: 5664,
              archiveHash: "2ebcb777abd78b5e432830c63d809f095b2f1b4bf48340655dd54fceb9d4cb82"),
        .init("Lemmings 2 Pack", "Chris Hodges", .lemmings2, topic: 3261,
              archiveHash: "48d557d85c788cedb980485417b4c0ef6d775cb223e8463bf3fe82659a8a3d59"),
        .init("Lemmings 2 Custom Levels", nil, .lemmings2, topic: 990,
              archiveHash: "0329fdfe891a698cda8c2883d45ef0ce8376cc0e0bc269c60f48e11890a48289"),
        .init("Quest From Kieran 3", "Kieran Millar", .lemmings3, topic: 4072,
              archiveHash: "c6383ae0eb2029910f7ad5ca754f04883fd87734ae6b71db79026f4653cbb4d4",
              stockSlots: [400, 990, 995, 996, 997, 998, 999]),
        .init("Clam Spammer’s Egyptian Tribe", "Clam", .lemmings3, topic: 897,
              archiveHash: "3aa3ce433e87dbc0e2811019fefc0974af8c3ad7aed36fc71bccf176798a72e8"),
    ]

    func levelTitles(in archive: Data) -> [Int: String] {
        guard creator == "Clam", let zip = try? ZipArchive(data: archive),
              let bytes = try? zip.contents(of: "CSEL3_intro.txt"),
              let text = String(data: bytes, encoding: .windowsCP1252) else { return [:] }
        var titles: [Int: String] = [:]
        for line in text.components(separatedBy: .newlines) {
            let pair = line.split(separator: ":", maxSplits: 1)
            guard pair.count == 2, let number = Int(pair[0]), (1...30).contains(number) else { continue }
            let title = pair[1].trimmingCharacters(in: .whitespaces)
            if !title.isEmpty, titles[200 + number] == nil { titles[200 + number] = title }
        }
        return titles
    }

    static func matching(archive: Data) -> Self? {
        let fingerprint = SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined()
        return catalogue.first { $0.archiveHash == fingerprint }
    }
}
