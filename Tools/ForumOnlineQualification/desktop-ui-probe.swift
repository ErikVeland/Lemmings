#if os(macOS)
import AppKit
import Foundation
import Darwin
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit

/// Compiled only in the dedicated isolated QA executable. This is
/// the actual AppKit menu/canvas and original ClassicSession, not a visual
/// reimplementation or a foreground app launch. Board responses are explicitly
/// synthetic fixtures; the independent native-origin HTTP gate is separate.
@main @MainActor struct ForumDesktopUIProbe {
    enum Failure: Error {case badFixture(String)}
    static func require(_ condition: @autoclosure ()throws->Bool,_ message:String)throws {
        guard try condition() else {throw Failure.badFixture(message)}
    }
    static func unwrap<T>(_ value:T?,_ message:String)throws->T {
        guard let value else{throw Failure.badFixture(message)};return value
    }
    static func buttons(_ view:NSView)->[NSButton] {
        if let button=view as? NSButton{return [button]}
        return view.subviews.flatMap(buttons)
    }
    static func active(_ window:NSWindow)throws->GameMenuPage {
        try require(!window.isVisible && !NSApp.isActive,"Offscreen QA must not activate or display a window")
        return try unwrap(GameScreen.shared.controllerPage(in:window) as? GameMenuPage,"Missing actual desktop menu")
    }
    static func shown(_ window:NSWindow,title:String)throws->Bool {
        try active(window).accessibilityLabel()?.contains(title)==true
    }
    static func click(_ window:NSWindow,_ title:String)throws {
        let page=try active(window)
        let button=try unwrap(buttons(page).first{$0.title==title && !$0.isHidden},"Missing visible control: \(title)")
        try require(button.isEnabled,"Disabled control: \(title)")
        button.scrollToVisible(button.bounds)
        window.contentView?.layoutSubtreeIfNeeded();page.layoutSubtreeIfNeeded()
        let target=button.convert(CGPoint(x:button.bounds.midX,y:button.bounds.midY),to:page.superview)
        let hit=page.hitTest(target)
        try require(hit === button || hit?.isDescendant(of:button)==true,"Clipped/overlapped pointer target: \(title)")
        try require(window.makeFirstResponder(button),"Control cannot accept keyboard focus: \(title)")
        try require(button.accessibilityPerformPress(),"Accessibility press failed: \(title)")
    }
    static func screenshot(_ window:NSWindow,_ output:URL,_ filename:String)throws {
        let page=try active(window)
        window.contentView?.layoutSubtreeIfNeeded();page.layoutSubtreeIfNeeded()
        let bitmap=try unwrap(page.bitmapImageRepForCachingDisplay(in:page.bounds),"No bitmap for native page")
        page.displayIgnoringOpacity(page.bounds,in:try unwrap(NSGraphicsContext(bitmapImageRep:bitmap),"No native graphics context"))
        let png=try unwrap(bitmap.representation(using:.png,properties:[:]),"No PNG output")
        try require(png.count>1000,"Empty native screenshot")
        try png.write(to:output.appendingPathComponent(filename+".png"))
    }
    static func awaitContent(_ window:NSWindow,_ text:String)async throws {
        for _ in 0..<100 {
            if try shown(window,title:text) {return}
            try await Task.sleep(nanoseconds:10_000_000)
        }
        throw Failure.badFixture("Timed out waiting for real rendered UI state: \(text)")
    }
    static func main() async {
        do { try await run() }
        catch {
            FileHandle.standardError.write(Data("FAIL offscreen native UI probe: \(error)\n".utf8))
            exit(EX_SOFTWARE)
        }
    }
    static func run()async throws {
        let args=CommandLine.arguments
        try require(args.count==5,"Usage: probe <local game Resources> <catalogue docs> <manifest> <private QA output>")
        let resources=URL(fileURLWithPath:args[1]),catalogue=URL(fileURLWithPath:args[2]),manifest=URL(fileURLWithPath:args[3]),output=URL(fileURLWithPath:args[4])
        try require(Bundle.main.bundleIdentifier?.contains("integration-tests")==true,"Refuse non-isolated app bundle")
        try require(output.path.hasPrefix("/Volumes/Games/BuildScratch/LemmingsDailyChallenge-20261227/"),"Refuse output outside managed QA scratch")
        let root=output.appendingPathComponent("synthetic-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        defer{try? FileManager.default.removeItem(at:root)}
        let app=NSApplication.shared
        try require(app.setActivationPolicy(.prohibited),"Could not prohibit application activation")
        try require(!app.isActive,"Probe unexpectedly foreground")
        try require(ForumOnlineEndpoint.configured()==nil,"Refuse any real ranking endpoint in UI fixture")
        let window=NSWindow(contentRect:CGRect(x:0,y:0,width:1120,height:720),styleMask:[.titled],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        window.contentView=NSView(frame:CGRect(x:0,y:0,width:1120,height:720))
        GameScreen.shared.gameWindow=window
        defer{GameScreen.shared.dismissAll();GameScreen.shared.gameWindow=nil;window.close()}
        let art=try ClassicMacArtwork(directory:resources.appendingPathComponent("MacArtwork/lemmings"))
        let nativeArt=try unwrap(ClassicMacUserInterface(artwork:art),"Missing supplied original Mac menu artwork")
        try await GameMenuArtwork.withRendererAsync(MacInterfaceRenderer(interface:nativeArt)) {
            let suite="dev.veland.lemmings.integration-tests.forum."+UUID().uuidString
            let defaults=try unwrap(UserDefaults(suiteName:suite),"Synthetic defaults unavailable")
            defer {defaults.removePersistentDomain(forName:suite)}
            let storage=AppStorage(applicationSupport:root.appendingPathComponent("ordinary"),resources:root,defaults:defaults,isIntegrationTestBuild:true)
            let ordinary=ArcadeStore(storage:storage,bundledProofs:nil)
            let telemetry=AnonymousTelemetry(storage:storage)
            try require(!telemetry.sharingAvailable,"Synthetic aggregate telemetry must have no endpoint")
            let ordinaryBefore=ordinary.records,localBefore=telemetry.localSavedTotal,consentBefore=telemetry.consentDecided
            func read(_ name:String)throws->Data {try Data(contentsOf:catalogue.appendingPathComponent(name))}
            let base=try MobileForumDaily.mixedSchedule(classic:Data(contentsOf:manifest),l2:read("L2-catalogue-v1.json"),neo:read("Neo-catalogue-v1.json"),chronicles:read("Chronicles-app-native-v1.json"))
            let schedule=try MobileForumDaily.expandedSchedule(base:base,expansions:read("Classic-expansions-v1.json"),historical:read("Classic-historical-v1.json"),fromUTCDay:20815)
            let event=try unwrap(schedule.event(onUTC:20815),"Pinned first mixed event unavailable")
            let otherEvent=try unwrap(schedule.event(onUTC:20816),"Second individual board unavailable")
            let calendar=try unwrap(event.classicCalendar(),"First event must be exact original Classic")
            try require(Set((20815..<21151).compactMap{schedule.event(onUTC:$0)?.variant.id}).count==336,"Existing 336 pin altered")
            let source=try ClassicMobileLibrary(directory:resources.appendingPathComponent("Ports/lemmings_dos_1991-07-30"))
            let sourceSession=try unwrap(try source.loadLevel(at:0).session as? ClassicMobileSession,"Missing original Fun 1")
            let pristine=sourceSession.initialSimulation
            @MainActor func finish(_ archive:MobileForumDailyArchive,at assignmentTick:Int)throws->ClassicForumChallengeRecordedAttempt {
                let native=try ClassicSession(forumBase:pristine,calendar:calendar,day:event.utcDay,saved:nil,width:pristine.terrain.width,height:pristine.terrain.height)
                for _ in 0..<assignmentTick {native.tick()}
                _=native.assign(skillIndex:7,to:0)
                for _ in 0..<1500 where !native.isComplete {native.tick()}
                try require(native.didWin,"Actual original native replay did not finish")
                let record=try archive.recordFinish(native.verifiedForumFinish(),calendar:calendar,onlineEvent:event)
                try require(record.score.saved==10,"Actual native rescue count mismatch")
                return record
            }
            let privateArchive=MobileForumDailyArchive(directory:root.appendingPathComponent("private-profile"))
            var returned=0
            ForumOnlineDesktopMenu.offerIfUndecided(archive:privateArchive,window:window,candidateEnabled:true){returned+=1}
            try screenshot(window,output,"01-first-launch-consent")
            try click(window,L10n.text("Not now"));try require(returned==1,"Not now did not proceed")
            try require(try privateArchive.onlineOutbox().consent == .undecided,"Not now inferred consent")
            ForumOnlineDesktopMenu.offerIfUndecided(archive:privateArchive,window:window,candidateEnabled:true){returned+=1}
            try click(window,L10n.text("Play Privately"));try require(returned==2,"Private play did not proceed")
            _=try finish(privateArchive,at:60)
            try require(try privateArchive.onlineOutbox().pendingCount==0,"Private completion was submitted")
            ForumOnlineDesktopMenu.offerIfUndecided(archive:privateArchive,window:window,candidateEnabled:true){returned+=1}
            try require(returned==3 && !GameScreen.shared.isPresented,"Private choice was asked again")
            // Later opt-in cannot retroactively publish the existing verified private result.
            ForumOnlineDesktopMenu.showConsent(archive:privateArchive,window:window){returned+=1}
            try click(window,L10n.text("Enable Automatic Ranking"))
            try require(try privateArchive.onlineOutbox().pendingCount==0,"Retroactive private result captured")
            let archive=MobileForumDailyArchive(directory:root.appendingPathComponent("ranked-profile"))
            ForumOnlineDesktopMenu.offerIfUndecided(archive:archive,window:window,candidateEnabled:true){returned+=1}
            try click(window,L10n.text("Enable Automatic Ranking"))
            try require(try archive.onlineOutbox().consent == .enabled,"Enable did not persist")
            let first=try finish(archive,at:60)
            try require(try archive.onlineOutbox().needsIdentity,"Native first verified completion did not require initials")
            ForumOnlineDesktopMenu.finishIdentityIfNeeded(archive:archive,window:window,candidateEnabled:true){returned+=1}
            try screenshot(window,output,"02-public-initials-default-no-country")
            let defaultPage=try active(window)
            try require(buttons(defaultPage).contains{$0.title==L10n.text("No country")},"Country default not empty")
            try require(buttons(defaultPage).first{$0.title==L10n.text("Save Initials")}?.isEnabled==false,"Empty initials accepted")
            try click(window,"A");try click(window,"B");try click(window,"C")
            try require(buttons(try active(window)).first{$0.title=="D"}?.isEnabled==false,"Fourth initial accepted")
            try click(window,L10n.text("No country"))
            try screenshot(window,output,"03-country-groups")
            try click(window,"A")
            try click(window,ForumOnlinePresentation.countryLabel("AU"))
            try screenshot(window,output,"04-initials-country-selected")
            try click(window,L10n.text("Save Initials"))
            let firstQueue=try archive.onlineOutbox()
            try require(firstQueue.identity?.initials=="ABC" && firstQueue.identity?.country=="AU" && !firstQueue.needsIdentity,"Public identity was not stored")
            try require(firstQueue.pendingCount==1,"First verified score was not queued automatically")
            let second=try finish(archive,at:65)
            try require(second.proofDigest != first.proofDigest,"Second genuine replay must be distinct")
            try require(try archive.onlineOutbox().pendingCount==2,"Subsequent verified completion did not automatically queue")
            _=try finish(archive,at:65)
            try require(try archive.onlineOutbox().pendingCount==2,"Repeated genuine proof was queued twice")
            ForumOnlineDesktopMenu.finishIdentityIfNeeded(archive:archive,window:window,candidateEnabled:true){returned+=1}
            try require(!GameScreen.shared.isPresented,"Already identified player was prompted again")
            // Native board controls receive fixture rows only. Both scopes must
            // request exact unique board IDs; no global→country client filtering.
            let world=try (0..<13).map{i in try ForumOnlinePublicRow(rank:1,boardToken:"synthetic-entrant-\(i)",initials:i==0 ? "ABC":"TST",country:i.isMultiple(of:2) ? "AU":"NZ",result:.classic(first.score))}
            let country=try [ForumOnlinePublicRow(rank:1,boardToken:"synthetic-country-a",initials:"AUS",country:"AU",result:.classic(first.score))]
            var queries:[ForumOnlineBoardQuery]=[]
            let fixture:ForumOnlineDesktopMenu.BoardLoader={query in
                queries.append(query)
                if query == .worldwide(challengeID:event.leaderboardID){return .verified(world)}
                if query == .country(challengeID:event.leaderboardID,code:"AU"){return .verified(country)}
                return .verified([])
            }
            ForumOnlineDesktopMenu.showBoard(event:event,archive:archive,window:window,fixtureLoader:fixture){}
            try await awaitContent(window,"1–8 / 13")
            try screenshot(window,output,"05-worldwide-board-page-1")
            try click(window,L10n.text("Next"));try require(try shown(window,title:"9–13 / 13"),"Native board overflow pagination failed")
            try screenshot(window,output,"06-worldwide-board-page-2")
            try click(window,L10n.text("Previous"));try require(try shown(window,title:"1–8 / 13"),"Back-page target failed")
            try click(window,L10n.text("Choose Country"));try click(window,"A");try click(window,ForumOnlinePresentation.countryLabel("AU"))
            try await awaitContent(window,"1–1 / 1")
            try require(try shown(window,title:"AUS"),"Independent country response not rendered")
            try screenshot(window,output,"07-independent-country-board")
            try require(queries == [.worldwide(challengeID:event.leaderboardID),.country(challengeID:event.leaderboardID,code:"AU")],"Unexpected/fused board queries")
            try click(window,L10n.text("Back"))
            ForumOnlineDesktopMenu.showBoard(event:otherEvent,archive:archive,window:window,fixtureLoader:fixture){}
            try await awaitContent(window,L10n.text("No verified public scores yet."))
            try screenshot(window,output,"08-second-individual-empty-board")
            try require(queries.last == .worldwide(challengeID:otherEvent.leaderboardID),"Board identity not isolated")
            try click(window,L10n.text("Ranking Privacy"));try click(window,L10n.text("Play Privately"))
            let reopened=MobileForumDailyArchive(directory:root.appendingPathComponent("ranked-profile"))
            let optedOut=try reopened.onlineOutbox()
            try require(optedOut.consent == .disabled && optedOut.identity==nil && optedOut.pendingCount==1,"Opt-out did not atomically replace queued submissions with withdrawal")
            guard case .withdraw(let withdrawal)=optedOut.nextOperation else{throw Failure.badFixture("Missing durable withdrawal")}
            try require(withdrawal.challengeID==event.leaderboardID,"Withdrawal changed board")
            try require(ordinary.records==ordinaryBefore && telemetry.localSavedTotal==localBefore && telemetry.consentDecided==consentBefore,"Ordinary rescue or sharing state changed")
            try require(pristine.tickCount==0 && sourceSession.snapshot.tick==0,"Original session state was modified")
            try screenshot(window,output,"09-opt-out-return-to-board")
            // Verify no actual user records: the only archive mutated is inside
            // the synthetic scratch root, and ordinary records remain untouched.
            print("PASS offscreen native controls: consent three routes, exact 10/10 original Fun 1, initials/country, automatic dedup, pagination, independent scopes/board ID, durable opt-out; ordinary counts unchanged")
        }
        try require(!window.isVisible && !app.isActive,"Probe unexpectedly displayed/activated")
    }
}
#endif
