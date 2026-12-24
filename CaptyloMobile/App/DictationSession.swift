import AVFoundation
import Foundation
import Observation

/// The app's side of the keyboard: a dictation session keeps the audio engine running in the
/// background, answers the keyboard's commands (`SessionCommand`) and writes `KeyboardState`
/// to the App Group. It ends by itself after `idleLimit` without a take, on an audio
/// interruption (a call) or when the user ends it.
@MainActor
@Observable
final class DictationSession {
    enum Status: Equatable {
        case off
        case ready
        case listening
        case transcribing
    }

    static let idleLimit: TimeInterval = 10 * 60

    private(set) var status: Status = .off
    private(set) var lastError: String?

    @ObservationIgnored private let account: MobileAccount
    @ObservationIgnored private let store: SharedStore
    @ObservationIgnored private let recorder = AudioRecorder()
    @ObservationIgnored private var notifier: DarwinNotifier?
    @ObservationIgnored private var heartbeatTask: Task<Void, Never>?
    @ObservationIgnored private var takeLimitTask: Task<Void, Never>?
    @ObservationIgnored private var transcribeTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var lastActivity = Date()
    @ObservationIgnored private var takeID: Int

    init(account: MobileAccount, store: SharedStore) {
        self.account = account
        self.store = store
        takeID = store.readState().takeID
        // A session from a previous launch is gone.
        store.heartbeat = nil
        store.writeState(KeyboardState(takeID: takeID))
        notifier = DarwinNotifier(names: SessionCommand.allCases.map(\.notificationName)) { [weak self] name in
            guard let command = SessionCommand(notificationName: name) else { return }
            self?.handle(command)
        }
    }

    var isRunning: Bool { status != .off }

    // MARK: Session

    /// Starts the session (the keyboard's link or the app's button). Needs the app in the
    /// foreground: iOS does not start recording from the background.
    func start() async {
        guard status == .off else { return }
        lastError = nil
        guard account.token != nil else {
            lastError = String(localized: "Zaloguj się, aby dyktować.")
            return
        }
        guard account.isPro else {
            lastError = String(localized: "Klawiatura Captylo działa z Captylo Pro.")
            return
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            lastError = String(localized: "Captylo nie ma dostępu do mikrofonu. Włącz go w Ustawieniach.")
            return
        }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker])
            try audio.setActive(true)
            try recorder.start()
        } catch {
            recorder.stop()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            Log.audio.error("Keyboard session failed to start: \(error.localizedDescription, privacy: .public)")
            lastError = String(localized: "Nie udało się uruchomić mikrofonu.")
            return
        }
        status = .ready
        lastActivity = .now
        publish(KeyboardState(phase: .idle, takeID: takeID))
        observeAudioEvents()
        startHeartbeat()
        Log.audio.info("Keyboard session started")
    }

    func end() {
        guard status != .off else { return }
        takeLimitTask?.cancel()
        transcribeTask?.cancel()
        heartbeatTask?.cancel()
        heartbeatTask = nil
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        recorder.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        status = .off
        store.heartbeat = nil
        publish(KeyboardState(phase: .idle, takeID: takeID))
        Log.audio.info("Keyboard session ended")
    }

    private func startHeartbeat() {
        store.heartbeat = .now
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: SharedSession.heartbeatInterval)
                guard let self, !Task.isCancelled else { return }
                if self.status == .ready, Date.now.timeIntervalSince(self.lastActivity) > Self.idleLimit {
                    self.end()
                    return
                }
                self.store.heartbeat = .now
            }
        }
    }

    /// A call or another app taking the mic stops the engine; the session ends and the keyboard
    /// opens the app again on the next tap.
    private func observeAudioEvents() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.end()
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.end()
            }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.restartEngine()
            }
        })
    }

    /// A route change (headphones in or out) stops the engine; start it again on the new input.
    private func restartEngine() {
        guard status != .off else { return }
        let wasListening = status == .listening
        recorder.stop()
        do {
            try recorder.start()
            if wasListening {
                recorder.beginTake()
            }
        } catch {
            Log.audio.error("Keyboard session could not restart the engine: \(error.localizedDescription, privacy: .public)")
            end()
            fail(String(localized: "Mikrofon przestał działać."))
        }
    }

    // MARK: Takes

    private func handle(_ command: SessionCommand) {
        guard status != .off else { return }
        lastActivity = .now
        switch command {
        case .start:
            guard status == .ready else { return }
            recorder.beginTake()
            status = .listening
            publish(KeyboardState(phase: .listening, takeID: takeID, startedAt: .now))
            takeLimitTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(AudioRecorder.maxTakeSeconds))
                guard !Task.isCancelled else { return }
                self?.handle(.stop)
            }
        case .stop:
            guard status == .listening else { return }
            takeLimitTask?.cancel()
            let samples = recorder.endTake()
            status = .transcribing
            publish(KeyboardState(phase: .transcribing, takeID: takeID))
            transcribeTask = Task { [weak self] in
                await self?.transcribe(samples)
            }
        case .cancel:
            takeLimitTask?.cancel()
            transcribeTask?.cancel()
            if status == .listening {
                _ = recorder.endTake()
            }
            status = .ready
            publish(KeyboardState(phase: .idle, takeID: takeID))
        }
    }

    private func transcribe(_ samples: [Float]) async {
        let seconds = Double(samples.count) / Double(AudioRecorder.sampleRate)
        guard seconds >= 0.3 else {
            fail(String(localized: "Nic nie usłyszałem."))
            return
        }
        guard let token = account.token else {
            fail(String(localized: "Zaloguj się w aplikacji Captylo."))
            return
        }
        let mode = store.languageMode
        let fallback = LanguagePolicy.fallbackLanguage(lastDetected: store.lastDetectedLanguage)
        do {
            let wav = await Task.detached(priority: .userInitiated) {
                WAVEncoder.data(samples: samples, sampleRate: AudioRecorder.sampleRate)
            }.value
            let result = try await RelayTranscriber(token: token).transcribe(wav: wav, audioSeconds: seconds, mode: mode, fallback: fallback)
            guard !Task.isCancelled, status == .transcribing else { return }
            if let language = result.language {
                store.lastDetectedLanguage = language
            }
            takeID += 1
            status = .ready
            publish(KeyboardState(phase: .done, takeID: takeID, text: result.text, finishedAt: .now))
        } catch is CancellationError {
            return
        } catch let error as STTError {
            guard !Task.isCancelled else { return }
            fail(Self.message(for: error))
        } catch {
            guard !Task.isCancelled else { return }
            fail(STTError.network(error.localizedDescription).errorDescription ?? "")
        }
    }

    private func fail(_ message: String) {
        takeID += 1
        lastError = message
        if status != .off {
            status = .ready
        }
        publish(KeyboardState(phase: .failed, takeID: takeID, errorMessage: message, finishedAt: .now))
    }

    private func publish(_ state: KeyboardState) {
        store.writeState(state)
        DarwinNotifier.post(SharedSession.stateChanged)
    }

    /// The Mac texts mention the local model; the phone has none.
    static func message(for error: STTError) -> String {
        switch error {
        case .empty:
            return String(localized: "Nic nie usłyszałem.")
        case .quotaExceeded:
            return String(localized: "Limit chmury w tym miesiącu jest wyczerpany.")
        case .missingKey, .unauthorized:
            return String(localized: "Klawiatura Captylo działa z Captylo Pro. Zaloguj się w aplikacji Captylo.")
        default:
            return error.errorDescription ?? String(localized: "Coś poszło nie tak.")
        }
    }
}
