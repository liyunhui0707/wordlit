import Foundation
import Testing
@testable import DictionaryApp

struct PronunciationTests {
    @Test func arpabetUsesUSVowelsStressAndConsonantsWithoutGuessingUnknownPhones() {
        #expect(AmericanPronunciation.ipa(["B", "AE1", "NG", "K"]) == "ˈbæŋk")
        #expect(AmericanPronunciation.ipa(["B", "R", "IH1", "JH"]) == "ˈbɹɪdʒ")
        #expect(AmericanPronunciation.ipa(["R", "IH0", "K", "AO1", "R", "D"]) == "ɹɪˈkɔɹd")
        #expect(AmericanPronunciation.ipa(["Y", "UW2", "N", "AH0", "V", "ER1", "S", "AH0", "T", "IY0"]) == "ˌjunəˈvɝsəti")
        #expect(AmericanPronunciation.ipa(["INVALID"]) == nil)
    }

    @Test func bundledReadingsAreAvailableOfflineAndUnknownWordsStayUnknown() {
        #expect(AmericanPronunciation.shared.lookup("bank") == ["ˈbæŋk"])
        #expect(AmericanPronunciation.shared.lookup("endeavored") == ["ɪnˈdɛvɚd"])
        #expect(AmericanPronunciation.shared.lookup("endeavor") == ["ɪnˈdɛvɚ"])
        for spelling in ["conceptions", "concep\u{00AD}tions", "concep\u{200B}tions", "conceptions\u{2060}"] {
            #expect(AmericanPronunciation.shared.lookup(spelling) == ["kənˈsɛpʃənz"])
            #expect(AmericanPronunciation.spokenSpelling(spelling) == "conceptions")
        }
        #expect(AmericanPronunciation.shared.lookup("con cep tions").isEmpty)
        let read = AmericanPronunciation.shared.lookup("read")
        #expect(read.contains("ˈɹɛd") && read.contains("ˈɹid"))
        #expect(AmericanPronunciation.shared.lookup("vqxtralen").isEmpty)
        #expect(AmericanPronunciation.shared.lookup("This is a sentence.").isEmpty)
    }

    @Test func classicAndEloquenceVoicesAreExcludedEvenWhenNotFlaggedAsNovelty() {
        #expect(!AmericanVoice.isReadingVoice("com.apple.speech.synthesis.voice.Junior"))
        #expect(!AmericanVoice.isReadingVoice("com.apple.eloquence.en-US.Eddy"))
        #expect(AmericanVoice.isReadingVoice("com.apple.voice.compact.en-US.Samantha"))
        #expect(AmericanVoice.isReadingVoice("com.apple.voice.premium.en-US.Zoe"))
    }

    @MainActor @Test func wordRecordingIsOptInAndMissUsesSelectedIPA() async throws {
        let driver = SilentSpeechDriver()
        let loader = ControlledRecordingLoader()
        let playback = SpeechPlayback(driver: driver, loader: loader)
        playback.toggle("bank", ipa: "bæŋk", wordRecording: true)
        #expect(driver.spoken == ["bank"])
        playback.preferRecordings = true
        playback.toggle("read", ipa: "ɹɛd") // An explicitly selected reading stays local.
        #expect(driver.lastIPA == "ɹɛd")
        playback.toggle("bank", wordRecording: true)
        try await loader.resolve(with: .success(Data([1])))
        for _ in 0..<100 where driver.recordings == 0 { await Task.yield() }
        #expect(driver.recordings == 1 && playback.lastSource?.page != nil)
        playback.toggle("conceptions", ipa: "kənˈsɛpʃənz", wordRecording: true)
        try await loader.resolve(with: .failure(URLError(.notConnectedToInternet)))
        for _ in 0..<100 where driver.lastIPA != "kənˈsɛpʃənz" { await Task.yield() }
        #expect(driver.spoken == ["bank", "read", "conceptions"] && driver.lastIPA == "kənˈsɛpʃənz")
        #expect(playback.lastSource?.page == nil)
        playback.toggle("bank", wordRecording: true)
        try await loader.waitForRequest()
        playback.stop()
        try await loader.resolve(with: .success(Data([2])))
        for _ in 0..<10 { await Task.yield() }
        #expect(driver.recordings == 1 && playback.playingText == nil)
    }

    @MainActor @Test func automaticPlaybackPicksUpAnEnhancedVoiceAfterInstallation() {
        let driver = SilentSpeechDriver()
        let playback = SpeechPlayback(driver: driver)
        driver.voices.insert(.init(id: "enhanced", name: "Sample", quality: .enhanced), at: 0)
        playback.toggle("conceptions")
        #expect(driver.lastVoice == "enhanced")
        playback.voiceID = "synthetic-en-US"
        playback.toggle("interest")
        #expect(driver.lastVoice == "synthetic-en-US")
    }

    @MainActor @Test func playbackIsExplicitCancellableAndNeverFallsBackToAnotherLocale() {
        let driver = SilentSpeechDriver()
        let playback = SpeechPlayback(driver: driver)
        #expect(driver.spoken.isEmpty)
        playback.toggle("bank", ipa: "bæŋk")
        #expect(driver.spoken == ["bank"] && playback.playingText == "bank")
        playback.toggle("bank")
        #expect(playback.playingText == nil && driver.spoken.count == 1)
        playback.toggle("company")
        driver.onFinished?()
        #expect(playback.playingText == nil)
        playback.voiceID = "unavailable-voice"
        playback.toggle("bridge")
        #expect(driver.spoken == ["bank", "company"] && playback.message != nil)
        let unavailable = SilentSpeechDriver(voices: [])
        let noVoice = SpeechPlayback(driver: unavailable)
        noVoice.toggle("bank")
        #expect(unavailable.spoken.isEmpty && noVoice.message != nil)
    }
}

@MainActor
private final class SilentSpeechDriver: SpeechDriver {
    var voices: [AmericanVoice]
    var onFinished: (() -> Void)?
    var spoken: [String] = []
    var lastIPA: String?
    var lastVoice: String?
    init(voices: [AmericanVoice] = [.init(id: "synthetic-en-US", name: "Synthetic US")]) { self.voices = voices }
    var recordings = 0
    func playRecording(_ data: Data, rate: Float, onFailure: @escaping () -> Void) -> Bool { recordings += 1; return true }
    func speak(text: String, ipa: String?, voiceID: String, rate: Float) { spoken.append(text); lastVoice = voiceID; lastIPA = ipa }
    func stop() {}
}

private actor ControlledRecordingLoader: RecordingLoader {
    private var waiting: CheckedContinuation<Data, Error>?

    func audio(for recording: AmericanRecording) async throws -> Data {
        try await withCheckedThrowingContinuation { waiting = $0 }
    }

    func waitForRequest() async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while waiting == nil {
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    func resolve(with result: Result<Data, Error>) async throws {
        try await waitForRequest()
        waiting?.resume(with: result)
        waiting = nil
    }
}
