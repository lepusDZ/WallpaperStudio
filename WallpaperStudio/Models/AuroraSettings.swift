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

    var violet: RGB
    var teal: RGB
    var speed: Double
    var intensity: Double

    var isValid: Bool {
        violet.isValid && teal.isValid
            && Self.speedProperty.accepts(speed) && Self.intensityProperty.accepts(intensity)
    }
}
