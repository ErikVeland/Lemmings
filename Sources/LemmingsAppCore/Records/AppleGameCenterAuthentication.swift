#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS)
import Foundation
@preconcurrency import GameKit
#if os(macOS)
import AppKit
public typealias GameProgressAuthenticationController = NSViewController
#else
import UIKit
public typealias GameProgressAuthenticationController = UIViewController
#endif

@MainActor public final class AppleGameCenterAuthentication {
    public static let shared = AppleGameCenterAuthentication()

    public typealias Presenter = @MainActor (GameProgressAuthenticationController) -> Void
    public typealias Completion = @MainActor (Result<GameCenterAccount, Error>) -> Void
    private var waiting: [Completion] = []
    private var initialPresenter: Presenter?
    private var requestPresenter: Presenter?
    private var onChange: (@MainActor () -> Void)?
    private var authenticationInProgress = false

    private init() {}

    public var account: GameCenterAccount? {
        let player = GKLocalPlayer.local
        return player.isAuthenticated ? .init(id: player.gamePlayerID, name: player.displayName) : nil
    }

    public func start(present: @escaping Presenter, onChange: @escaping @MainActor () -> Void) {
        initialPresenter = present
        self.onChange = onChange
        if account != nil { onChange() }
        else if !authenticationInProgress { installHandler() }
    }

    public func authenticate(present: @escaping Presenter, completion: @escaping Completion) {
        guard ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted" else {
            completion(.failure(URLError(.notConnectedToInternet)))
            return
        }
        if let account { completion(.success(account)); return }
        waiting.append(completion)
        requestPresenter = present
        if !authenticationInProgress { installHandler() }
    }

    private func installHandler() {
        authenticationInProgress = true
        GKLocalPlayer.local.authenticateHandler = { controller, error in
            Task { @MainActor in
                Self.shared.handle(controller, error: error)
            }
        }
    }

    private func handle(_ controller: GameProgressAuthenticationController?, error: Error?) {
        if let controller {
            (requestPresenter ?? initialPresenter)?(controller)
            return
        }
        authenticationInProgress = false
        requestPresenter = nil
        let requests = waiting
        waiting.removeAll()
        let result: Result<GameCenterAccount, Error> = account.map { .success($0) }
            ?? .failure(error ?? URLError(.userAuthenticationRequired))
        onChange?()
        for completion in requests { completion(result) }
    }
}
#endif
