import CoreGraphics
import SwiftUI

enum WallpaperStudioTheme {
    static let contentPadding: CGFloat = 24
    static let gridSpacing: CGFloat = 18
    static let cardCornerRadius: CGFloat = 16
    static let thumbnailCornerRadius: CGFloat = 12

    static let brandPrimary = Color(
        red: 0.37,
        green: 0.28,
        blue: 0.96
    )

    static let brandSecondary = Color(
        red: 0.76,
        green: 0.30,
        blue: 0.91
    )

    static let brandAccent = Color(
        red: 0.20,
        green: 0.67,
        blue: 0.96
    )

    static let brandGradient = LinearGradient(
        colors: [
            brandPrimary,
            brandSecondary,
            brandAccent
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}
