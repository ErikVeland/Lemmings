import CryptoKit
import Foundation

/// A single aggregate rescue event, independently random nonce. No account,
/// profile, device, game, level, mode, timestamp or inferred country crosses
/// the network. The local attempt key is never included in this wire type.
public struct AnonymousRescueSubmission: Sendable, Equatable, Encodable {
    public let nonce: UUID
    public let amount: Int
    public let country: String?
    private enum CodingKeys:String,CodingKey {case event,amount,country,nonce}
    public func encode(to encoder:Encoder)throws {
        var box=encoder.container(keyedBy:CodingKeys.self)
        try box.encode("lemmings_saved",forKey:.event)
        try box.encode(amount,forKey:.amount)
        if let country {try box.encode(country,forKey:.country)} else {try box.encodeNil(forKey:.country)}
        try box.encode(nonce.uuidString.lowercased(),forKey:.nonce)
    }
}

/// Durable, device-local queue for explicitly opted-in future aggregate
/// rescues only. A per-attempt hash prevents re-enqueue after a restart, but
/// is never transmitted and has no cross-device or profile identity.
struct AnonymousRescueOutbox: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        let nonce: UUID
        let amount: Int
        var country: String?
        var attempted: Bool
        var wire:AnonymousRescueSubmission {.init(nonce:nonce,amount:amount,country:country)}
    }
    static let maximumPending=100_000, maximumSeen=1_000_000
    private(set) var schema=1
    private(set) var pending:[Entry]=[]
    private(set) var seen:Set<String>=[]
    private(set) var rejected=0
    enum Failure:Error {case invalid,capacity}
    static func key(_ attempt:UUID)->String {
        SHA256.hash(data:Data(("AnonymousAggregateRescue.v3.local:"+attempt.uuidString.lowercased()).utf8)).map{String(format:"%02x",$0)}.joined()
    }
    func validated()throws->Self {
        guard schema==1,pending.count<=Self.maximumPending,seen.count<=Self.maximumSeen,rejected>=0,
              Set(pending.map(\.nonce)).count==pending.count,
              seen.allSatisfy({$0.utf8.count==64 && $0.utf8.allSatisfy{(48...57).contains($0)||(97...102).contains($0)}}),
              pending.allSatisfy({(1...1_000_000).contains($0.amount) && ($0.country.map(RescueCountry.codes.contains) ?? true)}) else{throw Failure.invalid}
        return self
    }
    mutating func capture(attempt:UUID,amount:Int,country:String?)throws {
        guard (1...1_000_000).contains(amount),country.map(RescueCountry.codes.contains) ?? true else{throw Failure.invalid}
        let key=Self.key(attempt)
        guard !seen.contains(key) else{return}
        guard seen.count<Self.maximumSeen,pending.count<Self.maximumPending else{throw Failure.capacity}
        seen.insert(key);pending.append(.init(nonce:UUID(),amount:amount,country:country,attempted:false))
    }
    mutating func begin() -> Entry? {
        guard !pending.isEmpty else{return nil}
        pending[0].attempted=true;return pending[0]
    }
    mutating func retire(_ entry:Entry,rejected bad:Bool=false) {
        guard pending.first==entry else{return}
        pending.removeFirst()
        if bad {rejected=min(rejected,999_999)+1}
    }
    /// Changing/clearing country affects future contributions only. An
    /// untransmitted old-country item becomes untagged, never reattributed.
    /// An already attempted old-country item is discarded because its prior
    /// receipt may be unknown; sending it with altered country/nonce could
    /// duplicate or reattribute an already anonymous aggregate.
    mutating func reconcileCountry(_ current:String?) {
        pending=pending.compactMap { value in
            guard value.country != nil,value.country != current else{return value}
            guard !value.attempted else{return nil}
            var copy=value;copy.country=nil;return copy
        }
    }
}

/// Stored beside private application data, never ordinary saves or iCloud.
/// Read the current state for each mutation; corruption fails closed.
struct AnonymousRescueOutboxStore:Sendable {
    let url:URL
    init(storage:AppStorage) {
        url=storage.applicationSupport.appendingPathComponent("PrivateTelemetry",isDirectory:true).appendingPathComponent("aggregate-rescues-v3.json")
    }
    func load()throws->AnonymousRescueOutbox {
        do {return try JSONDecoder().decode(AnonymousRescueOutbox.self,from:Data(contentsOf:url)).validated()}
        catch CocoaError.fileReadNoSuchFile {return .init()}
    }
    func save(_ value:AnonymousRescueOutbox)throws {
        _=try value.validated()
        let folder=url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        try encoder.encode(value).write(to:url,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
        var directory=folder,values=URLResourceValues();values.isExcludedFromBackup=true
        try directory.setResourceValues(values)
    }
    func clear()throws {
        do {try FileManager.default.removeItem(at:url)} catch CocoaError.fileNoSuchFile {} catch CocoaError.fileReadNoSuchFile {}
    }
}
