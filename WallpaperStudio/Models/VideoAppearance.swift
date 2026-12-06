import Foundation

struct VideoAppearance: Codable, Hashable, Sendable {
    struct Loop: Codable, Hashable, Sendable {
        let start: Double
        let end: Double
        var isValid: Bool { start.isFinite && end.isFinite && start >= 0 && end - start >= 0.1 }
    }

    enum Speed: Double, Codable, CaseIterable, Sendable {
        case half = 0.5, normal = 1, double = 2
    }

    var loop: Loop?
    var speed: Speed = .normal
    var mirrored = false
    var flipped = false
    var zoom: Double = 1
    // -1 and 1 align the enlarged viewport's opposite edges.
    var horizontal: Double = 0
    var vertical: Double = 0

    var isValid: Bool {
        loop?.isValid != false && (1...3).contains(zoom) &&
            (-1...1).contains(horizontal) && (-1...1).contains(vertical)
    }
}
