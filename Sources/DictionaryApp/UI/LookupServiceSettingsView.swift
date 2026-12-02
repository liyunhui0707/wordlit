import SwiftUI

struct LookupServiceSettingsView: View {
    @ObservedObject var settings: LookupServiceSettings
    @ObservedObject var cloud: CloudSettings
    @ObservedObject var local: LocalModelSettings
    @Binding var section: DictionarySettingsSection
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
                    Button("DeepSeek 云端（优先）") { section = .cloud }
                        .accessibilityIdentifier("choose-deepseek-service")
                    Button("Ollama 本地") {
                        section = .local
                        Task { await local.check() }
                    }.accessibilityIdentifier("choose-local-service")
                }
                if section == .local {
                    Text("可在未启用 DeepSeek 时使用本机 Ollama。没有可用的本地服务或模型时，可使用离线词典查词，macOS 15 及以上还可使用 Apple 离线翻译整句。")
                    LocalModelSettingsView(settings: local)
                    if settings.localFallbackEnabled && onContinue == nil {
                        Button("停用 Ollama 备选") { settings.choose(.offline) }
                    } else {
                        Button(onContinue == nil ? "启用 Ollama 备选" : "使用 Ollama 并继续查询") {
                            if settings.choose(.local) { onContinue?() }
                        }.disabled(!localReady || (onContinue != nil && settings.selected == .deepSeek))
                    }
                } else {
                    CloudSettingsView(settings: cloud, primary: true)
                    if settings.cloudAvailable && settings.selected != .deepSeek {
                        Button("同意将查询发送至 DeepSeek 并设为默认") {
                            settings.choose(.deepSeek, cloudConsent: true)
                        }.disabled(cloud.isBusy)
                    }
                    if let onContinue {
                        Button("使用 DeepSeek 并继续查询", action: onContinue)
                            .disabled(cloud.isBusy || settings.selected != .deepSeek)
                    }
                }
            }
        }
        .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
    }
}
