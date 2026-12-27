import Foundation
import Testing
@testable import NxlvKit

private final class Fixture900Clock: @unchecked Sendable {
    private let lock=NSLock()
    private var value:TimeInterval = 0
    private var scripted:[TimeInterval]=[]
    func set(_ time:TimeInterval) {lock.withLock {value=time;scripted=[]}}
    func nextReads(_ reads:[TimeInterval]) {lock.withLock {scripted=reads}}
    func read()->TimeInterval { lock.withLock {
        if !scripted.isEmpty {value=scripted.removeFirst()}
        return value
    }}
}

@Suite struct Forum900Tests {
    private func source() throws -> ClassicDOSSimulation {
        let w=96,h=96
        let terrain=try ClassicDOSTerrain(width:w,height:h,
            solidMask:Data((0..<(w*h)).map { $0 / w >= 64 ? UInt8(1):UInt8(0)}),
            steelMask:Data(repeating:0,count:w*h))
        let config=ClassicDOSConfiguration(totalLemmings:3,requiredToSave:1,timeLimitTicks:2000,
            initialReleaseRate:1,entrances:[.init(x:16,y:30)],
            triggers:[.init(id:0,effect:.exit,bounds:.init(x1:48,y1:60,x2:64,y2:68))],
            initialSkills:[.climber:2,.floater:1,.digger:1],maximumX:w-1,maximumY:h-1)
        return try .init(terrain:terrain,configuration:config)
    }
    private func playlist(_ base:ClassicDOSSimulation)throws->Forum900ClassicPlaylist {
        try .init(edition:"nine-hundred-fixture-v1",levels:[
            .init(edition:.lemmings,rank:"Fun",number:1,title:"First local fixture",pristine:base),
            .init(edition:.lemmings,rank:"Fun",number:2,title:"Second local fixture",pristine:base)
        ])
    }

    @Test func partialOriginalReplayRejectsUnconsumedAndFabricatedActions() throws {
        let base=try source(),list=try playlist(base),level=list.levels[0]
        var state=base
        for _ in 0..<1000 where state.savedCount==0 && !state.isComplete { _=state.tick() }
        #expect(state.savedCount==1)
        #expect(!state.isComplete)
        let prefix=Forum900ClassicPrefix(levelID:level.id,tick:state.tickCount,events:[])
        let result=try Forum900ClassicPrefixVerifier.verify(prefix,level:level,pristine:base)
        #expect(result.saved==1)
        #expect(!result.complete)
        #expect(result.finalStateHash==ClassicDOSReplayRecorder.stateHash(of:state))
        #expect(throws:Forum900Error.wrongSource) {
            try Forum900ClassicPrefixVerifier.verify(prefix,level:list.levels[1],pristine:base)
        }
        #expect(throws:Forum900Error.malformedReplay) {
            try Forum900ClassicPrefixVerifier.verify(.init(levelID:level.id,tick:1,
                events:[.init(tick:2,action:.releaseRate(50),afterTick:true)]),level:level,pristine:base)
        }
        #expect(throws:Forum900Error.rejectedInput) {
            try Forum900ClassicPrefixVerifier.verify(.init(levelID:level.id,tick:1,
                events:[.init(tick:0,action:.assign(lemmingID:999,skill:.climber),afterTick:true)]),level:level,pristine:base)
        }
        #expect(throws:Forum900Error.rejectedInput) {
            try Forum900ClassicPrefixVerifier.verify(.init(levelID:level.id,tick:1,
                events:[.init(tick:0,action:.bonusSkill(.climber),afterTick:true)]),level:level,pristine:base)
        }
        #expect(throws:Forum900Error.malformedReplay) {
            try Forum900ClassicPrefixVerifier.verify(.init(levelID:level.id,tick:1,
                events:[.init(tick:1,action:.releaseRate(99))]),level:level,pristine:base)
        }
        #expect(throws:Forum900Error.invalidPlaylist) {
            try Forum900ClassicPlaylist(edition:"duplicated",levels:[level,level])
        }
    }
    @Test func bankOnlyAtExitOrFinishRewindDoesNotDuplicateReloadClears() throws {
        let base=try source(),list=try playlist(base),clock=Fixture900Clock()
        var run=Forum900ClassicSession(playlist:list,now:{clock.read()})
        clock.set(17)
        try run.enter(levelID:list.levels[0].id,pristine:base)
        #expect(run.remaining == 883)
        for _ in 0..<1000 where run.unbankedSaved==0 && run.activeLevel != nil { _=try run.tick() }
        #expect(run.unbankedSaved==1 && run.bankedSaved==0)
        let tick=try #require(run.simulation?.tickCount)
        #expect(try run.seek(to:tick-1))
        #expect(run.unbankedSaved==0)
        _=try run.tick()
        #expect(run.unbankedSaved==1 && run.bankedSaved==0)
        clock.set(30)
        try run.exitLevel()
        #expect(run.bankedSaved==1)
        #expect(run.records.first?.reason == .manualExit)
        #expect(run.records.first?.elapsedMilliseconds == 30_000)
        clock.set(60) // load/menu time not waived
        try run.enter(levelID:list.levels[1].id,pristine:base)
        #expect(run.remaining == 840)
        for _ in 0..<2000 where run.activeLevel != nil { _=try run.tick() }
        #expect(run.bankedSaved==4)
        #expect(run.records.last?.reason == .completed)
        try run.enter(levelID:list.levels[0].id,pristine:base)
        #expect(run.bankedSaved==3 && run.unbankedSaved==0)
        for _ in 0..<1000 where run.unbankedSaved==0 && run.activeLevel != nil { _=try run.tick() }
        #expect(run.unbankedSaved==1)
        clock.set(899)
        try run.refreshDeadline()
        clock.set(900)
        let result=try #require(try run.finishIfExpired())
        #expect(result.saved==4)
        #expect(result.elapsedMilliseconds==900_000)
        #expect(result.levels.first?.reason == .deadline)
        #expect(!result.eligibleForOnlineRanking)
        #expect(run.state == .finished)
        #expect(throws:Forum900Error.expired) { _=try run.tick() }
        #expect(throws:Forum900Error.expired) { try run.enter(levelID:list.levels[0].id,pristine:base) }
        #expect(try run.finishIfExpired()==result)
        let fresh=Forum900ClassicSession(playlist:list,now:{0})
        #expect(fresh.attemptID != run.attemptID && fresh.bankedSaved==0 && fresh.remaining == 900)
    }
    @Test func crossingDeadlineRollsBackTickAndRejectsClockRegression() throws {
        let base=try source(),list=try playlist(base),clock=Fixture900Clock()
        var run=Forum900ClassicSession(playlist:list,now:{clock.read()})
        try run.enter(levelID:list.levels[0].id,pristine:base)
        // Establish the exact last admissible tick immediately before a rescue.
        var reference=base
        while reference.savedCount==0 && !reference.isComplete {_=reference.tick()}
        #expect(reference.savedCount==1)
        #expect(try run.seek(to:reference.tickCount-1))
        #expect(run.unbankedSaved==0)
        clock.nextReads([899,900,900])
        #expect(try run.tick().isEmpty)
        #expect(run.state == .finished)
        #expect(run.bankedSaved==0)
        #expect(run.records.first?.prefix.tick == reference.tickCount-1)
        let anotherClock=Fixture900Clock()
        var another=Forum900ClassicSession(playlist:list,now:{anotherClock.read()})
        anotherClock.set(10)
        try another.refreshDeadline()
        anotherClock.set(9)
        #expect(throws:Forum900Error.nonMonotonicClock) {try another.refreshDeadline()}
        #expect(another.state == .invalidated)
        #expect(try another.finishIfExpired() == nil)
    }

    @Test(.enabled(if:ProcessInfo.processInfo.environment["FORUM_DOS_PATH"] != nil))
    func actualOriginalDOSPartialLevelBankAndReplay() throws {
        let root=URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["FORUM_DOS_PATH"]))
        let set=try ClassicDataSet.detect(directory:root)
        let assets=try ClassicMainDATAssets.load(from:root)
        let native=try #require(set.campaign.levels.first(where:{$0.rank=="Fun" && $0.number==1}))
        let ground=try ClassicGroundSet.load(style:native.level.groundStyle,from:root)
        let rendered=try ClassicLevelRenderer.render(native.level,groundSet:ground)
        let pristine=try ClassicDOSSimulation(level:native.level,renderedLevel:rendered,mainDATAssets:assets,mechanics:.original)
        let level=try Forum900ClassicLevel(edition:.lemmings,rank:native.rank,number:native.number,title:native.level.title,pristine:pristine)
        let list=try Forum900ClassicPlaylist(edition:"original-dos-partial-v1",levels:[level])
        let clock=Fixture900Clock()
        var run=Forum900ClassicSession(playlist:list,now:{clock.read()})
        try run.enter(levelID:level.id,pristine:pristine)
        for _ in 0..<60 { _=try run.tick() }
        #expect(try run.assign(.digger,to:0) == .assigned)
        for _ in 0..<1000 where run.unbankedSaved==0 && run.activeLevel != nil { _=try run.tick() }
        #expect(run.unbankedSaved>0)
        #expect(run.activeLevel != nil)
        #expect(run.bankedSaved==0)
        clock.set(100)
        try run.exitLevel()
        let bank=try #require(run.records.first)
        #expect(bank.saved>0 && bank.saved<10)
        #expect(bank.reason == .manualExit)
        let repeatProof=try Forum900ClassicPrefixVerifier.verify(bank.prefix,level:level,pristine:pristine)
        #expect(repeatProof.saved==bank.saved)
        #expect(repeatProof.finalStateHash==bank.finalStateHash)
        #expect(repeatProof.proofDigest==bank.proofDigest)
        #expect(!repeatProof.complete)
        #expect(pristine.tickCount==0)
    }
}
