import CryptoKit
import Foundation

/// Wikimedia's US pronunciation collection uses the exact spoken spelling in the filename.
struct AmericanRecording: Equatable {
    let filePage: URL
    let audioURL: URL

    init?(word: String) {
        let spelling = word.lowercased()
        guard spelling.utf8.count <= 64,
              spelling.range(of: #"\A[a-z]+(?:['-][a-z]+)*\z"#, options: .regularExpression) != nil else { return nil }
        let filename = "En-us-\(spelling).ogg"
        // MediaWiki uses the first two MD5 hex digits to shard its public file paths.
        let digest = Insecure.MD5.hash(data: Data(filename.utf8))
        let prefix = String(format: "%02x", digest.withUnsafeBytes { $0[0] } as UInt8)
        filePage = URL(string: "https://commons.wikimedia.org/wiki/")!.appendingPathComponent("File:" + filename)
        audioURL = URL(string: "https://upload.wikimedia.org/wikipedia/commons/transcoded/")!
            .appendingPathComponent("\(prefix.prefix(1))/\(prefix)/\(filename)/\(filename).mp3")
    }
}

protocol RecordingLoader {
    func audio(for recording: AmericanRecording) async throws -> Data
}

final class CommonsRecordingLoader: NSObject, RecordingLoader, URLSessionTaskDelegate, @unchecked Sendable {
    // URLSession and NSCache support concurrent access; both references are immutable.
    private let cache = NSCache<NSURL, NSData>()
    private let session: URLSession

    override init() {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 4
        config.httpAdditionalHeaders = ["User-Agent": "Wordlit (https://github.com/liyunhui0707/wordlit)"]
        session = URLSession(configuration: config)
        super.init()
        cache.totalCostLimit = 4 * 1024 * 1024
    }

    func audio(for recording: AmericanRecording) async throws -> Data {
        let key = recording.audioURL as NSURL
        if let cached = cache.object(forKey: key) { return cached as Data }
        let (bytes, response) = try await session.bytes(for: URLRequest(url: recording.audioURL), delegate: self)
        let limit = 512 * 1024
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.mimeType == "audio/mpeg", http.expectedContentLength <= limit else {
            bytes.task.cancel()
            throw URLError(.badServerResponse)
        }
        var data = Data()
        defer { bytes.task.cancel() }
        for try await byte in bytes {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        guard !data.isEmpty else { throw URLError(.zeroByteResource) }
        cache.setObject(data as NSData, forKey: key, cost: data.count)
        return data
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
