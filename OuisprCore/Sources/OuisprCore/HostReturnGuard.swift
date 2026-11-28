// OuisprCore/Sources/OuisprCore/HostReturnGuard.swift
// The two limits that keep the return to the host app from ever looping (lot 1.9).
import Foundation

/// Decides whether a return to the host app may start, and when a started one must stop.
///
/// WHY (Alex, 28 Nov 2026, a locked note in Notes on Ouispr Beta 1.8): « les applications
/// n'arrêtent pas d'aller de l'une à l'autre sans arrêt, jusqu'à ce que j'interrompe le
/// processus en les fermant ». Lot 1.8 made the return try up to three ways in turn, each
/// judged by whether Ouispr left the foreground. A host that comes up behind Face ID can
/// hand the foreground straight back to Ouispr, and every way tried then is one more
/// trip. Two limits close it whatever the host:
///
/// - **One trip per dictation.** Once a way has taken Ouispr out of `.active`, even for a
///   moment, the return is over: either the user is in their app, or something sent them
///   back, and trying another way is exactly the bounce. Only a way that changed nothing
///   (Ouispr never left `.active`) lets the next one be tried. See `afterStep`.
/// - **A breaker across dictations.** More than `maxTrips` returns started within
///   `window` seconds and the next one does not start: the gesture line shows, the
///   recording carries on, and its text is kept as for any return. See `allowsTrip`.
public enum HostReturnGuard {

    /// At most this many returns may start inside `window`.
    public static let maxTrips = 2
    /// The breaker's window, in seconds.
    public static let window: TimeInterval = 10

    /// What a step's check found once it was sent.
    public enum StepObservation: Equatable, Sendable {
        /// Ouispr is in the background: the user is in their app.
        case background
        /// Ouispr is not `.active` yet (an alert, the system's switch).
        case inactive
        /// Ouispr is `.active`.
        case active
    }

    /// What the return does next.
    public enum StepDecision: Equatable, Sendable {
        /// The user is back in their app: done.
        case returned
        /// Not decided yet: check again after the settle delay.
        case wait
        /// Ouispr left the foreground and came back, or stayed half-gone too long: stop
        /// here and show the gesture. Another way would only send the user back and forth.
        case stop
        /// The way changed nothing: try the next one.
        case tryNext
    }

    /// The decision after a step. `leftActive` is whether Ouispr resigned active at any
    /// moment since the step was sent; `waits` how many settle delays were already spent
    /// waiting on `.inactive`.
    public static func afterStep(_ observation: StepObservation, leftActive: Bool, waits: Int, maxWaits: Int) -> StepDecision {
        switch observation {
        case .background:
            return .returned
        case .inactive:
            return waits < maxWaits ? .wait : .stop
        case .active:
            return leftActive ? .stop : .tryNext
        }
    }

    /// Whether a new return may start at `now`, given when the earlier ones started.
    public static func allowsTrip(at now: TimeInterval, after starts: [TimeInterval]) -> Bool {
        recentStarts(starts, at: now).count < maxTrips
    }

    /// The starts still inside the window at `now`, oldest first: what to keep.
    public static func recentStarts(_ starts: [TimeInterval], at now: TimeInterval) -> [TimeInterval] {
        starts.filter { now - $0 < window && $0 <= now }
    }
}
