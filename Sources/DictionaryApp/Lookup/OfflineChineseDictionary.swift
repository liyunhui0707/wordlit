import Foundation

/// Word meanings from the bundled bilingual lexicon. Context is used only by AI services.
actor OfflineChineseDictionary: TranslationProvider {
    static let label = "离线英汉词典"
    static let shared = OfflineChineseDictionary(resource: EnglishDictionary.bundledURL(named: "freedict-eng-zho.json.gz"))
    private let resource: URL?
    private var entries: [String: [String]]?

    init(resource: URL?) { self.resource = resource }

    func translate(target: String, context: String, containingSentence: String?, targetLanguage: String) async throws -> Translation {
        if entries == nil {
            guard let resource else { throw DictionaryError.unavailable }
            do {
                let data = try EnglishDictionary.inflate(Data(contentsOf: resource))
                entries = try JSONDecoder().decode([String: [String]].self, from: data)
            } catch { throw DictionaryError.unavailable }
        }
        let word = target.trimmingCharacters(in: .whitespacesAndNewlines)
        var headword = word
        if entries?[headword] == nil { headword = word.lowercased() }
        if entries?[headword] == nil {
            let matches = try await EnglishDictionary.shared.lookupEntries(word)
            let bases = matches.filter { $0.kind != .spelling && entries?[$0.lemma] != nil }
            if Set(bases.map(\.lemma)).count == 1, let base = bases.first { headword = base.lemma }
        }
        guard let values = entries?[headword], !values.isEmpty else { throw DictionaryError.missing }
        var seen = Set<String>()
        let meanings = values.compactMap { value -> String? in
            let simplified = value.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? value
            let words = simplified.split(separator: " ")
            let gloss = words.count > 1 && Set(words).count == 1 ? String(words[0]) : simplified
            return seen.insert(gloss).inserted ? gloss : nil
        }
        var answer = Translation(meaningInContext: meanings.joined(separator: "；"), literalGloss: nil,
            partOfSpeech: nil, exampleTranslation: nil, alternatives: nil)
        answer.dictionaryHeadword = headword
        return answer
    }

    func translateText(_ text: String, targetLanguage: String) async throws -> TextTranslation {
        throw DictionaryError.sentenceNeedsModel
    }

    enum DictionaryError: LocalizedError {
        case missing, unavailable, sentenceNeedsModel
        var errorDescription: String? {
            switch self {
            case .sentenceNeedsModel: "离线英汉词典仅提供基础词义。翻译整句请设置 DeepSeek 密钥或启用有模型的 Ollama。"
            case .missing: "离线英汉词典未收录这个词形。可尝试原形，或在设置中启用 AI 查词。"
            case .unavailable: "无法读取随应用安装的英汉词库，请重新安装 Wordlit。"
            }
        }
    }
}
