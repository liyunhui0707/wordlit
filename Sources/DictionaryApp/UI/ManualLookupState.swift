import Foundation
import Combine

@MainActor
final class ManualLookupState: ObservableObject {
    @Published var target = ""
    @Published var context = ""
    @Published var mode: LookupMode = .automatic
    var effectiveTask: LookupTask { mode.task ?? LookupTask.inferred(from: target) }
    @Published private(set) var validationMessage: String?
    @Published private(set) var pendingSetup: LookupRequest?
    let coordinator: LookupCoordinator

    init(coordinator: LookupCoordinator) { self.coordinator = coordinator }
    var canSubmit: Bool { !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    @discardableResult
    func submit(service: LookupServiceSettings? = nil) -> LookupOperation? {
        do {
            let base = try LookupRequest.manual(target: target, context: effectiveTask == .translation ? "" : context)
            let request = mode.task.map(base.withTask) ?? base
            validationMessage = nil
            if mode == .dictionary && request.context == nil {
                validationMessage = "请粘贴包含这个词的英文原句，或选择自动查词。"
                return nil
            }
            return submit(request, service: service)
        } catch {
            validationMessage = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    func submit(_ request: LookupRequest, service: LookupServiceSettings?) -> LookupOperation? {
        let needsSetup = request.task == .translation ? !coordinator.supportsAppleSentences : request.context != nil
        if service?.usesOfflineDictionary == true, needsSetup {
            pendingSetup = request
            return nil
        }
        return coordinator.submit(request, to: .manual)
    }

    @discardableResult
    func continueQuery(using service: LookupServiceSettings) -> LookupOperation? {
        guard let request = pendingSetup, !service.usesOfflineDictionary else { return nil }
        pendingSetup = nil
        return coordinator.submit(request, to: .manual)
    }

    @discardableResult
    func continueOffline(using service: LookupServiceSettings) -> LookupOperation? {
        guard service.usesOfflineDictionary, let request = pendingSetup, request.task == .dictionary else { return nil }
        pendingSetup = nil
        return coordinator.submit(request, to: .manual)
    }

    func dismissSetup() { pendingSetup = nil }

    /// Preparing a sample is separate from submitting it, especially for paid providers.
    @discardableResult
    func prepareExample() -> Bool {
        guard target.isEmpty, context.isEmpty, !coordinator.manual.isLoading else {
            validationMessage = coordinator.manual.isLoading ? "正在查询，请完成或取消后再准备样例。" :
                "已保留现有输入。需要填入样例时，请先手动清空单词和语境。"
            return false
        }
        mode = .dictionary
        target = "bank"
        context = "They walked along the bank of the river."
        validationMessage = nil
        return true
    }

    func cancel() { coordinator.cancel(.manual) }
    func close() { dismissSetup(); coordinator.closeManual() }
}
