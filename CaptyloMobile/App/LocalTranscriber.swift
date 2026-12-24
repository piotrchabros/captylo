import FluidAudio
import Foundation

/// The speech model on the phone: Polish and English (and 23 more European languages) without
/// being told which, with punctuation and capitals. It runs on the CPU and the Neural Engine
/// only, because iOS allows no GPU work in the background, where every take is transcribed.
struct LocalTranscriber: Sendable {
    private static let version = AsrModelVersion.ultra

    private let manager: AsrManager

    private init(models: AsrModels) {
        manager = AsrManager(config: .default, models: models)
    }

    /// Whether the files are on the phone. A half-finished download can also say yes; `load`
    /// then resumes it.
    static var hasFiles: Bool {
        AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: version), version: version)
    }

    /// Downloads the model when it is missing (about 630 MB, resumed after an interruption) and
    /// loads it. With the files in place this needs no network. `onDownload` gets 0...1, on any
    /// thread; `onPrepare` is called when the download is done and Core ML takes over.
    static func load(
        onDownload: @escaping @Sendable (Double) -> Void,
        onPrepare: @escaping @Sendable () -> Void
    ) async throws -> LocalTranscriber {
        let models = try await AsrModels.downloadAndLoad(version: version) { progress in
            switch progress.phase {
            case .listing:
                break
            case .downloading:
                // The library gives the download the first half of its scale.
                onDownload(min(1, progress.fractionCompleted * 2))
            case .compiling:
                onPrepare()
            }
        }
        excludeFromBackup()
        return LocalTranscriber(models: models)
    }

    /// The text of one take (16 kHz mono), empty when nobody spoke.
    func transcribe(_ samples: [Float]) async throws -> String {
        var state = TdtDecoderState.make(decoderLayers: Self.version.decoderLayers)
        // The hint only rules out other alphabets (Cyrillic, Greek); it is the same for Polish
        // and English, so it does not pick the language.
        let result = try await manager.transcribe(samples, decoderState: &state, language: .polish)
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The model can be downloaded again, so it must not fill the user's iCloud backup.
    private static func excludeFromBackup() {
        var directory = AsrModels.defaultCacheDirectory(for: version)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
    }
}
