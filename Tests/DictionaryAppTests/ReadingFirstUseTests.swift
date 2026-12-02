import Foundation
import Testing
@testable import DictionaryApp

@Suite @MainActor
struct ReadingFirstUseTests {
    @Test func sampleDraftWaitsForExplicitContinuation() async throws {
        let provider = ControlledProvider()
        let state = ManualLookupState(coordinator: LookupCoordinator(provider: provider))
        let service = LookupServiceSettings(saved: nil)
        state.mode = .translation
        #expect(state.prepareExample())
        #expect(state.mode == .dictionary)
        #expect(state.submit(service: service) == nil)
        #expect(state.pendingSetup?.containingSentence == state.context)
        #expect(state.continueQuery(using: service) == nil)
        state.dismissSetup()
        #expect(state.target == "bank" && state.context.contains("river"))
        #expect(state.submit(service: service) == nil)
        service.setCloudAvailable(true)
        #expect(!service.choose(.deepSeek))
        #expect(service.choose(.deepSeek, cloudConsent: true))
        #expect(await provider.calls.isEmpty)
        let operation = try #require(state.continueQuery(using: service))
        #expect(state.continueQuery(using: service) == nil)
        await provider.waitForCall("bank")
        await provider.succeed("bank")
        #expect(await operation.value.result?.request.containingSentence == state.context)
    }

    @Test func firstSentenceDoesNotIncludeHiddenContextAndPlainWordWorksOffline() async throws {
        let state = ManualLookupState(coordinator: LookupCoordinator(provider: OfflineChineseDictionary.shared))
        let service = LookupServiceSettings(saved: nil)
        state.context = "A previous context."
        state.target = "The sample is ready."
        state.mode = .translation
        #expect(state.submit(service: service) == nil)
        #expect(state.pendingSetup?.task == .translation && state.pendingSetup?.context == nil)
        #expect(state.continueOffline(using: service) == nil)
        state.dismissSetup()
        state.target = "reader"
        state.context = ""
        state.mode = .dictionary
        #expect(state.submit(service: service) == nil && state.validationMessage != nil)
        state.context = "A reader arrived."
        #expect(state.submit(service: service) == nil)
        let basic = try #require(state.continueOffline(using: service))
        #expect(await basic.value.result?.translation.dictionaryHeadword == "reader")
        #expect(state.pendingSetup == nil)
        state.context = ""
        state.mode = .automatic
        let offline = try #require(state.submit(service: service))
        #expect(await offline.value.result?.translation.dictionaryHeadword == "reader")
        #expect(state.pendingSetup == nil)
    }

    // Run only with explicit permission for the installed model and the two synthetic inputs.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["WORDLIT_VERIFY_RIVER_MODEL"] != nil))
    func liveRiverSample() async throws {
        let model = try #require(ProcessInfo.processInfo.environment["WORDLIT_VERIFY_RIVER_MODEL"])
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 90
        let provider = OllamaProvider(model: model, host: "http://127.0.0.1:11434", session: URLSession(configuration: config))
        let state = ManualLookupState(coordinator: LookupCoordinator(provider: provider))
        let service = LookupServiceSettings(saved: nil)
        #expect(state.prepareExample())
        #expect(state.submit(service: service) == nil)
        #expect(service.choose(.local))
        let lookup = try #require(state.continueQuery(using: service))
        let word = try #require(await lookup.value.result)
        print("Sample gloss:", word.translation.meaningInContext, "Sentence:", word.translation.exampleTranslation ?? "")
        #expect(word.hasReadingAnswer)
        state.target = "The train arrived before sunrise."
        state.mode = .translation
        let operation = try #require(state.submit(service: service))
        let sentence = try #require(await operation.value.result)
        print("Sentence translation:", sentence.translation.textTranslation?.translatedText ?? "")
        #expect(sentence.hasReadingAnswer)
    }
}
