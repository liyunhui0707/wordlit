import SwiftUI
import Translation

/// Keep the system session attached to the window where the reader submitted the sentence.
@available(macOS 15, *)
struct AppleSentenceView: View {
    let request: LookupRequest
    let complete: @MainActor (Result<String, Error>) -> Void
    private let english = Locale.Language(identifier: "en")
    private let chinese = Locale.Language(identifier: "zh-Hans")
    @State private var needsDownload = false
    @State private var preparing = false
    @State private var configuration: TranslationSession.Configuration?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Apple 离线翻译").font(.headline)
            Text(request.target).lineLimit(3)
            if needsDownload && configuration == nil {
                Text("首次离线翻译需要系统的英语和简体中文语言包。下载后会继续翻译这段原文。")
                HStack {
                    Button("下载语言包并翻译") {
                        preparing = true
                        start()
                    }.buttonStyle(.borderedProminent)
                    Button("稍后") { complete(.failure(CancellationError())) }
                }
            } else {
                ProgressView(configuration == nil ? "正在检查语言包…" : preparing ? "正在准备语言包…" : "正在翻译…")
                    .controlSize(.small)
            }
        }
        .task {
            let status = await LanguageAvailability().status(from: english, to: chinese)
            guard !Task.isCancelled else { return }
            switch status {
            case .installed: start()
            case .supported: needsDownload = true
            default: complete(.failure(AppleSentenceError.unavailable))
            }
        }
        .translationTask(configuration) { session in
            do {
                if preparing {
                    try await session.prepareTranslation()
                    preparing = false
                }
                try Task.checkCancellation()
                let answer = try await session.translate(request.target).targetText
                try Task.checkCancellation()
                guard Translation.displayText(answer) != nil else { throw TranslationError.emptyResponse }
                complete(.success(answer))
            } catch { complete(.failure(error)) }
        }
    }

    private func start() {
        configuration = .init(source: english, target: chinese)
    }
}

private enum AppleSentenceError: LocalizedError {
    case unavailable
    var errorDescription: String? { "系统当前不支持英语到简体中文的离线翻译。可在查词服务设置中启用 DeepSeek 或 Ollama。" }
}
