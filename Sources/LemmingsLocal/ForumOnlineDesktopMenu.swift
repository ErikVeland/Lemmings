#if os(macOS)
import AppKit
import LemmingsMobileCore
import NxlvKit

@MainActor enum ForumOnlineDesktopMenu {
    static func offerIfUndecided(archive:MobileForumDailyArchive,window:NSWindow,candidateEnabled:Bool=ForumOnlinePresentation.candidateEnabled(),completion:@escaping ()->Void) {
        MobileForumDailyArchive.resumeExistingOnlineArchives()
        archive.resumeOnline()
        guard candidateEnabled, (try? archive.onlineOutbox().consent) == .undecided else { completion(); return }
        showConsent(archive:archive,window:window,completion:completion)
    }
    static func showConsent(archive:MobileForumDailyArchive,window:NSWindow,completion:@escaping ()->Void) {
        let page=GameMenuPage(title:L10n.text("Optional Daily Rankings"))
        page.setStatistics(ForumOnlinePresentation.consentText + [ForumOnlinePresentation.status(try? archive.onlineOutbox())],wrapRows:true)
        let choose:(Bool?)->Void = { [weak page] value in
            guard let page else { return }
            do { if let value {try archive.setOnlineConsent(value)} }
            catch { GameScreen.shared.message(L10n.text("Daily Rankings"),detail:L10n.text("Preference could not be saved."));return }
            GameScreen.shared.dismiss(page);completion()
        }
        let focus=page.addPrimaryAction(L10n.text("Enable Automatic Ranking")) {choose(true)}
        page.addSecondaryAction(L10n.text("Play Privately")) {choose(false)}
        page.backTitle=L10n.text("Not now");page.onBack={choose(nil)}
        GameScreen.shared.present(page,owner:window,focus:focus)
    }

    /// Shared by all four native desktop result paths. Returning to the hub
    /// after the first verified eligible completion cannot bypass the prompt.
    static func finishIdentityIfNeeded(archive:MobileForumDailyArchive,window:NSWindow,candidateEnabled:Bool=ForumOnlinePresentation.candidateEnabled(),completion:@escaping ()->Void) {
        guard candidateEnabled,(try? archive.onlineOutbox().needsIdentity)==true else {completion();return}
        showIdentity(archive:archive,window:window,completion:completion)
    }

    static func showIdentity(archive:MobileForumDailyArchive,window:NSWindow,draft:String="",country:String?=nil,completion:@escaping ()->Void) {
        guard (try? archive.onlineOutbox().needsIdentity) == true else {completion();return}
        let page=GameMenuPage(title:L10n.text("Public Initials"),subtitle:draft.isEmpty ? "—":draft)
        let focus=page.addPrimaryAction(L10n.text("Save Initials")) { [weak page] in
            guard let page,let identity=ForumOnlinePresentation.identity(draft,country:country) else {return}
            do { try archive.setOnlineIdentity(identity);GameScreen.shared.dismiss(page);completion() }
            catch {GameScreen.shared.message(L10n.text("Daily Rankings"),detail:L10n.text("Initials could not be saved."))}
        }
        focus.isEnabled=ForumOnlinePresentation.identity(draft,country:country) != nil
        page.addSecondaryAction(ForumOnlinePresentation.countryLabel(country)) { [weak page] in
            guard let page else{return}
            GameScreen.shared.dismiss(page)
            chooseCountry(window:window,worldwide:false,previous:country) { selection in
                showIdentity(archive:archive,window:window,draft:draft,country:selection,completion:completion)
            }
        }
        let del=page.addSecondaryAction(L10n.text("Delete Letter"),at:1) { [weak page] in
            guard let page else{return};GameScreen.shared.dismiss(page)
            showIdentity(archive:archive,window:window,draft:String(draft.dropLast()),country:country,completion:completion)
        }
        del.isEnabled = !draft.isEmpty
        for (index,letter) in Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init).enumerated() {
            let button=page.addListAction(letter,at:index) { [weak page] in
                guard let page else{return};GameScreen.shared.dismiss(page)
                showIdentity(archive:archive,window:window,draft:ForumOnlinePresentation.adding(letter,to:draft),country:country,completion:completion)
            }
            button.isEnabled=draft.utf8.count<3
        }
        page.backTitle=L10n.text("Later")
        page.onBack={ [weak page] in if let page {GameScreen.shared.dismiss(page);completion()} }
        GameScreen.shared.present(page,owner:window,focus:focus.isEnabled ? focus:nil)
    }
    private static func chooseCountry(window:NSWindow,worldwide:Bool,group:String?=nil,previous:String?=nil,completion:@escaping (String?)->Void) {
        let page=GameMenuPage(title:L10n.text("Choose Country"))
        let noCountry=page.addPrimaryAction(worldwide ? L10n.text("Worldwide"):L10n.text("No country")) { [weak page] in
            guard let page else{return};GameScreen.shared.dismiss(page);completion(nil)
        }
        if let group {
            for (index,code) in ForumOnlinePresentation.countries(group:group).enumerated() {
                page.addListAction(ForumOnlinePresentation.countryLabel(code),at:index) { [weak page] in if let page {GameScreen.shared.dismiss(page);completion(code)} }
            }
        } else {
            for (index,letter) in ForumOnlinePresentation.countryGroups.enumerated() {
                page.addListAction(letter,at:index) { [weak page] in if let page {GameScreen.shared.dismiss(page);chooseCountry(window:window,worldwide:worldwide,group:letter,previous:previous,completion:completion)} }
            }
        }
        page.onBack={ [weak page] in
            guard let page else{return};GameScreen.shared.dismiss(page)
            if group != nil { chooseCountry(window:window,worldwide:worldwide,previous:previous,completion:completion) }
            else {completion(previous)}
        }
        GameScreen.shared.present(page,owner:window,focus:noCountry)
    }
    typealias BoardLoader = @MainActor (ForumOnlineBoardQuery) async -> ForumOnlineBoardState
    /// The optional loader is an internal offscreen fixture seam. Production
    /// callers omit it and can only use the signed HTTPS endpoint capability.
    static func showBoard(event:ForumMixedEvent,archive:MobileForumDailyArchive,window:NSWindow,country:String?=nil,fixtureLoader:BoardLoader?=nil,completion:@escaping ()->Void) {
        let page=GameMenuPage(title:country.map{ForumOnlinePresentation.countryLabel($0)} ?? L10n.text("Worldwide Rankings"),
            subtitle:MobileForumDaily.dateLabel(event.utcDay)+" · "+MobileForumDaily.mixedTitle(event))
        let local=[L10n.text("Personal best")+": "+((try? archive.best(event)) ?? L10n.text("No verified finish yet"))]
        let loader:BoardLoader?
        if let fixtureLoader {loader=fixtureLoader}
        else if let endpoint=ForumOnlineEndpoint.configured() {
            loader={query in (try? await ForumOnlineHTTP(endpoint:endpoint).board(query)) ?? .failed}
        } else {loader=nil}
        var state:ForumOnlineBoardState=loader == nil ? .unavailable:.loading
        var offset=0
        let pageSize=8
        let reload: (String?) -> Void = { [weak page] selection in
            guard let page else{return};GameScreen.shared.dismiss(page)
            showBoard(event:event,archive:archive,window:window,country:selection,fixtureLoader:fixtureLoader,completion:completion)
        }
        let global=page.addPrimaryAction(L10n.text(country == nil && loader != nil ? "Refresh":"Worldwide")) {reload(nil)}
        global.isEnabled=country != nil || loader != nil
        page.addSecondaryAction(L10n.text("Choose Country")) { [weak page] in
            guard let page else{return};GameScreen.shared.dismiss(page);chooseCountry(window:window,worldwide:true,previous:country) {selected in
                showBoard(event:event,archive:archive,window:window,country:selected,fixtureLoader:fixtureLoader,completion:completion)
            }
        }
        page.addSecondaryAction(L10n.text("Ranking Privacy"),at:1) { [weak page] in
            guard let page else{return};GameScreen.shared.dismiss(page)
            showConsent(archive:archive,window:window) {showBoard(event:event,archive:archive,window:window,country:country,fixtureLoader:fixtureLoader,completion:completion)}
        }
        if (try? archive.onlineOutbox().needsIdentity) == true {
            page.addSecondaryAction(L10n.text("Public Initials"),at:1) { [weak page] in
                guard let page else{return};GameScreen.shared.dismiss(page)
                showIdentity(archive:archive,window:window) {showBoard(event:event,archive:archive,window:window,country:country,fixtureLoader:fixtureLoader,completion:completion)}
            }
        }
        // Native statistics are canvas-drawn, not a scrollable table. Paginate
        // rather than draw hundreds of rows behind the footer or offscreen.
        // A single closure boxes the currently loaded rows for these controls.
        var render: (() -> Void)?
        let previous=page.addSecondaryAction(L10n.text("Previous"),at:1) {
            offset=max(0,offset-pageSize);render?()
        }
        let next=page.addSecondaryAction(L10n.text("Next"),at:1) {
            offset+=pageSize;render?()
        }
        render = { [weak page,weak previous,weak next] in
            guard let page,let previous,let next else{return}
            if case .verified(let rows)=state,!rows.isEmpty, country == nil || rows.allSatisfy({$0.country==country}) {
                offset=min(offset,((rows.count-1)/pageSize)*pageSize)
                let end=min(rows.count,offset+pageSize)
                page.setStatistics(local+["\(offset+1)–\(end) / \(rows.count)"]+rows[offset..<end].map(\.label),wrapRows:true)
                previous.isHidden=offset==0;next.isHidden=end==rows.count
            } else {
                page.setStatistics(local+state.details(country:country),wrapRows:true)
                previous.isHidden=true;next.isHidden=true
            }
            page.needsLayout=true
            if GameScreen.shared.contains(page) {
                GameScreen.shared.reattach(relayout:true)
                if let focus=window.firstResponder as? NSView,focus.isHidden {
                    window.makeFirstResponder(next.isHidden ? (previous.isHidden ? global:previous):next)
                }
            }
        }
        render?()
        page.onBack={ [weak page] in if let page {GameScreen.shared.dismiss(page);completion()} }
        GameScreen.shared.present(page,owner:window,focus:global.isEnabled ? global:nil)
        if let loader {
            let query:ForumOnlineBoardQuery=country.map{.country(challengeID:event.leaderboardID,code:$0)} ?? .worldwide(challengeID:event.leaderboardID)
            Task { [weak page] in
                let loaded=await loader(query)
                guard let page,GameScreen.shared.controllerPage(in:window)===page else{return}
                state=loaded;render?()
            }
        }
    }
}
#endif
