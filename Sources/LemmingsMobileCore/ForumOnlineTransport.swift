import Foundation

/// The endpoint is never discovered from the network, preferences, or an
/// environment variable. Shipping builds must explicitly pin this HTTPS root
/// in their signed Info.plist and activate the matching mixed catalogue.
public struct ForumOnlineEndpoint: Sendable, Equatable {
    fileprivate let root:URL
    public init(httpsOrigin:String)throws {
        guard let c=URLComponents(string:httpsOrigin), c.scheme == "https", let host=c.host,
              Self.validHost(host),
              host.utf8.allSatisfy({(97...122).contains($0)||(48...57).contains($0)||$0==45||$0==46}),
              c.user == nil,c.password == nil,c.port == nil,c.query == nil,c.fragment == nil,
              c.percentEncodedPath.isEmpty, httpsOrigin == "https://"+host, let url=c.url else {
            throw ForumOnlineTransportError.invalidEndpoint
        }
        root=url
    }
    private static func validHost(_ host:String)->Bool {
        let labels=host.split(separator:".",omittingEmptySubsequences:false)
        return host.utf8.count<=253 && labels.count>=2 && labels.allSatisfy {label in
            (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
        } && (labels.last?.utf8.contains(where:{(97...122).contains($0)}) ?? false)
    }
    internal init(loopbackTestPort:UInt16) throws {
        guard loopbackTestPort>0,let url=URL(string:"http://127.0.0.1:\(loopbackTestPort)") else {throw ForumOnlineTransportError.invalidEndpoint}
        root=url
    }
    public static func configured(bundle:Bundle = .main)->Self? {
        guard !(bundle.bundleIdentifier?.contains("integration-tests") ?? false),
              let value=bundle.object(forInfoDictionaryKey:"ForumRankingsHTTPSOrigin") as? String,
              ForumOnlinePresentation.candidateEnabled(resources:bundle.resourceURL) else {return nil}
        return try? .init(httpsOrigin:value)
    }
    fileprivate func url(path:String)throws->URL {
        guard path.hasPrefix("/lemmings-challenges/v1/"),let value=URL(string:root.absoluteString+path),
              let c=URLComponents(url:value,resolvingAgainstBaseURL:false), c.host==root.host,c.scheme==root.scheme,
              c.port==root.port,c.query==nil,c.fragment==nil,c.percentEncodedPath==path else {throw ForumOnlineTransportError.invalidEndpoint}
        return value
    }
}
public enum ForumOnlineTransportError: Error,Equatable,Sendable {
    case invalidEndpoint, invalidResponse, oversized, rejected(Int), transient(Int), revoked
}
private final class ForumNoRedirect:NSObject,URLSessionTaskDelegate,@unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping @Sendable (URLRequest?)->Void) {completionHandler(nil)}
}
public struct ForumOnlineHTTP:Sendable {
    private let endpoint:ForumOnlineEndpoint
    private let session:URLSession
    public init(endpoint:ForumOnlineEndpoint) {
        self.endpoint=endpoint
        let config=URLSessionConfiguration.ephemeral
        config.httpCookieStorage=nil;config.httpShouldSetCookies=false;config.urlCredentialStorage=nil
        config.urlCache=nil;config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest=40;config.timeoutIntervalForResource=45
        session=URLSession(configuration:config,delegate:ForumNoRedirect(),delegateQueue:nil)
    }
    private func request(_ path:String,body:Data?=nil)async throws->Data {
        if let body,body.count>512*1024 {throw ForumOnlineTransportError.oversized}
        let url=try endpoint.url(path:path)
        var r=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:40)
        r.httpMethod=body == nil ? "GET":"POST";r.setValue("application/json",forHTTPHeaderField:"Accept")
        r.setValue("UltimateLemmings/3.6 DailyRankings/1",forHTTPHeaderField:"User-Agent")
        if let body {r.httpBody=body;r.setValue("application/json",forHTTPHeaderField:"Content-Type")}
        let (stream,response)=try await session.bytes(for:r)
        guard let http=response as? HTTPURLResponse,http.url==url,
              http.mimeType=="application/json" else {throw ForumOnlineTransportError.invalidResponse}
        if http.statusCode != 200 {
            if [400,413,415].contains(http.statusCode) {throw ForumOnlineTransportError.rejected(http.statusCode)}
            throw ForumOnlineTransportError.transient(http.statusCode)
        }
        guard response.expectedContentLength<=1024*1024 else {throw ForumOnlineTransportError.oversized}
        var bytes=Data()
        for try await byte in stream {
            guard bytes.count<1024*1024 else {throw ForumOnlineTransportError.oversized}
            bytes.append(byte)
        }
        return bytes
    }
    public func perform(_ operation:ForumOnlineOperation)async throws->ForumOnlineReceipt {
        let raw=try await request(operation.path,body:operation.body())
        guard let shape=try JSONSerialization.jsonObject(with:raw) as? [String:Any],Set(shape.keys)==["outcome","changed"] else{throw ForumOnlineTransportError.invalidResponse}
        let receipt=try JSONDecoder().decode(ForumOnlineReceipt.self,from:raw)
        switch (operation,receipt.outcome,receipt.changed) {
        case (.submit,.accepted,true),(.submit,.unchanged,false),(.withdraw,.withdrawn,true),(.withdraw,.revoked,false),(.withdraw,.unchanged,false):return receipt
        case (.submit,.revoked,false):throw ForumOnlineTransportError.revoked
        default:throw ForumOnlineTransportError.invalidResponse
        }
    }
    public func board(_ query:ForumOnlineBoardQuery)async throws->ForumOnlineBoardState {
        let raw=try await request(query.path())
        guard let shape=try JSONSerialization.jsonObject(with:raw) as? [String:Any],Set(shape.keys)==["challengeID","standings"],
              let id=shape["challengeID"] as? String,let rows=shape["standings"] as? [[String:Any]],rows.count<=1000 else {throw ForumOnlineTransportError.invalidResponse}
        let kind=id.split(separator:":").dropFirst(2).first ?? ""
        let required:Set<String>,optional:Set<String>,engine:String
        if kind.hasPrefix("classic-") {engine="classic";required=["saved","ticks","totalSkills","distinctSkills","maxRepeat"];optional=["cappedSkillUses"]}
        else if kind=="l2-dos-native-v1" {engine="lemmings2";required=["saved","ticks","medal","totalSkills","distinctSkills"];optional=["specifiedSkillUses"]}
        else if kind=="neo-native-v1" {engine="neoLemmix";required=["saved","lost","ticks","totalSkills","distinctSkills","maxRepeat"];optional=["firstRescueTick","specifiedSkillUses"]}
        else if kind=="chronicles-native-v1" {engine="chronicles";required=["saved","reserves","lost","survivors","ticks","totalActions","toolStarts","distinctTypes"];optional=[]}
        else {throw ForumOnlineTransportError.invalidResponse}
        for row in rows {
            guard Set(row.keys)==["rank","anonymousEntrantID","initials","country","score"],
                  let score=row["score"] as? [String:Any],Set(score.keys)==["engine","metrics"],score["engine"] as? String==engine,
                  let metrics=score["metrics"] as? [String:Any],required.isSubset(of:Set(metrics.keys)),Set(metrics.keys).isSubset(of:required.union(optional)),
                  metrics.allSatisfy({key,value in (value as? Int).map{(0...1_000_000).contains($0)} ?? (optional.contains(key) && value is NSNull)}),
                  (metrics["ticks"] as? Int ?? 0)>0 else{throw ForumOnlineTransportError.invalidResponse}
        }
        return try JSONDecoder().decode(ForumOnlineBoardResponse.self,from:raw).presentation(for:query)
    }
}

/// Only one sender per isolated archive. The persisted outbox is reread before
/// every request; a late response after revocation cannot retire a withdrawal.
/// Backoff is bounded and never starts a competing sender. Requests are never
/// issued when the signed endpoint/candidate is absent.
public actor ForumOnlinePump {
    public static let shared=ForumOnlinePump()
    private var active:Set<URL>=[]
    private var sleepers:[URL:Task<Void,Never>]=[:]
    private var heads:[URL:ForumOnlineOperation]=[:]
    public func kick(archive:MobileForumDailyArchive,endpoint:ForumOnlineEndpoint)async {
        let key=archive.onlineKey
        guard active.insert(key).inserted else {
            if let sleeper=sleepers[key],(try? archive.onlineOutbox())?.nextOperation != heads[key] {sleeper.cancel()}
            return
        }
        defer{active.remove(key);sleepers.removeValue(forKey:key);heads.removeValue(forKey:key)}
        let http=ForumOnlineHTTP(endpoint:endpoint)
        var retry:UInt64=2
        while !Task.isCancelled,let operation=(try? archive.onlineOutbox())?.nextOperation {
            heads[key]=operation
            do {
                let result=try await http.perform(operation)
                // Recheck even after await; profile opt-out may have changed head.
                try archive.acknowledgeOnline(operation,receipt:result)
                retry=2
            } catch {
                guard (try? archive.onlineOutbox())?.nextOperation==operation else{retry=2;continue}
                if case .submit=operation, let e=error as? ForumOnlineTransportError {
                    switch e {
                    case .rejected,.oversized,.revoked:
                        // Retain the claim for privacy withdrawal. Do not let a
                        // permanently invalid proof block later verified runs.
                        do {try archive.rejectOnline(operation);retry=2;continue}
                        catch {break}
                    default:break
                    }
                }
                let seconds=retry
                let sleeper=Task {try? await Task.sleep(nanoseconds:seconds*1_000_000_000);return ()}
                sleepers[key]=sleeper
                await sleeper.value;sleepers.removeValue(forKey:key)
                retry=min(300,retry*2)
            }
        }
    }
}
