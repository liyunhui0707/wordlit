import Foundation
import Testing
@testable import DictionaryApp

@Suite(.serialized, .timeLimit(.minutes(1)))
struct OllamaRecoveryTests {
    private func translate(sentence: String? = nil) async throws -> Translation {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RecoveryTransport.self]
        return try await OllamaProvider(dictionary: EnglishDictionary(resourceURL: nil), session: URLSession(configuration: config))
            .translate(target: "bank", context: sentence ?? "bank", containingSentence: sentence, targetLanguage: "简体中文")
    }

    @Test func fillsOnlyAnOmittedSentenceWithoutReplacingTheGloss() async throws {
        let incomplete = #"{"message":{"role":"assistant","content":"{\"meaning_in_context\":\"河岸\",\"part_of_speech\":\"noun\",\"example_translation\":\"null\"}"}}"#
        let supplementary = #"{"message":{"role":"assistant","content":"{\"translated_text\":\"河岸很陡。\"}"}}"#
        RecoveryTransport.reset(body: incomplete, secondBody: supplementary)
        let result = try await translate(sentence: "The bank was steep.")
        #expect(result.meaningInContext == "河岸" && result.partOfSpeech == "noun")
        #expect(result.exampleTranslation == "河岸很陡。" && RecoveryTransport.count == 2)

        RecoveryTransport.reset(body: incomplete, secondBody: "invalid response")
        let partial = try await translate(sentence: "The bank was steep.")
        #expect(partial.meaningInContext == "河岸" && Translation.displayText(partial.exampleTranslation) == nil)
        #expect(RecoveryTransport.count == 2)

        for sentence: String? in [nil, "", "bank"] {
            RecoveryTransport.reset(body: incomplete)
            _ = try await translate(sentence: sentence)
            #expect(RecoveryTransport.count == 1)
        }
    }

    @Test func unavailableAndTimeoutGiveDifferentRecoveryWithoutRetries() async {
        for code in [URLError.Code.cannotConnectToHost, .timedOut] {
            RecoveryTransport.reset(error: code)
            do { _ = try await translate(); Issue.record("Expected transport failure") }
            catch {
                #expect(error.localizedDescription.contains(code == .timedOut ? "超时" : "打开 Ollama"))
                #expect(!error.localizedDescription.contains("API error -1"))
            }
            #expect(RecoveryTransport.count == 1)
        }
    }

    @Test func cancellationStaysCancellation() async {
        RecoveryTransport.reset(error: .cancelled)
        do { _ = try await translate(); Issue.record("Expected cancellation") }
        catch { #expect(error is CancellationError) }
        #expect(RecoveryTransport.count == 1)
    }

    @Test func rejectedOrMalformedReplyIsNotAConnectionFailure() async {
        for status in [404, 500, 200] {
            RecoveryTransport.reset(status: status, body: "unreviewed service diagnostic")
            do { _ = try await translate(); Issue.record("Expected failure") }
            catch {
                #expect(error.localizedDescription.contains(status == 200 ? "响应格式" : status == 404 ? "模型" : "500"))
                #expect(!error.localizedDescription.contains("unreviewed service diagnostic"))
            }
            #expect(RecoveryTransport.count == 1)
        }
    }

    @Test func laterSuccessfulRequestRecoversWithoutRestartOrModelChange() async throws {
        RecoveryTransport.reset(error: .cannotConnectToHost)
        do { _ = try await translate(); Issue.record("Expected failure") } catch {}
        RecoveryTransport.reset(body: #"{"message":{"role":"assistant","content":"{\"meaning_in_context\":\"河岸\"}"}}"#)
        let response = try await translate()
        #expect(response.meaningInContext == "河岸" && RecoveryTransport.count == 1)
    }
}

private final class RecoveryTransport: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var failure: URLError.Code?
    private static var status = 200
    private static var payload = Data()
    private static var secondPayload: Data?
    private static var requests = 0
    static var count: Int { lock.withLock { requests } }
    static func reset(status: Int = 200, body: String = "", secondBody: String? = nil, error: URLError.Code? = nil) {
        lock.withLock { self.status = status; payload = Data(body.utf8); secondPayload = secondBody.map { Data($0.utf8) }; failure = error; requests = 0 }
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (data, status, error) = Self.lock.withLock {
            Self.requests += 1
            let data = Self.requests == 2 ? Self.secondPayload ?? Self.payload : Self.payload
            return (data, Self.status, Self.failure)
        }
        if let error { client?.urlProtocol(self, didFailWithError: URLError(error)); return }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
