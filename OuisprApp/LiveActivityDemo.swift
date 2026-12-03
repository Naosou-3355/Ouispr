// OuisprApp/LiveActivityDemo.swift
// DEBUG only: holds the Live Activity in chosen phases, to capture them on a simulator.
#if DEBUG
import ActivityKit
import Foundation
import OuisprCore
import UIKit

/// Shows the Live Activity in the phases named by `OUISPR_LA_DEMO`, so every presentation
/// can be captured headlessly (lot 1.12). A real dictation passes through `ready` in one
/// second and needs a model and a voice; this holds each phase as long as asked.
///
/// Off unless the environment variable is set, for one launch:
/// `SIMCTL_CHILD_OUISPR_LA_DEMO="recording:6,transcribing:6" xcrun simctl launch <udid> com.pivi.dictus`
/// Each step is `phase[:seconds]`, phases `standby`, `paused`, `recording`, `transcribing`,
/// `processing`, `ready`, `failed`; the last step is held. `OUISPR_LA_DEMO_SECOND=<phase>`
/// starts a second activity too, so the island shows a minimal view.
///
/// WHY it turns the app's Live Activity preference off: `LiveActivityManager` adopts any
/// activity it finds when the app goes to the background and ends the others, which would
/// replace the demo with its own standby. Release builds contain none of this.
@MainActor
enum LiveActivityDemo {
    private struct Step {
        let phase: String
        let seconds: Double
    }

    static func runIfRequested() {
        let environment = ProcessInfo.processInfo.environment
        guard let script = environment["OUISPR_LA_DEMO"], !script.isEmpty else { return }
        UserDefaults(suiteName: AppGroup.identifier)?.set(false, forKey: SharedKeys.liveActivityEnabled)
        let steps = script.split(separator: ",").compactMap { item -> Step? in
            let parts = item.split(separator: ":")
            guard let phase = parts.first else { return nil }
            return Step(phase: String(phase), seconds: parts.count > 1 ? Double(parts[1]) ?? 6 : 6)
        }
        let second = environment["OUISPR_LA_DEMO_SECOND"]
        Task {
            // Let the launch's own clean-up end the previous activities first.
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            for activity in Activity<OuisprLiveActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            await play(steps, second: second)
        }
    }

    private static func play(_ steps: [Step], second: String?) async {
        guard let first = steps.first else { return }
        let start = Date().addingTimeInterval(-12)
        let staleDate = Date().addingTimeInterval(3600)
        guard let activity = try? Activity.request(
            attributes: OuisprLiveActivityAttributes(),
            content: .init(state: state(first.phase, start: start, tick: 0), staleDate: staleDate),
            pushType: nil
        ) else { return }
        if let second {
            _ = try? Activity.request(
                attributes: OuisprLiveActivityAttributes(),
                content: .init(state: state(second, start: start, tick: 0), staleDate: staleDate),
                pushType: nil
            )
        }
        // Keeps the process running once the app is sent to the background.
        var backgroundTask = UIBackgroundTaskIdentifier.invalid
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "LiveActivityDemo") {
            UIApplication.shared.endBackgroundTask(backgroundTask)
        }
        var tick = 0
        for (index, step) in steps.enumerated() {
            if index > 0 {
                await activity.update(.init(state: state(step.phase, start: start, tick: tick), staleDate: staleDate))
            }
            // While recording, push a new voice level once a second, as the app does.
            var elapsed = 0.0
            while elapsed < step.seconds {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                elapsed += 1
                tick += 1
                if step.phase == "recording" {
                    await activity.update(.init(state: state(step.phase, start: start, tick: tick), staleDate: staleDate))
                }
            }
        }
        UIApplication.shared.endBackgroundTask(backgroundTask)
    }

    private static func state(_ phase: String, start: Date, tick: Int) -> OuisprLiveActivityAttributes.ContentState {
        // A voice-like pattern that changes every second.
        let pattern: [[Float]] = [
            [0.3, 0.6, 0.9, 0.5, 0.3], [0.2, 0.4, 0.6, 0.8, 0.4], [0.4, 0.9, 0.5, 0.6, 0.2], [0.3, 0.5, 1.0, 0.4, 0.3]
        ]
        switch phase {
        case "paused":
            return .init(phase: .standby, paused: true)
        case "recording":
            return .init(phase: .recording, recordingStartDate: start, waveformLevels: pattern[tick % pattern.count])
        case "transcribing":
            return .init(phase: .transcribing, waveformLevels: [0.3, 0.5, 0.4, 0.5, 0.3])
        case "processing":
            return .init(phase: .processing, waveformLevels: [0.2, 0.5, 0.8, 0.5, 0.2])
        case "ready":
            return .init(phase: .ready, transcriptionPreview: "Rendez-vous demain à dix heures devant la gare.")
        case "failed":
            return .init(phase: .failed)
        default:
            return .init(phase: .standby)
        }
    }
}
#endif
