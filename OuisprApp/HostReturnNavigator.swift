// OuisprApp/HostReturnNavigator.swift
// Sends the user back to the app they dictated in, trying each way of `HostReturnPlan` in turn (lot 1.8).
//
// ⚠️ PRIVATE APPLE API. `systemBack` and `openApplication` call undocumented methods
// (`UIApplication._systemNavigationAction`, `LSApplicationWorkspace`). They are resolved
// at run time and guarded, so a missing method is a logged miss, never a crash. Fine for
// a build installed through AltStore or Xcode; App Review rejects private API, so before
// any App Store submission this file's two private steps must go (delete them and
// `HostReturnPlan` falls back to the scheme table and the gesture, as before lot 1.8).
import Combine
import OuisprCore
import UIKit

/// What the « Dictée en cours » screen needs to know about the return: whether it is
/// still being attempted, or whether every way failed and the gesture must be shown.
@MainActor
final class HostReturnProgress: ObservableObject {
    static let shared = HostReturnProgress()

    /// True once every automatic way back has failed: the screen shows the gesture.
    @Published private(set) var needsManualReturn = false

    private init() {}

    func reset() { needsManualReturn = false }
    func giveUp() { needsManualReturn = true }
}

@MainActor
enum HostReturnNavigator {

    /// How long after a step Ouispr may still be in the foreground before the next step is
    /// tried. iOS leaves `.active` within a frame or two of a successful switch; 0.6 s
    /// leaves room for a slow device without making a failed step feel like a wait.
    static let settleDelay: TimeInterval = 0.6

    /// Bumped by every return: a callback from an earlier chain (a dictation started
    /// again within its two seconds) sees it changed and stops.
    private static var generation = 0

    /// How many settle delays a step may wait while Ouispr is `.inactive` (an alert, a
    /// pulled-down Control Center, the system's own switch) before it is judged.
    static let inactiveWaits = 3

    /// Tries each step until Ouispr leaves the foreground, logging every attempt. Called
    /// once the recording is running (`returnToHostApp`'s wait is unchanged).
    static func returnToHost(hostId: String?) {
        generation += 1
        HostReturnProgress.shared.reset()
        let loggedHostId = hostId ?? "unknown"
        // The user may have left by themselves during the wait (the #853 hold lasts up to
        // seconds). Bringing the host back now would override where they went.
        guard UIApplication.shared.applicationState != .background else {
            PersistentLog.log(.hostReturn(hostId: loggedHostId, outcome: "skipped-background"))
            return
        }
        // The breaker (lot 1.9): a third return inside ten seconds is a loop, whatever
        // the host. The recording goes on; the user swipes back once, by hand.
        guard recordTripIfAllowed() else {
            PersistentLog.log(.hostReturn(hostId: loggedHostId, outcome: "breaker-open"))
            HostReturnProgress.shared.giveUp()
            return
        }
        observeResignActive()
        let chain = Chain(generation: generation, hostId: loggedHostId)
        chain.attempt(HostReturnPlan.steps(hostId: hostId)[...])
    }

    /// One return's walk down the plan.
    @MainActor
    private struct Chain {
        let generation: Int
        let hostId: String

        var isCurrent: Bool { generation == HostReturnNavigator.generation }

        func log(_ outcome: String) {
            PersistentLog.log(.hostReturn(hostId: hostId, outcome: outcome))
        }

        func attempt(_ steps: ArraySlice<HostReturnStep>) {
            guard isCurrent, let step = steps.first else { return }
            let rest = steps.dropFirst()
            let name = HostReturnPlan.logName(step)
            // Read before the step is sent: a resign after this point is the step's doing.
            let resignsAtSend = HostReturnNavigator.resignCount

            switch step {
            case .manual:
                log("manual")
                HostReturnProgress.shared.giveUp()
            case .systemBack:
                trySystemBack(rest: rest, polls: 0)
            case .openApplication(let bundleId):
                guard HostReturnNavigator.openApplication(bundleId: bundleId) else {
                    log("openApplication-refused")
                    attempt(rest)
                    return
                }
                confirm(name, rest: rest, waits: 0, resignsAtSend: resignsAtSend)
            case .urlScheme(let url):
                UIApplication.shared.open(url, options: [:]) { opened in
                    guard opened else {
                        log("open-failed")
                        attempt(rest)
                        return
                    }
                    confirm(name, rest: rest, waits: 0, resignsAtSend: resignsAtSend)
                }
            }
        }

        func trySystemBack(rest: ArraySlice<HostReturnStep>, polls: Int) {
            guard isCurrent else { return }
            let resignsAtSend = HostReturnNavigator.resignCount
            guard let missing = HostReturnNavigator.sendSystemBack() else {
                confirm("systemBack polls=\(polls)", rest: rest, waits: 0, resignsAtSend: resignsAtSend)
                return
            }
            guard missing == "noLink", polls < HostReturnNavigator.linkPolls else {
                log("systemBack-unavailable reason=\(missing) polls=\(polls)")
                attempt(rest)
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                trySystemBack(rest: rest, polls: polls + 1)
            }
        }

        /// A step was sent: it worked once Ouispr is in the background. `.inactive` is not
        /// an answer yet (an alert or the system's switch), so the check waits for it.
        ///
        /// Lot 1.9: one trip per dictation (`HostReturnGuard.afterStep`). If the step took
        /// Ouispr out of `.active` at all and Ouispr is in front again, the host sent the
        /// user back (Notes behind Face ID): the return stops on the gesture instead of
        /// trying the next way, which was the ping-pong.
        func confirm(_ name: String, rest: ArraySlice<HostReturnStep>, waits: Int, resignsAtSend: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + HostReturnNavigator.settleDelay) {
                guard isCurrent else { return }
                let observation: HostReturnGuard.StepObservation
                switch UIApplication.shared.applicationState {
                case .background: observation = .background
                case .inactive: observation = .inactive
                default: observation = .active
                }
                let leftActive = HostReturnNavigator.resignCount > resignsAtSend
                switch HostReturnGuard.afterStep(observation, leftActive: leftActive, waits: waits,
                                                 maxWaits: HostReturnNavigator.inactiveWaits) {
                case .returned:
                    log("returned via=\(name)")
                case .wait:
                    confirm(name, rest: rest, waits: waits + 1, resignsAtSend: resignsAtSend)
                case .stop:
                    log("\(name)-bounced state=\(observation)")
                    HostReturnProgress.shared.giveUp()
                case .tryNext:
                    log("\(name)-stayed")
                    attempt(rest)
                }
            }
        }
    }

    // MARK: - Loop guards (lot 1.9)

    /// How many times Ouispr resigned active since launch: a step compares it before and
    /// after, to know whether it took Ouispr out of the foreground at all.
    private(set) static var resignCount = 0
    private static var resignObserver: NSObjectProtocol?

    private static func observeResignActive() {
        guard resignObserver == nil else { return }
        resignObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { HostReturnNavigator.resignCount += 1 }
        }
    }

    /// Where the breaker keeps when the recent returns started. The app's own defaults,
    /// not the App Group: only OuisprApp returns, and a relaunch inside the window still
    /// has to count the trips before it.
    private static let tripStartsKey = "hostReturn.tripStarts"

    /// Records this return's start and says yes, or says no when `HostReturnGuard` sees a
    /// loop. A refused return is recorded too: while whatever loops keeps asking, the
    /// breaker stays open, and it closes only ten seconds after the last request. Recording
    /// only real trips would let a loop through again two trips at a time.
    private static func recordTripIfAllowed() -> Bool {
        let defaults = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        let recent = HostReturnGuard.recentStarts(defaults.array(forKey: tripStartsKey) as? [Double] ?? [], at: now)
        defaults.set(recent + [now], forKey: tripStartsKey)
        return HostReturnGuard.allowsTrip(at: now, after: recent)
    }

    /// iOS may attach the « ◀ App » link a moment after Ouispr became active, so a missing
    /// link is asked for again every 0.1 s, up to `linkPolls` times, before moving on.
    static let linkPolls = 1

    // MARK: - Private API, guarded

    /// Taps iOS's « ◀ App » back link: `UIApplication._systemNavigationAction` is the
    /// object behind it, and destination 0 is « back ». Returns nil once sent, or what was
    /// missing: `noLink` when iOS shows no link (Ouispr was not opened from another app),
    /// the other reasons when the private methods are gone.
    private static func sendSystemBack() -> String? {
        guard let action = systemNavigationAction() else { return "noLink" }

        let destinationsSelector = NSSelectorFromString("destinations")
        if action.responds(to: destinationsSelector),
           let destinations = action.perform(destinationsSelector)?.takeUnretainedValue() as? [NSNumber],
           !destinations.contains(0) {
            return "noBackDestination"
        }

        let sendSelector = NSSelectorFromString("sendResponseForDestination:")
        guard action.responds(to: sendSelector), let method = action.method(for: sendSelector) else { return "noSend" }
        typealias SendResponse = @convention(c) (AnyObject, Selector, Int) -> Void
        let send = unsafeBitCast(method, to: SendResponse.self)
        send(action, sendSelector, 0)
        return nil
    }

    /// The object behind the « ◀ App » link, from the application. Only the underscored
    /// getter, whose return is an object or nil: asking other owners or names risks a
    /// selector that returns a non-object, which `perform` would mistake for one.
    private static func systemNavigationAction() -> NSObject? {
        let selector = NSSelectorFromString("_systemNavigationAction")
        guard UIApplication.shared.responds(to: selector) else { return nil }
        return UIApplication.shared.perform(selector)?.takeUnretainedValue() as? NSObject
    }

    /// Brings `bundleId` to the front as the app switcher does, resuming it where it was.
    /// Returns false when the workspace is unavailable or refuses.
    private static func openApplication(bundleId: String) -> Bool {
        guard let workspaceClass = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type else { return false }
        let defaultSelector = NSSelectorFromString("defaultWorkspace")
        guard workspaceClass.responds(to: defaultSelector),
              let workspace = workspaceClass.perform(defaultSelector)?.takeUnretainedValue() as? NSObject
        else { return false }

        let openSelector = NSSelectorFromString("openApplicationWithBundleID:")
        guard workspace.responds(to: openSelector), let method = workspace.method(for: openSelector) else { return false }
        typealias OpenApplication = @convention(c) (AnyObject, Selector, NSString) -> Bool
        let open = unsafeBitCast(method, to: OpenApplication.self)
        return open(workspace, openSelector, bundleId as NSString)
    }
}
