import SwiftUI

/// SwiftUI schedules updates at minute boundaries and localizes both lines.
struct DesktopClock: View {
    var body: some View {
        TimelineView(.everyMinute) { context in face(context.date) }
            .accessibilityHidden(true)
    }

    private func face(_ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(date, format: .dateTime.hour().minute())
                .font(.system(size: 58, weight: .medium, design: .rounded)).monospacedDigit()
            Text(date, format: .dateTime.weekday(.wide).month(.wide).day())
                .font(.title3.weight(.medium))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(.black.opacity(0.52), in: RoundedRectangle(cornerRadius: 16))
    }
}
