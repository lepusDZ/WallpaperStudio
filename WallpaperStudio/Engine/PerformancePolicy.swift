struct SystemState: Equatable, Sendable {
    var systemAsleep = false
    var screensAsleep = false
    var sessionInactive = false
    var onBattery = false
    var lowPowerMode = false
}

enum FrameRateLimit: Int, Codable, CaseIterable, Sendable {
    case source = 0, fps15 = 15, fps20 = 20, fps30 = 30, fps60 = 60

    fileprivate func capped(at maximum: Self) -> Self {
        self == .source || rawValue > maximum.rawValue ? maximum : self
    }
}

struct PerformanceProfile: Codable, Equatable, Sendable {
    var frameRate: FrameRateLimit = .source
    var pauseInLowPowerMode = false
}

struct PerformanceProfiles: Codable, Equatable, Sendable {
    var global = PerformanceProfile()
    var overrides: [String: PerformanceProfile] = [:]

    func profile(for display: DisplayID) -> PerformanceProfile {
        overrides[display.rawValue] ?? global
    }
}

enum PerformancePolicy: Equatable, Sendable {
    case active(FrameRateLimit)
    case reduced(FrameRateLimit)
    case paused

    static func evaluate(system: SystemState, profile: PerformanceProfile,
                         globalPlaybackEnabled: Bool, displayPaused: Bool, fullscreenCovered: Bool = false) -> Self {
        guard globalPlaybackEnabled, !displayPaused, !fullscreenCovered, !system.systemAsleep,
              !system.screensAsleep, !system.sessionInactive, !(system.lowPowerMode && profile.pauseInLowPowerMode)
        else { return .paused }

        if system.lowPowerMode {
            return .reduced(profile.frameRate.capped(at: .fps15))
        }
        if system.onBattery {
            return .reduced(profile.frameRate.capped(at: .fps30))
        }
        return .active(profile.frameRate)
    }
}
