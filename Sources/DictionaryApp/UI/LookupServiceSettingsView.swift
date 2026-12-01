import SwiftUI

struct LookupServiceSettingsView: View {
    @ObservedObject var settings: LookupServiceSettings
    @ObservedObject var cloud: CloudSettings
    @ObservedObject var local: LocalModelSettings
    @Binding var section: DictionarySettingsSection
    @State private var consent = false
    var onContinue: (() -> Void)?

    private var localReady: Bool {
        local.status == .available && !local.isChecking &&
            (!local.canEdit || LocalModelConfiguration.matches(local.configuration.model, local.selectedModel))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("当前：\(settings.label)").font(.headline)
            if settings.isManaged {
                Text("本次启动已指定主服务。")
                DisclosureGroup("DeepSeek 辅助查询配置") { CloudSettingsView(settings: cloud) }
            } else {
                HStack {
                    if onContinue == nil {
                        Button("离线词典") { settings.choose(.offline); section = .service }
                    }
                    Button("Ollama 本地") {
                        section = .local
                        Task { await local.check() }
                    }.accessibilityIdentifier("choose-local-service")
                    Button("DeepSeek 云端") {
                        section = .cloud
                        consent = false
                    }.accessibilityIdentifier("choose-deepseek-service")
                }
                if section == .local {
                    Text("文字留在这台 Mac。请先运行 Ollama 并安装一个模型。")
                    LocalModelSettingsView(settings: local)
                    Button(onContinue == nil ? "使用 Ollama 本地" : "使用 Ollama 并继续查询") {
                        if settings.choose(.local) { onContinue?() }
                    }.disabled(!localReady)
                } else if section == .cloud {
                    CloudSettingsView(settings: cloud)
                    if settings.selected != .deepSeek {
                        Toggle("同意查询时将英文和语境发送至 api.deepseek.com，并承担 API 用量费用。", isOn: $consent)
                    }
                    Button(onContinue == nil ? "使用 DeepSeek 云端" : "使用 DeepSeek 并继续查询") {
                        if settings.choose(.deepSeek, cloudConsent: consent || settings.selected == .deepSeek) {
                            onContinue?()
                        }
                    }.disabled(cloud.isBusy || !settings.cloudAvailable || (!consent && settings.selected != .deepSeek))
                } else {
                    Text("Ollama 使用本机已安装的模型。DeepSeek 需要 API 密钥和可用额度。")
                }
            }
        }
        .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
    }
}
