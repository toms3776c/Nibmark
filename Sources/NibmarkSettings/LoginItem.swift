import ServiceManagement

/// Whether the app starts when the user logs in.
public enum LoginItemState: Equatable {
    case off
    case on
    /// Registered, but switched off in System Settings.
    case needsApproval
}

/// The system keeps this setting, so it is not in user defaults.
@MainActor
public protocol LoginItem {
    var state: LoginItemState { get }
    func setEnabled(_ enabled: Bool) throws
    func openSystemSettings()
}

struct SystemLoginItem: LoginItem {
    var state: LoginItemState {
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        default: return .off
        }
    }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
