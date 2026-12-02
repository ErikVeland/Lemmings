import CryptoKit
import Foundation
import NxlvKit

/// Public release pages and the exact download revisions checked for 3.0.
public struct SequelFanSource: Sendable {
    public let title: String
    public let creator: String?
    public let engine: LevelSourceEngine
    public let page: URL
    let sourceHash: String
    let stockSlots: Set<Int>

    private init(_ title: String, _ creator: String?, _ engine: LevelSourceEngine, topic: Int, post: Int? = nil,
                 sourceHash: String, stockSlots: Set<Int> = []) {
        self.title = title
        self.creator = creator
        self.engine = engine
        let query = post.map { "msg=\($0)" } ?? "topic=\(topic).0"
        self.page = URL(string: "https://www.lemmingsforums.net/index.php?\(query)")!
        self.sourceHash = sourceHash
        self.stockSlots = stockSlots
    }

    public static let catalogue: [Self] = [
        .init("Quest From Kieran 2", "Kieran Millar", .lemmings2, topic: 3655,
              sourceHash: "9e53949f2ac2482993adf28e4c9e7ad8e6ed5dc6afe3f3f278346c810b6ce46a"),
        .init("The Lost Tribe", "Kieran Millar", .lemmings2, topic: 3655,
              sourceHash: "fecf745a826e20709ba3badd0b527220443abfa11bcffba70659451686bb0112"),
        .init("Fun With Blockers", "Kieran Millar", .lemmings2, topic: 4113,
              sourceHash: "69fcc024676e1e335fd87b5c830a69af3b6e390b2b075714467020024f259732"),
        .init("Holiday Tribe 2017", "Kieran Millar", .lemmings2, topic: 3604,
              sourceHash: "513c46edc46d3ea792757c0a13ae51cfc27188f9afd540a5c4705a53eeb5a2ec"),
        .init("Holiday Tribe 2020", "Kieran Millar", .lemmings2, topic: 5247,
              sourceHash: "a3a6ce89677f4d77fd5752b2de463823bc41b526cbcea574caafabc6d3bca188"),
        .init("Lemmings ... In Space!", "Kieran Millar", .lemmings2, topic: 4135,
              sourceHash: "dd7121452fe93f8d6935f98902bcc4a7801cbe9c155229936513e589313daf1c"),
        .init("Tribes of Steel", "Ste Woz Ere", .lemmings2, topic: 5664,
              sourceHash: "2ebcb777abd78b5e432830c63d809f095b2f1b4bf48340655dd54fceb9d4cb82"),
        .init("Lemmings 2 Pack", "Chris Hodges", .lemmings2, topic: 3261,
              sourceHash: "48d557d85c788cedb980485417b4c0ef6d775cb223e8463bf3fe82659a8a3d59"),
        .init("Lemmings 2 Custom Levels", nil, .lemmings2, topic: 990,
              sourceHash: "0329fdfe891a698cda8c2883d45ef0ce8376cc0e0bc269c60f48e11890a48289"),
        .init("You Only Lem Twice (early revision)", "weirdybeardy", .lemmings2, topic: 990, post: 32064,
              sourceHash: "3dfc6b4996f7edc655bd223717f4b0190b96c0be52e0edb85036a6ac1c3f7bfe"),
        .init("You Only Lem Twice (revised edition)", "weirdybeardy", .lemmings2, topic: 990, post: 32520,
              sourceHash: "19eeb154537c5c72a3e81367d9904ec847547eb545b2cb5f1b0747447724bab4"),
        .init("Oot 'n' Aboot!", "weirdybeardy", .lemmings2, topic: 990, post: 32520,
              sourceHash: "bf479f476c29aacf69a06225de7ebe35d36e71aad70ab5b167f12d1d86c116b7"),
        .init("Recycling Plant", "geoo", .lemmings2, topic: 990, post: 33027,
              sourceHash: "0b4e74eae11689da1588fda188b537ba35843aef3b415e4a21948407eefa6167"),
        .init("Give-And-Take", "geoo", .lemmings2, topic: 990, post: 33063,
              sourceHash: "1b4ef1935945f9af287c5f76c8f87b35e4ed66f1421b0683a3d8f71c239b28e2"),
        .init("Quest From Kieran 3", "Kieran Millar", .lemmings3, topic: 4072,
              sourceHash: "c6383ae0eb2029910f7ad5ca754f04883fd87734ae6b71db79026f4653cbb4d4",
              stockSlots: [400, 990, 995, 996, 997, 998, 999]),
        .init("Clam Spammer’s Egyptian Tribe", "Clam", .lemmings3, topic: 897,
              sourceHash: "3aa3ce433e87dbc0e2811019fefc0974af8c3ad7aed36fc71bccf176798a72e8"),
        .init("Clam Spammer’s Egyptian Tribe Demo", "Clam", .lemmings3, topic: 897,
              sourceHash: "20934c3fe633e66cdd6a7af40f32a10f64430f81cfb0c2f6894750b522e84515"),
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

    static func matching(data: Data) -> Self? {
        let fingerprint = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return catalogue.first { $0.sourceHash == fingerprint }
    }
}
