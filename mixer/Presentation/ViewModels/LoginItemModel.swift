import Combine
import ServiceManagement

/// macOS owns the "open at login" state, and the user can change it in System Settings,
/// so it is always read from the system instead of being stored by the app.
@MainActor
final class LoginItemModel: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var needsApproval = false
    @Published private(set) var errorMessage: String?

    private let service = SMAppService.mainApp

    init() {
        refresh()
    }

    func refresh() {
        needsApproval = service.status == .requiresApproval
        // Waiting for approval still counts as on, so the user can turn it back off.
        isEnabled = service.status == .enabled || needsApproval
    }

    func setEnabled(_ enabled: Bool) {
        errorMessage = nil
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        refresh()

        // register() also throws when the user has blocked the item, which has its own message.
        if needsApproval { errorMessage = nil }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
