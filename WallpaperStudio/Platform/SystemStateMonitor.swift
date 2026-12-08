import AppKit
import IOKit.ps

@MainActor
final class SystemStateMonitor {
    private(set) var state = SystemState()
    var onChange: (() -> Void)?

    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var powerSource: CFRunLoopSource?

    private let workspace: NotificationCenter

    init(workspace: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        self.workspace = workspace
    }

    func start() {
        guard observers.isEmpty else { return }

        observe(NSWorkspace.willSleepNotification, in: workspace) { $0.state.systemAsleep = true }
        observe(NSWorkspace.didWakeNotification, in: workspace) {
            $0.state.systemAsleep = false
            $0.refreshPower()
        }
        observe(NSWorkspace.screensDidSleepNotification, in: workspace) { $0.state.screensAsleep = true }
        observe(NSWorkspace.screensDidWakeNotification, in: workspace) { $0.state.screensAsleep = false }
        observe(NSWorkspace.sessionDidResignActiveNotification, in: workspace) { $0.state.sessionInactive = true }
        observe(NSWorkspace.sessionDidBecomeActiveNotification, in: workspace) { $0.state.sessionInactive = false }
        observe(.NSProcessInfoPowerStateDidChange, in: .default) { $0.refreshPower() }

        observe(NSWorkspace.didActivateApplicationNotification, in: workspace) { $0.refreshFrontmostApp() }
        observe(NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, in: workspace) { $0.refreshMotion() }
        observe(ProcessInfo.thermalStateDidChangeNotification, in: .default) { $0.refreshThermal() }
        refreshFrontmostApp()
        refreshMotion()
        refreshThermal()

        // The callback is scheduled exclusively on the main run loop.
        powerSource = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<SystemStateMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                let previous = monitor.state
                monitor.refreshPower()
                if monitor.state != previous { monitor.onChange?() }
            }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let powerSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes)
        }

        state.screensAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        refreshPower()
        onChange?()
    }

    func stop() {
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        if let powerSource { CFRunLoopSourceInvalidate(powerSource) }
        powerSource = nil
        state = SystemState()
    }

    isolated deinit { stop() }

    private func observe(_ name: Notification.Name, in center: NotificationCenter,
                         update: @escaping @MainActor @Sendable (SystemStateMonitor) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let previous = self.state
                update(self)
                if self.state != previous { self.onChange?() }
            }
        }
        observers.append((center, token))
    }

    private func refreshFrontmostApp() {
        state.frontmostApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    private func refreshMotion() {
        state.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func refreshThermal() {
        switch ProcessInfo.processInfo.thermalState {
        case .serious: state.thermal = .serious
        case .critical: state.thermal = .critical
        default: state.thermal = .normal
        }
    }

    private func refreshPower() {
        state.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue()
        else { return }
        state.onBattery = (source as String) == kIOPSBatteryPowerValue
    }
}
