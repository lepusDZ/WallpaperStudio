import Combine
import Foundation
import ServiceManagement

@MainActor
final class LoginItemPreference: ObservableObject {
    typealias Status = SMAppService.Status

    @Published private(set) var status: Status
    @Published private(set) var failure: String?

    private let readStatus: () -> Status
    private let changeRegistration: (Bool) throws -> Void

    convenience init() {
        let service = SMAppService.mainApp
        self.init(readStatus: { service.status }, changeRegistration: { enabled in
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        })
    }

    init(readStatus: @escaping () -> Status, changeRegistration: @escaping (Bool) throws -> Void) {
        self.readStatus = readStatus
        self.changeRegistration = changeRegistration
        status = readStatus()
    }

    var isEnabled: Bool { status == .enabled }
    var canToggle: Bool { status == .enabled || status == .notRegistered }

    var statusMessage: String? {
        switch status {
        case .enabled, .notRegistered: nil
        case .requiresApproval: "Allow Wallpaper Studio in System Settings to open it at login."
        case .notFound: "macOS couldn’t find this app’s login item."
        @unknown default: "macOS couldn’t determine the login item’s status."
        }
    }

    func refresh() {
        let latest = readStatus()
        if latest != status {
            status = latest
            failure = nil
        }
    }

    func setEnabled(_ enabled: Bool) {
        refresh()
        failure = nil
        // Approval-pending is already registered. It can be withdrawn without
        // first asking the user to approve it.
        switch (enabled, status) {
        case (true, .notRegistered), (false, .enabled), (false, .requiresApproval): break
        default: return
        }

        var operationError: Error?
        do {
            try changeRegistration(enabled)
        } catch {
            operationError = error
        }

        refresh()
        let confirmed = enabled ? (isEnabled || status == .requiresApproval) : status == .notRegistered
        if !confirmed {
            failure = operationError?.localizedDescription
                ?? "macOS hasn’t confirmed the change. Check Login Items in System Settings."
        }
    }
}
