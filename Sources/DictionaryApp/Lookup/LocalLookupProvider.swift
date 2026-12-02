import Foundation

/// Resolve the opted-in local route for this query. Installed models may change
/// while Wordlit is running. The inventory request contains no reading text.
struct LocalLookupProvider: TranslationProvider {
    let model: String
    let ollama: any TranslationProvider
    var inventory: any OllamaModelListing = OllamaModelListClient()

    private func provider() async throws -> any TranslationProvider {
        let names: [String]
        do {
            names = try await inventory.models()
        } catch OllamaServiceError.unreachable {
            try Task.checkCancellation()
            return OfflineChineseDictionary.shared
        } catch OllamaServiceError.timedOut {
            throw OllamaLookupError.timedOut
        } catch OllamaServiceError.invalidResponse {
            throw OllamaLookupError.invalidResponse
        }
        try Task.checkCancellation()
        if names.isEmpty { return OfflineChineseDictionary.shared }
        guard names.contains(where: { LocalModelConfiguration.matches(model, $0) }) else {
            throw LocalLookupError.selectedModelMissing
        }
        return ollama
    }

    func translateText(_ text: String, targetLanguage: String) async throws -> TextTranslation {
        try await provider().translateText(text, targetLanguage: targetLanguage)
    }

    func translate(target: String, context: String, containingSentence: String?, targetLanguage: String) async throws -> Translation {
        try await provider().translate(target: target, context: context, containingSentence: containingSentence,
                                       targetLanguage: targetLanguage)
    }

    enum LocalLookupError: LocalizedError {
        case selectedModelMissing
        var errorDescription: String? { "Ollama 中已找不到所选模型。请在查词服务设置中选择其他已安装模型。" }
    }
}
