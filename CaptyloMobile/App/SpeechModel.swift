import Foundation
import Observation

/// The state of the speech model for the UI, and one shared load for everyone who needs it.
@MainActor
@Observable
final class SpeechModel {
    enum Stage: Equatable {
        /// Not on the phone; the user starts the download.
        case missing
        /// Megabytes so far, of `downloadSize`.
        case downloading(Int)
        /// Core ML loads it (long the first time, then short).
        case preparing
        case ready
        case failed
    }

    /// The whole download in megabytes.
    static let downloadSize = 631
    /// No new megabyte for this long shows the stall hint. The library itself waits up to
    /// 30 minutes for a server that does not answer.
    private static let stallLimit: TimeInterval = 20

    private(set) var stage: Stage
    /// The download got nothing for `stallLimit`: usually the network blocks the server.
    private(set) var isStalled = false
    /// The system's words for a network failure, when it was one.
    private(set) var failureReason: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var loadTask: Task<LocalTranscriber, any Error>?
    @ObservationIgnored private var stallTask: Task<Void, Never>?
    @ObservationIgnored private var lastProgress = Date()
    /// Bumped per load, so callbacks of a restarted load change nothing.
    @ObservationIgnored private var generation = 0
    /// Set after the first successful load: until then files on disk may be a partial download.
    private static let installedKey = "speechModel.installed"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        stage = Self.isInstalled(defaults) ? .preparing : .missing
    }

    private static func isInstalled(_ defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: installedKey) && LocalTranscriber.hasFiles
    }

    /// The model is on the phone, so a session may start even while it still loads.
    var canDictate: Bool { stage == .ready || stage == .preparing }

    var isBusy: Bool {
        switch stage {
        case .downloading, .preparing: return true
        case .missing, .ready, .failed: return false
        }
    }

    /// At launch: loads a model that is already here, never downloads by itself.
    func loadIfInstalled() {
        guard Self.isInstalled(defaults) else { return }
        load()
    }

    /// Downloads (when missing) and loads; also the retry after a failure.
    func load() {
        _ = startLoading()
    }

    /// Drops a stuck download and connects again; the bytes on disk are kept.
    func restart() {
        loadTask?.cancel()
        loadTask = nil
        load()
    }

    /// The loaded model, waiting for a load in progress.
    func transcriber() async throws -> LocalTranscriber {
        try await startLoading().value
    }

    private func startLoading() -> Task<LocalTranscriber, any Error> {
        if let loadTask { return loadTask }
        generation += 1
        let generation = generation
        failureReason = nil
        stage = Self.isInstalled(defaults) ? .preparing : .downloading(0)
        watchForStall()
        let task = Task { [weak self] in
            do {
                let transcriber = try await LocalTranscriber.load(
                    onDownload: { [weak self] fraction in
                        Task { @MainActor [weak self] in self?.showDownload(fraction, generation) }
                    },
                    onPrepare: { [weak self] in
                        Task { @MainActor [weak self] in self?.showPreparing(generation) }
                    }
                )
                self?.finished(generation)
                return transcriber
            } catch {
                self?.failed(error, generation)
                throw error
            }
        }
        loadTask = task
        return task
    }

    /// Progress arrives through separate tasks, maybe out of order: it only moves forward.
    private func showDownload(_ fraction: Double, _ generation: Int) {
        let megabytes = Int(fraction * Double(Self.downloadSize))
        guard generation == self.generation, case .downloading(let shown) = stage, megabytes > shown else { return }
        stage = .downloading(megabytes)
        lastProgress = .now
        isStalled = false
    }

    private func watchForStall() {
        stallTask?.cancel()
        isStalled = false
        lastProgress = .now
        stallTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled, case .downloading = self.stage else { return }
                if !self.isStalled, Date.now.timeIntervalSince(self.lastProgress) > Self.stallLimit {
                    self.isStalled = true
                    Log.transcription.notice("Speech model download got nothing for 20 s")
                }
            }
        }
    }

    private func showPreparing(_ generation: Int) {
        guard generation == self.generation, case .downloading = stage else { return }
        stage = .preparing
        isStalled = false
    }

    private func finished(_ generation: Int) {
        guard generation == self.generation else { return }
        defaults.set(true, forKey: Self.installedKey)
        stage = .ready
        Log.transcription.info("Speech model ready")
    }

    private func failed(_ error: any Error, _ generation: Int) {
        guard generation == self.generation else { return }
        loadTask = nil
        isStalled = false
        failureReason = (error as? URLError)?.localizedDescription
        stage = .failed
        Log.transcription.error("Speech model failed to load: \(error.localizedDescription, privacy: .public)")
    }
}
