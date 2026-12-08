import Foundation

struct AuroraSettings: Codable, Hashable, Sendable {
    struct RGB: Codable, Hashable, Sendable {
        let red: Double
        let green: Double
        let blue: Double

        var isValid: Bool {
            (0...1).contains(red) && (0...1).contains(green) && (0...1).contains(blue)
        }
    }

    struct ScalarDescriptor: Sendable {
        let range: ClosedRange<Double>
        let step: Double
        let defaultValue: Double

        func accepts(_ value: Double) -> Bool {
            guard value.isFinite, range.contains(value) else { return false }
            let steps = (value - range.lowerBound) / step
            return abs(steps - steps.rounded()) < 1e-8
        }
    }

    static let speedProperty = ScalarDescriptor(range: 0.25...3, step: 0.25, defaultValue: 1)
    static let intensityProperty = ScalarDescriptor(range: 0...1.5, step: 0.05, defaultValue: 1)
    static let defaults = Self(
        violet: RGB(red: 0.38, green: 0.19, blue: 0.71),
        teal: RGB(red: 0.02, green: 0.64, blue: 0.58),
        speed: speedProperty.defaultValue,
        intensity: intensityProperty.defaultValue
    )

    var style: SceneStyle = .aurora
    var followsPointer = false
    var packageSchema: Int { style == .aurora && !followsPointer ? 2 : 4 }

    var violet: RGB
    var teal: RGB
    var speed: Double
    var intensity: Double

    var isValid: Bool {
        violet.isValid && teal.isValid
            && Self.speedProperty.accepts(speed) && Self.intensityProperty.accepts(intensity)
    }
}

extension AuroraSettings {
    private enum CodingKeys: String, CodingKey { case violet, teal, speed, intensity, style, followsPointer }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        violet = try fields.decode(RGB.self, forKey: .violet)
        teal = try fields.decode(RGB.self, forKey: .teal)
        speed = try fields.decode(Double.self, forKey: .speed)
        intensity = try fields.decode(Double.self, forKey: .intensity)
        style = try fields.decodeIfPresent(SceneStyle.self, forKey: .style) ?? .aurora
        followsPointer = try fields.decodeIfPresent(Bool.self, forKey: .followsPointer) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(violet, forKey: .violet)
        try fields.encode(teal, forKey: .teal)
        try fields.encode(speed, forKey: .speed)
        try fields.encode(intensity, forKey: .intensity)
        // Preserve the original representation and content-derived IDs for classic scenes.
        if style != .aurora { try fields.encode(style, forKey: .style) }
        if followsPointer { try fields.encode(true, forKey: .followsPointer) }
    }
}

enum SceneStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case aurora, dunes, ripples
    var id: Self { self }
    var title: String {
        switch self {
        case .aurora: "Aurora"
        case .dunes: "Dunes"
        case .ripples: "Ripples"
        }
    }

    var shaderIndex: Float {
        switch self {
        case .aurora: 0
        case .dunes: 1
        case .ripples: 2
        }
    }

    var preset: AuroraSettings {
        switch self {
        case .aurora: .defaults
        case .dunes:
            AuroraSettings(style: self, violet: .init(red: 0.90, green: 0.54, blue: 0.29),
                           teal: .init(red: 0.46, green: 0.21, blue: 0.38), speed: 0.75, intensity: 1)
        case .ripples:
            AuroraSettings(style: self, violet: .init(red: 0.06, green: 0.36, blue: 0.51),
                           teal: .init(red: 0.35, green: 0.85, blue: 0.72), speed: 1, intensity: 1)
        }
    }
}
