#if os(macOS)
import Combine
import Foundation

/// Periodically saves every modified HomeStore that already has a file URL.
@MainActor
final class AutosaveController {
    static let shared = AutosaveController()

    private var minutesCancellable: AnyCancellable?
    private var timerTask: Task<Void, Never>?
    private var isStarted = false
    private var isSaving = false

    private init() {}

    func start() {
        guard !isStarted else { return }
        isStarted = true
        minutesCancellable = AppPreferences.shared.$autosaveMinutes
            .removeDuplicates()
            .sink { [weak self] minutes in
                self?.reschedule(minutes: minutes)
            }
    }

    private func reschedule(minutes: Int) {
        timerTask?.cancel()
        timerTask = nil
        guard minutes > 0 else { return }

        let intervalSeconds = Double(minutes) * 60.0
        timerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(intervalSeconds))
                guard !Task.isCancelled, let self else { return }
                await self.saveModifiedDocuments()
            }
        }
    }

    private func saveModifiedDocuments() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        let targets = StoreRegistry.shared.stores.values.filter {
            $0.isModified && $0.url != nil && !AppCoordinator.shared.isUntitled($0.id)
        }
        for store in targets {
            await store.save()
        }
    }
}
#endif
