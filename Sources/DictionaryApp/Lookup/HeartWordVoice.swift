import Foundation

protocol HeartVoiceRendering {
    var isInstalled: Bool { get }
    func audio(word: String, selectedIPA: String?) async throws -> Data
    func audio(passage: String) async throws -> Data
}

/// Optional on-device pack. Automatic readings use the exact word form; a manual choice overrides them.
final class HeartWordVoice: HeartVoiceRendering {
    private let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Wordlit/Voices/Kokoro-Heart-v1")
    private var interpreter: URL { root.appendingPathComponent("venv/bin/python") }
    private var renderer: URL? {
        AmericanPronunciation.resourceURL?.deletingLastPathComponent().appendingPathComponent("heart.py")
    }
    private let cache = NSCache<NSString, NSData>()
    init() { cache.totalCostLimit = 4 * 1024 * 1024 }

    var isInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: interpreter.path) &&
        ["af_heart.bin", "tokenizer.json", "model_quantized.onnx"].allSatisfy {
            FileManager.default.isReadableFile(atPath: root.appendingPathComponent($0).path)
        }
    }

    func audio(word: String, selectedIPA: String?) async throws -> Data {
        try Task.checkCancellation()
        let spelling = AmericanPronunciation.spokenSpelling(word)
        guard spelling.utf8.count <= 128,
              spelling.range(of: #"\A[A-Za-z]+(?:['-][A-Za-z]+)*\z"#, options: .regularExpression) != nil
        else { throw CocoaError(.fileReadUnknown) }
        let key = (selectedIPA.map { "ipa:" + $0 } ?? "word:" + spelling) as NSString
        if let saved = cache.object(forKey: key) { return saved as Data }
        let data = try await render(arguments: [spelling, selectedIPA ?? "",
                                                AmericanPronunciation.shared.lookup(spelling).first ?? ""])
        cache.setObject(data as NSData, forKey: key, cost: data.count)
        return data
    }

    func audio(passage: String) async throws -> Data {
        guard !passage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CocoaError(.fileReadUnknown)
        }
        return try await render(arguments: ["--passage"], passage: passage)
    }

    private func render(arguments: [String], passage: String? = nil) async throws -> Data {
        try Task.checkCancellation()
        guard let renderer else { throw CocoaError(.fileReadUnknown) }
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: directory) }
        let output = directory.appendingPathComponent("voice.wav")
        let process = Process()
        process.executableURL = interpreter
        process.arguments = ["-I", "-B", renderer.path, root.path] + arguments + [output.path]
        // Pass reading text through a private file descriptor, outside process arguments.
        var input: FileHandle?
        if let passage {
            let url = directory.appendingPathComponent("input")
            try Data(passage.utf8).write(to: url)
            input = try FileHandle(forReadingFrom: url)
            try fm.removeItem(at: url)
        }
        defer { try? input?.close() }
        process.standardInput = input ?? FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        let deadline = ContinuousClock.now + .seconds(passage.map { 20 + $0.utf16.count / 10 } ?? 12)
        while process.isRunning {
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(30))
        }
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
        return try Data(contentsOf: output, options: .mappedIfSafe)
    }
}
