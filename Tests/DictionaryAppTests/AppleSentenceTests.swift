import AppKit
import SwiftUI
import Testing
@testable import DictionaryApp

@Suite @MainActor
struct AppleSentenceTests {
    private func handoff(_ phase: @autoclosure () -> LookupPhase) async throws -> (LookupRequest, @MainActor (Result<String, Error>) -> Void) {
        for _ in 0..<200 {
            if case .appleSentence(let request, _, let complete) = phase() { return (request, complete) }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CocoaError(.coderValueNotFound)
    }

    @Test func manualAndSelectionKeepTheirOwnSentenceAndDiscardLateCallbacks() async throws {
        let coordinator = LookupCoordinator(provider: OfflineChineseDictionary.shared, supportsAppleSentences: true)
        let form = ManualLookupState(coordinator: coordinator)
        form.mode = .translation
        form.target = "The gate closed at noon."
        form.context = "Old context."
        let manual = try #require(form.submit(service: LookupServiceSettings(saved: nil)))
        let (request, finishManual) = try await handoff(coordinator.manual)
        #expect(request.target == form.target && request.context == nil && form.pendingSetup == nil)
        let first = coordinator.submit(request, to: .selection)
        let (_, firstAnswer) = try await handoff(coordinator.selection)
        let second = coordinator.submit(request, to: .selection)
        let (_, secondAnswer) = try await handoff(coordinator.selection)
        firstAnswer(.success("过期结果"))
        secondAnswer(.failure(CancellationError()))
        finishManual(.success("大门在中午关上了。"))
        let result = try #require(await manual.value.result?.translation.textTranslation)
        #expect(result.translatedText == "大门在中午关上了。" && result.appleOffline)
        #expect(await first.value.isCancelled && coordinator.selection.isCancelled)
        #expect(await second.value.isCancelled)
        #expect(form.target == request.target)
        #expect(try !TextTranslation.decode(#"{"translated_text":"文本","apple_offline":true}"#).appleOffline)
    }

    /// Optional local-only acceptance. Never clicks the system download control.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["WORDLIT_APPLE_SENTENCE_PREVIEW"] != nil))
    func hostedSentence() async throws {
        guard #available(macOS 15, *) else { return }
        let path = try #require(ProcessInfo.processInfo.environment["WORDLIT_APPLE_SENTENCE_PREVIEW"])
        let coordinator = LookupCoordinator(provider: OfflineChineseDictionary.shared, supportsAppleSentences: true)
        let request = try LookupRequest.manual(target: "The gate closed at noon.", context: "").withTask(.translation)
        let operation = coordinator.submit(request, to: .manual)
        let (_, complete) = try await handoff(coordinator.manual)
        let host = NSHostingController(rootView: AppleSentenceView(request: request, complete: complete).padding().frame(width: 460, height: 200))
        let window = NSWindow(contentViewController: host)
        window.isReleasedWhenClosed = false
        window.orderFront(nil)
        defer { window.close(); coordinator.cancel(.manual) }
        for _ in 0..<80 {
            if coordinator.manual.result != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        if case .finished = coordinator.manual {
            let text = try #require(await operation.value.result?.translation.textTranslation)
            print("Apple on-device translation:", text.translatedText)
            #expect(text.appleOffline)
        } else {
            let view = host.view
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}
