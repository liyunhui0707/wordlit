import Foundation
import Testing
@testable import DictionaryApp

@MainActor
struct OfflineChineseDictionaryTests {
    @Test func cleanPreferencesAndManualEntry() async throws {
        let settings = LookupServiceSettings(saved: nil, persist: { _ in Issue.record("Unexpected preference write") })
        #expect(settings.usesOfflineDictionary)
        let coordinator = LookupCoordinator(provider: OfflineChineseDictionary.shared)
        let manual = ManualLookupState(coordinator: coordinator)
        for (target, lemma, gloss) in [("Apple", "apple", "苹果"), ("readers", "reader", "读者"),
                                      ("collaborators", "collaborator", "合作者")] {
            manual.target = target
            let operation = try #require(manual.submit())
            let result = try #require(await operation.value.result)
            #expect(result.translation.dictionaryHeadword == lemma)
            #expect(result.translation.meaningInContext.contains(gloss))
            #expect(result.translation.exampleTranslation == nil)
        }
        manual.target = "wordlitxyz"
        let missing = try #require(manual.submit())
        guard case .failure(let message, _) = await missing.value else { Issue.record("Expected miss"); return }
        #expect(message.contains("未收录"))
        manual.target = "The reader opened the book."
        let sentence = try #require(manual.submit())
        guard case .failure(let setup, _) = await sentence.value else { Issue.record("Expected service setup"); return }
        #expect(setup.contains("Ollama") && manual.target.contains("book"))
    }

    @Test func serviceSelectionAndDictionaryProvenance() throws {
        let local = LookupServiceSettings(saved: "local")
        #expect(!local.usesOfflineDictionary && local.choose(.offline))
        #expect(local.usesOfflineDictionary)
        let cloud = LookupServiceSettings(saved: "deepSeek")
        #expect(cloud.usesOfflineDictionary)
        cloud.setCloudAvailable(true)
        #expect(!cloud.usesOfflineDictionary && cloud.selected == .deepSeek)
        #expect(!LookupServiceSettings(saved: nil, isManaged: true).usesOfflineDictionary)
        let untrusted = Data(#"{"meaningInContext":"释义","dictionaryHeadword":"apple"}"#.utf8)
        #expect(try JSONDecoder().decode(Translation.self, from: untrusted).dictionaryHeadword == nil)
    }

    @Test func missingResourceIsDistinguishedFromMissingEntry() async {
        let provider = OfflineChineseDictionary(resource: nil)
        await #expect(throws: OfflineChineseDictionary.DictionaryError.unavailable) {
            try await provider.translate(target: "apple", context: "", containingSentence: nil, targetLanguage: "简体中文")
        }
    }
}
