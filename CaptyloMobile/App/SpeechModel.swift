import Foundation
import Observation

/// The state of the speech model for the UI, and one shared load for everyone who needs it.
@MainActor
@Observable
final class SpeechModel {
    enum Stage: Equatable {
        /// Not on the phone; the user starts the download.
        case missing
        /// 0...1
        case downloading(Double)
        /// Core ML loads it (long the first time, then short).
        case preparing
        case ready
        case failed
    }

    private(set) var stage: Stage

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var loadTask: Task<LocalTranscriber, any Error>?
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

    /// The loaded model, waiting for a load in progress.
    func transcriber() async throws -> LocalTranscriber {
        try await startLoading().value
    }

    private func startLoading() -> Task<LocalTranscriber, any Error> {
        if let loadTask { return loadTask }
        stage = Self.isInstalled(defaults) ? .preparing : .downloading(0)
        let task = Task { [weak self] in
            do {
                let transcriber = try await LocalTranscriber.load(
                    onDownload: { [weak self] fraction in
                        Task { @MainActor [weak self] in self?.showDownload(fraction) }
                    },
                    onPrepare: { [weak self] in
                        Task { @MainActor [weak self] in self?.showPreparing() }
                    }
                )
                self?.finished()
                return transcriber
            } catch {
                self?.failed(error)
                throw error
            }
        }
        loadTask = task
        return task
    }

    /// Progress arrives through separate tasks, maybe out of order: it only moves forward.
    private func showDownload(_ fraction: Double) {
        guard case .downloading(let shown) = stage, fraction > shown else { return }
        stage = .downloading(fraction)
    }

    private func showPreparing() {
        guard case .downloading = stage else { return }
        stage = .preparing
    }

    private func finished() {
        defaults.set(true, forKey: Self.installedKey)
        stage = .ready
        Log.transcription.info("Speech model ready")
    }

    private func failed(_ error: any Error) {
        loadTask = nil
        stage = .failed
        Log.transcription.error("Speech model failed to load: \(error.localizedDescription, privacy: .public)")
    }
}
