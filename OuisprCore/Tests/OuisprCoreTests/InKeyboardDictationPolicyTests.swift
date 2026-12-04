// OuisprCore/Tests/OuisprCoreTests/InKeyboardDictationPolicyTests.swift
import XCTest
@testable import OuisprCore

final class InKeyboardDictationPolicyTests: XCTestCase {
    private typealias Policy = InKeyboardDictationPolicy

    /// A cold tap the keyboard should take: every condition met, app engine stopped.
    private func coldTap() -> Policy.TapInputs {
        Policy.TapInputs(isBetaBuild: true, systemMajorVersion: 26, speechTranscriberAvailable: true,
                         hasFullAccess: true, microphone: .granted, languageCode: "fr",
                         localeInstalled: true, appHeartbeatAge: nil, appIsForeground: false)
    }

    func testAColdTapInTheBetaIsTakenInTheKeyboard() {
        XCTAssertEqual(Policy.route(coldTap(), enabled: true), .inKeyboard)
    }

    func testThePathIsOffSoEveryTapGoesToTheApp() {
        XCTAssertFalse(Policy.isEnabled)
        XCTAssertEqual(Policy.route(coldTap()), .app(reason: "disabled"))
    }

    func testTheEverydayAppNeverDictatesInTheKeyboard() {
        var inputs = coldTap()
        inputs.isBetaBuild = false
        XCTAssertEqual(Policy.route(inputs, enabled: true), .app(reason: "not-beta"))
    }

    func testAWarmAppKeepsTheTapForParakeet() {
        var inputs = coldTap()
        inputs.appHeartbeatAge = 2.9
        XCTAssertEqual(Policy.route(inputs, enabled: true), .app(reason: "app-warm"))
    }

    func testAStaleHeartbeatIsACold() {
        var inputs = coldTap()
        inputs.appHeartbeatAge = 30
        XCTAssertEqual(Policy.route(inputs, enabled: true), .inKeyboard)
    }

    func testTheHeartbeatThresholdCoversTheIdleThrottle() {
        // The idle engine writes every 3 s: a heartbeat just under 4.5 s is warm.
        var inputs = coldTap()
        inputs.appHeartbeatAge = 4.4
        XCTAssertEqual(Policy.route(inputs, enabled: true), .app(reason: "app-warm"))
        inputs.appHeartbeatAge = 4.6
        XCTAssertEqual(Policy.route(inputs, enabled: true), .inKeyboard)
    }

    func testTypingInsideOuisprLeavesTheTapToTheApp() {
        var inputs = coldTap()
        inputs.appIsForeground = true
        XCTAssertEqual(Policy.route(inputs, enabled: true), .app(reason: "app-foreground"))
    }

    func testBeforeIOS26TheAppKeepsTheTap() {
        var inputs = coldTap()
        inputs.systemMajorVersion = 18
        XCTAssertEqual(Policy.route(inputs, enabled: true), .app(reason: "ios-18"))
    }

    func testWithoutSpeechTranscriberTheAppKeepsTheTap() {
        var inputs = coldTap()
        inputs.speechTranscriberAvailable = false
        XCTAssertEqual(Policy.route(inputs, enabled: true), .app(reason: "no-speechtranscriber"))
    }

    func testARefusedMicrophoneIsSaidInTheKeyboard() {
        var inputs = coldTap()
        inputs.microphone = .denied
        XCTAssertEqual(Policy.route(inputs, enabled: true), .microphoneDenied)
    }

    func testANeverAskedMicrophoneGoesToTheAppWhichCanAsk() {
        var inputs = coldTap()
        inputs.microphone = .undetermined
        XCTAssertEqual(Policy.route(inputs, enabled: true), .app(reason: "microphone-undetermined"))
    }

    func testAutomaticDetectionKeepsTodaysPath() {
        var inputs = coldTap()
        inputs.languageCode = nil
        XCTAssertEqual(Policy.route(inputs, enabled: true), .app(reason: "auto-detect"))
    }

    func testAMissingModelGoesToTheAppAndAnUnknownOneDoesNot() {
        var inputs = coldTap()
        inputs.localeInstalled = false
        XCTAssertEqual(Policy.route(inputs, enabled: true), .app(reason: "locale-fr-missing"))
        inputs.localeInstalled = nil
        XCTAssertEqual(Policy.route(inputs, enabled: true), .inKeyboard)
    }

    func testSafetyNet() {
        func reading(_ elapsed: TimeInterval, audio: Bool = false, ended: Bool = false, dead: Bool = false) -> Policy.SafetyNetReading {
            Policy.SafetyNetReading(elapsed: elapsed, keyboardHasAudio: audio,
                                    captureEndedWithoutAudio: dead, dictationEnded: ended)
        }
        XCTAssertEqual(Policy.safetyNet(reading(1)), .keepWaiting)
        XCTAssertEqual(Policy.safetyNet(reading(3.6)), .openApp)
        XCTAssertEqual(Policy.safetyNet(reading(3.6, audio: true)), .standDown)
        XCTAssertEqual(Policy.safetyNet(reading(0.4, dead: true)), .openApp)
        XCTAssertEqual(Policy.safetyNet(reading(9, ended: true)), .standDown)
    }

    func testAnInterruptionKeepsWhatWasSaid() {
        XCTAssertEqual(Policy.interruption(recordedSeconds: 0.2), .openApp)
        XCTAssertEqual(Policy.interruption(recordedSeconds: 4), .finishKeepingText)
    }

    func testLocaleFollowsTheDeviceRegionWhenTheLanguagesMatch() {
        XCTAssertEqual(Policy.localeIdentifier(languageCode: "fr", deviceLocaleIdentifier: "fr_BE"), "fr_BE")
        XCTAssertEqual(Policy.localeIdentifier(languageCode: "fr", deviceLocaleIdentifier: "fr-FR"), "fr_FR")
        XCTAssertEqual(Policy.localeIdentifier(languageCode: "fr", deviceLocaleIdentifier: "en_US"), "fr_FR")
        XCTAssertEqual(Policy.localeIdentifier(languageCode: "en", deviceLocaleIdentifier: "fr_FR"), "en_US")
    }
}
