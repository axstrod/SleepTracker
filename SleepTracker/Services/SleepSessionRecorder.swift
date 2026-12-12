import CoreMotion
import Foundation
import Observation
import SleepKit
import UIKit

/// Mode A: records movement (and optionally loudness) overnight with the iPhone on the mattress.
///
/// iOS suspends apps in the background, so recording continues only while the app keeps running:
/// - with microphone monitoring on, the active audio session keeps the app alive with the screen locked;
/// - without it, the app must stay open on screen (the screen dims and stays on; use a charger).
/// Epochs are saved every 30 seconds. If the app is suspended or killed, the gap is recorded as
/// "no readings" and is never scored as sleep, and the session can be recovered later.
@MainActor
@Observable
final class SleepSessionRecorder {
    enum State: Equatable {
        case idle
        case recording(id: String, start: Date)
        case finishing
    }

    private(set) var state: State = .idle
    private(set) var epochsRecorded = 0
    private(set) var lastActivity: Double = 0
    private(set) var lastSoundLevel: Double?
    private(set) var errorMessage: String?
    /// Sessions that ended without being stopped (app killed, phone restarted).
    private(set) var interruptedSessions: [RecordingSessionSnapshot] = []
    /// The smart alarm for the current session, if one was set.
    private(set) var smartAlarm: SmartAlarmPolicy?
    private(set) var smartAlarmStatus: String?
    private(set) var snoringDetection = false
    private var backupAlarmID: UUID?
    private var smartAlarmFired = false
    private var sessionEpochs: [MotionEpoch] = []

    private let motion = CMMotionManager()
    private let motionQueue = OperationQueue()
    private let sound = SoundLevelMonitor()
    private var accumulator = MotionAccumulator()
    private var epochTask: Task<Void, Never>?
    private var epochStart = Date()
    private let store: SleepDataStore

    init(store: SleepDataStore) {
        self.store = store
        motionQueue.name = "motion"
        motionQueue.maxConcurrentOperationCount = 1
    }

    var isRecording: Bool { if case .recording = state { true } else { false } }

    static var isMotionAvailable: Bool { CMMotionManager().isDeviceMotionAvailable }

    // MARK: Start / stop

    func start(useMicrophone: Bool, recognizeSounds: Bool = false, smartAlarm: SmartAlarmPolicy? = nil) async {
        guard !isRecording else { return }
        errorMessage = nil
        guard motion.isDeviceMotionAvailable else {
            errorMessage = "This iPhone has no motion sensor available."
            return
        }
        let id = "session-\(UUID().uuidString)"
        let now = Date()
        do {
            try await store.sampleStore.createSession(id: id, start: now, usedMicrophone: useMicrophone)
        } catch {
            errorMessage = "Could not create the session: \(error.localizedDescription)"
            return
        }

        accumulator = MotionAccumulator()
        epochStart = now
        epochsRecorded = 0
        sessionEpochs = []
        smartAlarmFired = false
        snoringDetection = false
        motion.deviceMotionUpdateInterval = 0.1
        motion.startDeviceMotionUpdates(to: motionQueue, withHandler: Self.makeMotionHandler(accumulator))

        if useMicrophone {
            if await SoundLevelMonitor.requestPermission() {
                do {
                    try sound.start(accumulator: accumulator, recognizeSounds: recognizeSounds)
                    snoringDetection = sound.recognitionRunning
                    if recognizeSounds && !snoringDetection {
                        errorMessage = "Snoring detection isn't available on this iPhone. Loudness is still measured."
                    }
                } catch {
                    errorMessage = "Microphone unavailable (\(error.localizedDescription)). Keep the app open on screen."
                }
            } else {
                errorMessage = "Microphone access was declined. Keep the app open on screen so recording continues."
            }
        }
        UIApplication.shared.isIdleTimerDisabled = true
        state = .recording(id: id, start: now)
        await armSmartAlarm(smartAlarm)
        scheduleEpochs(sessionID: id)
    }

    /// Stops recording, estimates sleep and saves the result.
    func stop() async {
        guard case let .recording(id, start) = state else { return }
        state = .finishing
        epochTask?.cancel()
        await flushEpochs(sessionID: id, upTo: Date())
        motion.stopDeviceMotionUpdates()
        sound.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        disarmSmartAlarm()
        await finalize(sessionID: id, start: start, end: Date(), state: .finished)
        state = .idle
    }

    /// Throws away the current session without saving an estimate.
    func discard() async {
        guard case let .recording(id, _) = state else { return }
        epochTask?.cancel()
        motion.stopDeviceMotionUpdates()
        sound.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        disarmSmartAlarm()
        try? await store.sampleStore.deleteSession(id: id)
        state = .idle
    }

    // MARK: Interrupted sessions

    /// Finds sessions left in the recording state (for example after the app was closed overnight).
    func checkForInterruptedSessions() async {
        guard !isRecording else { return }
        let sessions = (try? await store.sampleStore.sessions()) ?? []
        interruptedSessions = sessions.filter { $0.state == .recording }
    }

    /// Saves an interrupted session using the data recorded up to its last saved epoch.
    func recover(_ session: RecordingSessionSnapshot) async {
        let end = session.lastEpochAt ?? session.start
        await finalize(sessionID: session.id, start: session.start, end: end, state: .interrupted)
        interruptedSessions.removeAll { $0.id == session.id }
    }

    func discardInterrupted(_ session: RecordingSessionSnapshot) async {
        try? await store.sampleStore.deleteSession(id: session.id)
        interruptedSessions.removeAll { $0.id == session.id }
    }

    // MARK: Internals

    private func finalize(sessionID: String, start: Date, end: Date, state: RecordingState) async {
        do {
            let sessions = try await store.sampleStore.sessions()
            let epochs = sessions.first { $0.id == sessionID }?.epochs ?? []
            let samples = MotionSleepEstimator().estimateSamples(sessionID: sessionID, start: start, end: max(start, end), epochs: epochs)
            try await store.sampleStore.upsert(sleep: samples)
            try await store.sampleStore.finishSession(id: sessionID, end: end, state: state)
            await store.reload()
        } catch {
            errorMessage = "Could not save the session: \(error.localizedDescription)"
        }
    }

    private func scheduleEpochs(sessionID: String) {
        epochTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(MotionSleepEstimator.epochLength))
                guard !Task.isCancelled, let self else { return }
                await self.flushEpochs(sessionID: sessionID, upTo: Date())
            }
        }
    }

    /// Closes every whole epoch up to `now`. If the app was suspended, the missing epochs are saved
    /// with zero readings so the estimator treats them as unknown.
    private func flushEpochs(sessionID: String, upTo now: Date) async {
        let length = MotionSleepEstimator.epochLength
        var produced: [MotionEpoch] = []
        var first = true
        while now.timeIntervalSince(epochStart) >= length {
            if first {
                produced.append(accumulator.flush(epochStart: epochStart))
                first = false
            } else {
                produced.append(MotionEpoch(start: epochStart, meanActivity: 0, peakActivity: 0, sampleCount: 0))
            }
            epochStart = epochStart.addingTimeInterval(length)
        }
        guard !produced.isEmpty else { return }
        if let last = produced.last(where: { $0.sampleCount > 0 }) {
            lastActivity = last.meanActivity
            lastSoundLevel = last.soundLevel
        }
        epochsRecorded += produced.count
        sessionEpochs.append(contentsOf: produced)
        try? await store.sampleStore.appendEpochs(produced, toSession: sessionID)
        await checkSmartAlarm()
    }

    // MARK: Smart alarm

    /// Sets a backup alarm at the end of the window right away, so it rings even if iOS stops the app.
    private func armSmartAlarm(_ policy: SmartAlarmPolicy?) async {
        smartAlarm = policy
        smartAlarmStatus = nil
        guard let policy else { return }
        if let id = await WakeAlarmScheduler.scheduleOneOff(at: policy.windowEnd) {
            backupAlarmID = id
            smartAlarmStatus = "Smart alarm between \(Fmt.time(policy.windowStart)) and \(Fmt.time(policy.windowEnd))"
        } else {
            await NotificationScheduler.notify(at: policy.windowEnd, title: "Time to wake up", body: "End of your wake-up window.")
            smartAlarmStatus = "Alarms aren't allowed, so a notification will be used at \(Fmt.time(policy.windowEnd)). Allow alarms in Settings for a real alarm."
        }
    }

    private func checkSmartAlarm() async {
        guard let policy = smartAlarm, !smartAlarmFired else { return }
        switch policy.decide(now: Date(), epochs: sessionEpochs) {
        case .wait, .wakeAtWindowEnd:
            // At the window end the backup alarm (or notification) is already scheduled.
            return
        case .wakeOnMovement:
            smartAlarmFired = true
            if let backupAlarmID { WakeAlarmScheduler.cancel(backupAlarmID) }
            backupAlarmID = nil
            if await WakeAlarmScheduler.scheduleOneOff(at: Date().addingTimeInterval(2)) == nil {
                await NotificationScheduler.notify(at: Date().addingTimeInterval(2), title: "Good morning", body: "You're stirring inside your wake-up window.")
            }
            smartAlarmStatus = "Woke you at \(Fmt.time(Date())) when movement was detected"
        }
    }

    private func disarmSmartAlarm() {
        if let backupAlarmID { WakeAlarmScheduler.cancel(backupAlarmID) }
        backupAlarmID = nil
        smartAlarm = nil
    }

    /// Built outside the main actor: Core Motion calls it on `motionQueue`.
    nonisolated private static func makeMotionHandler(_ accumulator: MotionAccumulator) -> CMDeviceMotionHandler {
        { motion, _ in
            guard let a = motion?.userAcceleration else { return }
            accumulator.addMotion(magnitude: (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot())
        }
    }
}
