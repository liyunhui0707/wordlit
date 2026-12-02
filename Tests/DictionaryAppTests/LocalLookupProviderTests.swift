import Foundation
import Testing
@testable import DictionaryApp

struct LocalLookupProviderTests {
    @Test func inventoryChangesTakeEffectWithoutRestarting() async throws {
        let inventory = Inventory()
        let provider = LocalLookupProvider(model: "sample", ollama: SyntheticOllama(), inventory: inventory)
        func lookup() async throws -> Translation {
            try await provider.translate(target: "reader", context: "A reader arrived.", containingSentence: nil, targetLanguage: "中文")
        }
        #expect(try await lookup().dictionaryHeadword == "reader")
        await #expect(throws: OfflineChineseDictionary.DictionaryError.sentenceNeedsModel) {
            try await provider.translateText("A reader arrived.", targetLanguage: "中文")
        }
        await inventory.set(.success(["sample:latest"]))
        #expect(try await lookup().meaningInContext == "测试模型")
        #expect(try await provider.translateText("A reader arrived.", targetLanguage: "中文").translatedText == "读者到了。")
        await inventory.set(.failure(.unreachable))
        #expect(try await lookup().dictionaryHeadword == "reader")
        await inventory.set(.success(["another-model"]))
        await #expect(throws: LocalLookupProvider.LocalLookupError.selectedModelMissing) { try await lookup() }
        await inventory.set(.failure(.timedOut))
        do {
            _ = try await lookup()
            Issue.record("A slow service must not be treated as an empty inventory")
        } catch OllamaLookupError.timedOut {}
    }
}

private actor Inventory: OllamaModelListing {
    var result: Result<[String], OllamaServiceError> = .success([])
    func set(_ next: Result<[String], OllamaServiceError>) { result = next }
    func models() throws -> [String] { try result.get() }
}

private struct SyntheticOllama: TranslationProvider {
    func translateText(_ text: String, targetLanguage: String) async throws -> TextTranslation {
        TextTranslation(translatedText: "读者到了。")
    }
    func translate(target: String, context: String, containingSentence: String?, targetLanguage: String) async throws -> Translation {
        Translation(meaningInContext: "测试模型", literalGloss: nil, partOfSpeech: nil, exampleTranslation: nil, alternatives: nil)
    }
}
