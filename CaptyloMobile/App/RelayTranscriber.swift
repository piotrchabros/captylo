import Foundation

/// One take through the Captylo relay (Pro session), with the language left to the cloud in
/// `LanguageMode.auto` and one pinned retry when it heard neither Polish nor English.
struct RelayTranscriber: Sendable {
    struct Result: Sendable, Equatable {
        var text: String
        /// "pl" or "en" when known.
        var language: String?
    }

    private let stt: ElevenLabsSTT

    init(token: String, baseURL: URL = AccountClient.resolveBaseURL()) {
        let credential = CloudCredential.relay(token: token, baseURL: baseURL)
        stt = ElevenLabsSTT(
            session: HTTP.uploadSession,
            credentialProvider: { .value(credential) },
            retrySession: { HTTP.makeEphemeral() }
        )
    }

    func transcribe(wav: Data, audioSeconds: Double, mode: LanguageMode, fallback: String) async throws -> Result {
        let first = try await stt.transcribeDetected(request(wav: wav, audioSeconds: audioSeconds, language: mode.requestLanguage))
        if let pinned = mode.requestLanguage {
            return Result(text: first.text, language: pinned)
        }
        switch LanguagePolicy.decide(detectedCode: first.languageCode, fallback: fallback) {
        case .accept(let detected):
            return Result(text: first.text, language: detected)
        case .retry(let language):
            Log.transcription.notice("Keyboard take detected as \(first.languageCode ?? "-", privacy: .public), retrying as \(language, privacy: .public)")
            do {
                let second = try await stt.transcribeDetected(request(wav: wav, audioSeconds: audioSeconds, language: language))
                return Result(text: second.text, language: language)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // The first answer is still text the user said; better than nothing.
                return Result(text: first.text, language: nil)
            }
        }
    }

    private func request(wav: Data, audioSeconds: Double, language: String?) -> STTRequest {
        STTRequest(
            wav: wav,
            fileName: "\(UUID().uuidString).wav",
            model: ElevenLabsSTT.modelID,
            language: language,
            vocabulary: [],
            audioSeconds: audioSeconds
        )
    }
}
