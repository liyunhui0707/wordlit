import AVFoundation
import SwiftUI

struct AmericanVoice: Identifiable, Equatable {
    let id: String
    let name: String
    var quality: AVSpeechSynthesisVoiceQuality = .default

    var displayName: String {
        if quality == .premium { return "\(name)（优质）" }
        if quality == .enhanced { return "\(name)（增强）" }
        return id.contains(".super-compact.") ? "\(name)（精简）" : "\(name)（标准）"
    }

    // Some classic voices (including Junior) report no novelty trait on macOS.
    static func isReadingVoice(_ id: String) -> Bool {
        guard id.hasPrefix("com.apple."), !id.hasPrefix("com.apple.eloquence.") else { return false }
        return !["Fred", "Junior", "Kathy", "Ralph"].contains { id == "com.apple.speech.synthesis.voice." + $0 }
    }
}

@MainActor
protocol SpeechDriver: AnyObject {
    var voices: [AmericanVoice] { get }
    var onFinished: (() -> Void)? { get set }
    func playRecording(_ data: Data, rate: Float, onFailure: @escaping () -> Void) -> Bool
    func speak(text: String, ipa: String?, voiceID: String, rate: Float)
    func stop()
}

@MainActor
final class SystemSpeechDriver: NSObject, SpeechDriver, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var recordingFailure: (() -> Void)?
    private let synthesizer = AVSpeechSynthesizer()
    private var current: AVSpeechUtterance?
    var onFinished: (() -> Void)?
    var voices: [AmericanVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language == "en-US" && AmericanVoice.isReadingVoice($0.identifier) &&
            !$0.voiceTraits.contains(.isNoveltyVoice) && !$0.voiceTraits.contains(.isPersonalVoice)
        }.sorted {
            if $0.quality != $1.quality { return $0.quality.rawValue > $1.quality.rawValue }
            if ($0.name == "Samantha") != ($1.name == "Samantha") { return $0.name == "Samantha" }
            return $0.identifier < $1.identifier
        }
            .map { AmericanVoice(id: $0.identifier, name: $0.name, quality: $0.quality) }
    }
    override init() { super.init(); synthesizer.delegate = self }
    func speak(text: String, ipa: String?, voiceID: String, rate: Float) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance: AVSpeechUtterance
        if let ipa {
            utterance = AVSpeechUtterance(attributedString: NSAttributedString(string: text,
                attributes: [NSAttributedString.Key(AVSpeechSynthesisIPANotationAttribute): ipa]))
        } else { utterance = AVSpeechUtterance(string: text) }
        utterance.voice = AVSpeechSynthesisVoice(identifier: voiceID)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * rate
        current = utterance; synthesizer.speak(utterance)
    }
    func playRecording(_ data: Data, rate: Float, onFailure: @escaping () -> Void) -> Bool {
        guard let player = try? AVAudioPlayer(data: data) else { return false }
        player.delegate = self
        player.enableRate = true
        player.rate = rate
        guard player.play() else { return false }
        self.player = player
        recordingFailure = onFailure
        return true
    }

    func stop() {
        recordingFailure = nil
        player?.stop()
        player = nil
        current = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in finishRecording(player, success: flag) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in finishRecording(player, success: false) }
    }

    private func finishRecording(_ player: AVAudioPlayer, success: Bool) {
        guard self.player === player else { return }
        let completion = success ? onFinished : recordingFailure
        self.player = nil
        recordingFailure = nil
        completion?()
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.current === utterance else { return }
            self.current = nil; self.onFinished?()
        }
    }
}

@MainActor
final class SpeechPlayback: ObservableObject {
    static let shared = SpeechPlayback(driver: SystemSpeechDriver(), preferences: .standard)
    @Published var preferRecordings: Bool {
        didSet { preferences?.set(preferRecordings, forKey: "preferAmericanRecordings"); stop() }
    }
    @Published var useHeart: Bool {
        didSet { preferences?.set(useHeart, forKey: "useHeartForWords"); stop() }
    }
    var heartInstalled: Bool { heart.isInstalled }
    private let heart: HeartVoiceRendering

    @Published private(set) var lastSource: (text: String, label: String, page: URL?)?
    @Published private(set) var playingText: String?
    @Published private(set) var message: String?
    @Published var voiceID: String { didSet { preferences?.set(voiceID, forKey: "preferredAmericanSpeechVoice"); stop() } }
    @Published var rate: Double { didSet { preferences?.set(rate, forKey: "americanSpeechRate") } }
    @Published private(set) var voices: [AmericanVoice]
    private let driver: SpeechDriver
    private let preferences: UserDefaults?

    private let loader: RecordingLoader
    private var pending: Task<Void, Never>?

    init(driver: SpeechDriver, preferences: UserDefaults? = nil, loader: RecordingLoader = CommonsRecordingLoader(),
         heart: HeartVoiceRendering = HeartWordVoice()) {
        self.heart = heart
        useHeart = preferences?.bool(forKey: "useHeartForWords") ?? false
        self.loader = loader
        self.preferRecordings = preferences?.bool(forKey: "preferAmericanRecordings") ?? false
        self.driver = driver; self.preferences = preferences
        let installed = driver.voices
        voices = installed
        let legacy = installed.first { $0.id == preferences?.string(forKey: "americanSpeechVoice") }
        // Older versions persisted a compact voice even when it was the only practical choice.
        let saved = preferences?.string(forKey: "preferredAmericanSpeechVoice")
            ?? legacy.flatMap { $0.quality == .default ? nil : $0.id }
        voiceID = installed.first(where: { $0.id == saved })?.id ?? ""
        let savedRate = preferences?.double(forKey: "americanSpeechRate") ?? 0
        rate = savedRate.isFinite && (0.6...1.2).contains(savedRate) ? savedRate : 1
        driver.onFinished = { [weak self] in self?.playingText = nil }
    }
    func refreshVoices() {
        let installed = driver.voices
        if installed != voices { voices = installed }
    }

    func toggle(_ text: String, ipa: String? = nil, isWord: Bool = false) {
        if playingText == text { stop(); return }
        stop()
        message = nil
        lastSource = nil
        playingText = text
        if useHeart {
            playHeart(text, ipa: ipa, isWord: isWord)
            return
        }
        guard isWord else {
            speakLocally(text, ipa: ipa)
            return
        }
        let recording = preferRecordings && ipa == nil ? AmericanRecording(word: text) : nil
        guard let recording else {
            speakLocally(text, ipa: ipa)
            return
        }
        pending = Task {
            let data = try? await loader.audio(for: recording)
            guard !Task.isCancelled else { return }
            pending = nil
            if let data, driver.playRecording(data, rate: Float(rate), onFailure: { [weak self] in
                self?.speakLocally(text, ipa: ipa)
            }) {
                lastSource = (text, "录音来源与许可 · Wikimedia Commons", recording.filePage)
            } else {
                speakLocally(text, ipa: ipa)
            }
        }
    }

    private func playHeart(_ text: String, ipa: String?, isWord: Bool) {
        guard heartInstalled else {
            playbackFailed("未找到本机 Heart 语音包。请检查发音设置。")
            return
        }
        pending = Task {
            let audio: Data?
            if isWord {
                audio = try? await heart.audio(word: text, selectedIPA: ipa)
            } else {
                audio = try? await heart.audio(passage: text)
            }
            guard !Task.isCancelled else { return }
            pending = nil
            let reportFailure: () -> Void = { [weak self] in
                self?.playbackFailed("Heart 暂时无法朗读，请重试。")
            }
            if let audio, driver.playRecording(audio, rate: Float(rate), onFailure: reportFailure) {
                lastSource = (text, "本机合成 · Kokoro Heart", nil)
            } else {
                reportFailure()
            }
        }
    }

    private func playbackFailed(_ detail: String) {
        lastSource = nil
        playingText = nil
        message = detail
    }

    private func speakLocally(_ text: String, ipa: String?) {
        refreshVoices()
        guard let voice = voiceID.isEmpty ? voices.first : voices.first(where: { $0.id == voiceID }) else {
            playingText = nil
            message = "未找到已安装的美式系统语音。请在 macOS 朗读设置中准备英语（美国）语音。"; return
        }
        lastSource = (text, "本机语音 · " + voice.displayName, nil)
        driver.speak(text: text, ipa: ipa, voiceID: voice.id, rate: Float(min(1.2, max(0.6, rate))))
    }
    func stop() {
        pending?.cancel()
        pending = nil
        driver.stop()
        playingText = nil
    }
    func clearPronunciation(for word: String) {
        if playingText == word { stop() }
        if lastSource?.text == word { lastSource = nil }
    }

    func dismissMessage() { message = nil }
}

struct SpeechButton: View {
    let text: String
    var ipa: String? = nil
    var isWord = false
    var label = "美式发音"
    @ObservedObject private var playback = SpeechPlayback.shared
    var body: some View {
        Button { playback.toggle(text, ipa: ipa, isWord: isWord) } label: {
            Label(playback.playingText == text ? "停止" : label, systemImage: playback.playingText == text ? "stop.fill" : "speaker.wave.2")
        }.font(.system(size: 12)).buttonStyle(.borderless)
            .help(playback.useHeart ? "用 Heart 离线朗读英文" : playback.preferRecordings && isWord && ipa == nil ? "按词形查找美式录音，缺少时使用本机语音" : "播放本机美式语音")
            .accessibilityIdentifier("american-pronunciation-play")
            .popover(isPresented: Binding(get: { playback.message != nil }, set: { if !$0 { playback.dismissMessage() } })) {
                Text(playback.message ?? "").font(.system(size: 13)).padding().frame(width: 280)
            }
            .onDisappear { if playback.playingText == text { playback.stop() } }
    }
}

struct PronunciationView: View {
    let word: String
    private let readings: [String]
    @State private var selectedReading: String?
    @State private var showsReadings = false
    @ObservedObject private var playback = SpeechPlayback.shared

    init(word: String) {
        self.word = AmericanPronunciation.spokenSpelling(word)
        readings = AmericanPronunciation.shared.lookup(word)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 12) {
                if let reading = selectedReading ?? readings.first {
                    Text("/\(reading)/").textSelection(.enabled)
                        .accessibilityLabel("美式音标 /\(reading)/")
                        .help("CMUdict 美式宽式音标参考")
                    if readings.count > 1 {
                        Button(showsReadings ? "收起" : "其他读音") { showsReadings.toggle() }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(showsReadings ? "收起读音选择" : "展开读音选择")
                    }
                } else {
                    Text("暂无音标").foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                SpeechButton(text: word, ipa: selectedReading, isWord: true)
                    .fixedSize()
            }.font(.system(size: 12)).foregroundStyle(DictionaryStyle.secondary)
            if showsReadings {
                VStack(alignment: .leading, spacing: 6) {
                    readingOption(nil, title: "自动")
                    ForEach(readings, id: \.self) { reading in
                        readingOption(reading, title: "/\(reading)/")
                    }
                }
                .font(.system(size: 12)).padding(.vertical, 4)
            }
            if let source = playback.lastSource, source.text == word {
                if let page = source.page {
                    Link(source.label, destination: page).font(.caption)
                } else {
                    Text(source.label).font(.caption).foregroundStyle(DictionaryStyle.secondary)
                }
            }
        }
    }

    private func readingOption(_ reading: String?, title: String) -> some View {
        Button {
            playback.clearPronunciation(for: word)
            selectedReading = reading
            showsReadings = false
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark").opacity(selectedReading == reading ? 1 : 0)
                Text(title)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selectedReading == reading ? .isSelected : [])
    }
}

struct SpeechSettingsView: View {
    @ObservedObject private var playback = SpeechPlayback.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("美式发音").font(.headline)
            Picker("朗读声音", selection: Binding(
                get: { playback.useHeart ? "kokoro-heart" : playback.voiceID },
                set: { value in
                    playback.useHeart = value == "kokoro-heart"
                    if !playback.useHeart { playback.voiceID = value }
                }
            )) {
                if playback.heartInstalled || playback.useHeart {
                    Text("Kokoro Heart（本机）").tag("kokoro-heart")
                }
                Text("自动（系统语音）").tag("")
                ForEach(playback.voices) { Text($0.displayName).tag($0.id) }
            }
            if !playback.useHeart {
                Toggle("优先播放美式真人录音", isOn: $playback.preferRecordings)
                Text("开启后，点击单词发音会向 Wikimedia Commons 查询该词。没有对应录音时使用本机语音。")
                    .font(.caption).foregroundStyle(DictionaryStyle.secondary)
            }
            HStack { Text("语速"); Slider(value: $playback.rate, in: 0.6...1.2); Text(playback.rate, format: .number.precision(.fractionLength(1))) }
            HStack(spacing: 16) {
                if playback.useHeart {
                    SpeechButton(text: "necessitated", isWord: true, label: "试听单词")
                }
                SpeechButton(text: "They walked along the bank of the river.", label: "试听整句")
            }
            if !playback.useHeart && !playback.voices.contains(where: { $0.quality != .default }) {
                Text("在“系统设置 → 无障碍 → 阅读与朗读”中，点“系统声音”旁的 ⓘ，试听并下载英语（美国）的增强或优质声音。")
                    .font(.caption)
                Link("打开“阅读与朗读”设置", destination: URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?TextToSpeech")!)
            }
        }.font(.system(size: 13))
        .onAppear { playback.refreshVoices() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            playback.refreshVoices()
        }
    }
}
