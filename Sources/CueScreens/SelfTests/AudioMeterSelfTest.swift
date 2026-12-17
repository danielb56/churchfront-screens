// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import Observation
import os

extension BugfixSelfTest {
    /// Drive the same meter calculations as the timer without opening an audio device.
    static func audioMeterNotifications(_ check: (String, Bool) -> Void) {
        let deck = AudioDeck.meterTestDeck()
        func silence() {
            deck.updateMeters(music: (0, 0), video: (0, 0), videoGain: 1, guide: (0, 0), vocal: (0, 0))
        }
        func signal() {
            deck.updateMeters(music: (1, 0), video: (0, 1), videoGain: 0.5, guide: (1, 0), vocal: (0, 1))
        }
        func allMeters() {
            _ = (deck.levels, deck.musicLevels, deck.videoLevels, deck.guideLevels, deck.vocalLevels)
        }
        func notified(_ read: () -> Void, during tick: () -> Void) -> Bool {
            let changed = OSAllocatedUnfairLock(initialState: false)
            withObservationTracking(read, onChange: { changed.withLock { $0 = true } })
            tick()
            return changed.withLock { $0 }
        }

        check("meter.noIdleUpdates", !notified(allMeters, during: silence))
        check("meter.signalWakesOutput", notified({ _ = deck.levels }, during: signal))
        check("meter.stereoMix", deck.levels.0 == 0 && abs(deck.levels.1 + 6.0206) < 0.001
              && deck.guideLevels == (0, -80) && deck.vocalLevels == (-80, 0))
        check("meter.noSteadyUpdates", !notified(allMeters, during: signal))
        check("meter.inputLeavesOutputAlone", !notified({ _ = deck.levels }, during: {
            deck.updateMeters(music: (1, 0), video: (0, 1), videoGain: 0.5, guide: (0, 0), vocal: (0, 0))
        }) && deck.guideLevels.0 == -1.5 && deck.vocalLevels.1 == -1.5)
        check("meter.falls", notified({ _ = deck.levels }, during: silence) && deck.levels.0 == -1.5)
        for _ in 0..<54 { silence() }
        check("meter.settles", deck.levels == (-80, -80) && !notified(allMeters, during: silence))
    }
}
#endif
