import AVFoundation
import Foundation
import Testing
@testable import DictionaryApp

@MainActor
struct SpeechBufferTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["WORDLIT_CHECK_HEART"] == "1"),
          arguments: ["necessitated", "clarification", "collaborators", "microbookishness"])
    func installedHeartPackProducesPlayableAudio(word: String) async throws {
        let voice = HeartWordVoice()
        try #require(voice.isInstalled)
        let audio = try await voice.audio(word: word, selectedIPA: nil)
        let player = try AVAudioPlayer(data: audio)
        #expect(player.duration > 0.15 && player.duration < 5)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["WORDLIT_CHECK_HEART"] == "1"))
    func installedHeartRendersConnectedSpeechAcrossChunks() async throws {
        let text = String(repeating: "In 2008, we walked across the bridge to visit the blue house. ", count: 5)
        let audio = try await HeartWordVoice().audio(passage: text + "The final word is silver.")
        let player = try AVAudioPlayer(data: audio)
        #expect(player.duration > 12)
    }

    /// Silent, in-memory synthesis only: never plays to speakers or orders a window front.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DICTIONARY_SPEECH_BUFFER_CHECK"] == "1"), .timeLimit(.minutes(1)), arguments: ["endeavored", "conceptions", "bank"])
    func installedAmericanVoiceProducesAudio(word: String) async throws {
        let voices = SystemSpeechDriver().voices
        let selected = try #require(voices.first)
        let voice = try #require(AVSpeechSynthesisVoice(identifier: selected.id))
        #expect(voice.language == "en-US")
        #expect(!voice.voiceTraits.contains(.isNoveltyVoice) && !voice.voiceTraits.contains(.isPersonalVoice))
        let synthesizer = AVSpeechSynthesizer()
        let ipa = try #require(AmericanPronunciation.shared.lookup(word).first)
        let utterance = AVSpeechUtterance(attributedString: NSAttributedString(string: word,
                attributes: [NSAttributedString.Key(AVSpeechSynthesisIPANotationAttribute): ipa]))
        utterance.voice = voice
        let buffers = SpeechBufferCounter()
        synthesizer.write(utterance) { buffer in buffers.append(buffer) }
        for _ in 0..<500 {
            if buffers.finished { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        synthesizer.stopSpeaking(at: .immediate)
        #expect(buffers.frames > 0 && buffers.finished)
    }
}

private final class SpeechBufferCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var total = 0
    private var done = false
    var frames: Int { lock.withLock { total } }
    var finished: Bool { lock.withLock { done } }
    func append(_ buffer: AVAudioBuffer) {
        guard let pcm = buffer as? AVAudioPCMBuffer else { return }
        lock.withLock { total += Int(pcm.frameLength); if pcm.frameLength == 0 { done = true } }
    }
}
