import Testing
@testable import CaptyloMobile

struct LanguagePolicyTests {
    @Test func normalizesPolishAndEnglishCodes() {
        #expect(LanguagePolicy.supportedCode("pol") == "pl")
        #expect(LanguagePolicy.supportedCode("PL") == "pl")
        #expect(LanguagePolicy.supportedCode("eng") == "en")
        #expect(LanguagePolicy.supportedCode("en-US") == "en")
        #expect(LanguagePolicy.supportedCode("slk") == nil)
        #expect(LanguagePolicy.supportedCode(" ") == nil)
        #expect(LanguagePolicy.supportedCode(nil) == nil)
    }

    @Test func acceptsPolishEnglishAndUnknown() {
        #expect(LanguagePolicy.decide(detectedCode: "pol", fallback: "en") == .accept(detected: "pl"))
        #expect(LanguagePolicy.decide(detectedCode: "eng", fallback: "pl") == .accept(detected: "en"))
        #expect(LanguagePolicy.decide(detectedCode: nil, fallback: "pl") == .accept(detected: nil))
    }

    @Test func retriesOtherLanguagesWithTheFallback() {
        #expect(LanguagePolicy.decide(detectedCode: "slk", fallback: "pl") == .retry(language: "pl"))
        #expect(LanguagePolicy.decide(detectedCode: "deu", fallback: "en") == .retry(language: "en"))
    }

    @Test func fallbackPrefersTheLastTakeThenThePhone() {
        #expect(LanguagePolicy.fallbackLanguage(lastDetected: "en", preferredLanguages: ["pl-PL"]) == "en")
        #expect(LanguagePolicy.fallbackLanguage(lastDetected: nil, preferredLanguages: ["de-DE", "en-GB"]) == "en")
        #expect(LanguagePolicy.fallbackLanguage(lastDetected: "xx", preferredLanguages: ["de-DE"]) == "pl")
    }

    @Test func languageModeMapsToTheRequest() {
        #expect(LanguageMode.auto.requestLanguage == nil)
        #expect(LanguageMode.polish.requestLanguage == "pl")
        #expect(LanguageMode.english.requestLanguage == "en")
        #expect(LanguageMode.auto.next == .polish)
        #expect(LanguageMode.english.next == .auto)
    }
}
