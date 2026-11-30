import Foundation

protocol WordVoice {
    var isInstalled: Bool { get }
    func audio(ipa: String) async throws -> Data
}

/// Optional on-device pack. Only the phonetic reading goes to the local renderer.
final class HeartWordVoice: WordVoice {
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

    func audio(ipa: String) async throws -> Data {
        try Task.checkCancellation()
        if let saved = cache.object(forKey: ipa as NSString) { return saved as Data }
        guard let renderer, !ipa.isEmpty, ipa.count <= 128 else { throw CocoaError(.fileReadUnknown) }
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: directory) }
        let output = directory.appendingPathComponent("voice.wav")
        let process = Process()
        process.executableURL = interpreter
        process.arguments = ["-I", "-B", renderer.path, root.path, ipa, output.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        let deadline = ContinuousClock.now + .seconds(12)
        while process.isRunning {
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(30))
        }
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
        let data = try Data(contentsOf: output)
        cache.setObject(data as NSData, forKey: ipa as NSString, cost: data.count)
        return data
    }
}
