import Combine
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
        #expect(AmericanPronunciation.shared.lookup("characteristic") == ["ˌkɛɹəktəˈɹɪstɪk"])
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

    @MainActor @Test func automaticWordPlaybackUsesSpellingAndAnExplicitReadingUsesIPA() async throws {
        let driver = SilentSpeechDriver()
        let loader = ControlledRecordingLoader()
        let playback = SpeechPlayback(driver: driver, loader: loader)
        playback.toggle("bank", isWord: true)
        #expect(driver.spoken == ["bank"] && driver.lastIPA == nil)
        playback.preferRecordings = true
        playback.toggle("read", ipa: "ɹɛd", isWord: true) // An explicitly selected reading stays local.
        #expect(driver.lastIPA == "ɹɛd")
        playback.toggle("bank", isWord: true)
        try await loader.resolve(with: .success(Data([1])))
        for _ in 0..<100 where driver.recordings == 0 { await Task.yield() }
        #expect(driver.recordings == 1 && playback.lastSource?.page != nil)
        playback.toggle("necessitated", isWord: true)
        try await loader.resolve(with: .failure(URLError(.notConnectedToInternet)))
        for _ in 0..<100 where driver.spoken.last != "necessitated" { await Task.yield() }
        #expect(driver.spoken == ["bank", "read", "necessitated"] && driver.lastIPA == nil)
        #expect(playback.lastSource?.page == nil)
        playback.toggle("bank", isWord: true)
        try await loader.waitForRequest()
        playback.stop()
        try await loader.resolve(with: .success(Data([2])))
        for _ in 0..<10 { await Task.yield() }
        #expect(driver.recordings == 1 && playback.playingText == nil)
    }

    @MainActor @Test func heartOnlyUsesSelectedWordOrExplicitReadingEvenWithLegacyRecordingsEnabled() async throws {
        let driver = SilentSpeechDriver()
        let loader = ControlledRecordingLoader()
        let heart = TestHeartVoice()
        let playback = SpeechPlayback(driver: driver, loader: loader, heart: heart)
        playback.preferRecordings = true
        playback.useHeart = true
        for word in ["bank", "necessitated", "microbookishness"] {
            playback.toggle(word, isWord: true)
            try await waitForSource(playback, "本机合成 · Kokoro Heart")
        }
        playback.toggle("read", ipa: "ˈɹɛd", isWord: true)
        try await waitForSource(playback, "本机合成 · Kokoro Heart")
        #expect(await heart.words == ["bank", "necessitated", "microbookishness", "read"])
        #expect(await heart.readings == [nil, nil, nil, "ˈɹɛd"])
        #expect(await loader.requests == 0)
        #expect(driver.spoken.isEmpty)
        playback.toggle("A complete sentence.")
        try await waitForSource(playback, "本机合成 · Kokoro Heart")
        #expect(await heart.passages == ["A complete sentence."])
        #expect(driver.spoken.isEmpty && driver.recordings == 5)
        #expect(await loader.requests == 0)
    }

    @MainActor @Test(.timeLimit(.minutes(1))) func failedHeartWordReportsErrorAndCancelledWordStaysSilent() async throws {
        let driver = SilentSpeechDriver()
        let playback = SpeechPlayback(driver: driver, heart: FailingHeartVoice())
        playback.useHeart = true
        playback.toggle("necessitated", isWord: true)
        // The main actor also hosts native window tests. Wait for the published error
        // even if that actor is busy when synthesis finishes.
        for await message in playback.$message.values {
            if message != nil { break }
        }
        #expect(playback.message != nil && playback.playingText == nil)
        #expect(driver.spoken.isEmpty && driver.recordings == 0)
        playback.toggle("The robin landed by the river.")
        playback.stop()
        try await Task.sleep(for: .milliseconds(30))
        #expect(playback.message == nil && playback.playingText == nil && driver.spoken.isEmpty)
    }

    @MainActor private func waitForSource(_ playback: SpeechPlayback, _ label: String) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while playback.lastSource?.label != label {
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(2))
        }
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

    var requests = 0
    func audio(for recording: AmericanRecording) async throws -> Data {
        requests += 1
        return try await withCheckedThrowingContinuation { waiting = $0 }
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

private actor TestHeartVoice: HeartVoiceRendering {
    nonisolated var isInstalled: Bool { true }
    var passages: [String] = []
    func audio(passage: String) async throws -> Data {
        passages.append(passage)
        return Data([3])
    }
    var words: [String] = []
    var readings: [String?] = []
    func audio(word: String, selectedIPA: String?) async throws -> Data {
        words.append(word)
        readings.append(selectedIPA)
        return Data([2])
    }
}

private struct FailingHeartVoice: HeartVoiceRendering {
    func audio(passage: String) async throws -> Data {
        try await Task.sleep(for: .milliseconds(5))
        throw CocoaError(.fileReadCorruptFile)
    }
    let isInstalled = true
    func audio(word: String, selectedIPA: String?) async throws -> Data {
        try await Task.sleep(for: .milliseconds(5))
        throw CocoaError(.fileReadCorruptFile)
    }
}
