import AVFoundation
import Foundation
import Testing
@testable import DictionaryApp

struct AmericanRecordingTests {
    @Test func exactSingleWordUsesUSRecordingOnly() throws {
        let recording = try #require(AmericanRecording(word: "Go"))
        #expect(recording.audioURL.absoluteString == "https://upload.wikimedia.org/wikipedia/commons/transcoded/0/0a/En-us-go.ogg/En-us-go.ogg.mp3")
        #expect(recording.filePage.lastPathComponent == "File:En-us-go.ogg")
        #expect(AmericanRecording(word: "conceptions")?.filePage.lastPathComponent == "File:En-us-conceptions.ogg")
        for value in ["hello/world", "two words", "work\n", "", "读音"] {
            #expect(AmericanRecording(word: value) == nil)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["WORDLIT_CHECK_PUBLIC_RECORDING"] == "1"), arguments: ["bank", "ourselves"])
    func publicRecordingDecodesWithoutSpeakerPlayback(word: String) async throws {
        let recording = try #require(AmericanRecording(word: word))
        let loader = CommonsRecordingLoader()
        let data = try await loader.audio(for: recording)
        let player = try AVAudioPlayer(data: data)
        #expect(player.duration > 0.2 && player.duration < 5)
        let cached = try await loader.audio(for: recording)
        #expect(data == cached)
    }
}
