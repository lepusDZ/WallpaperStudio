import SwiftUI

struct PerformanceSettingsView: View {
    @ObservedObject var engine: WallpaperEngine
    @State private var display: DisplayID?

    private var profile: Binding<PerformanceProfile> {
        Binding {
            display.map { engine.profiles.profile(for: $0) } ?? engine.profiles.global
        } set: { value in
            engine.setProfile(value, for: display)
        }
    }

    var body: some View {
        Form {
            Picker("Profile", selection: $display) {
                Text("Global").tag(nil as DisplayID?)
                ForEach(engine.displays) { screen in
                    Text(screen.name).tag(Optional(screen.id))
                }
            }
            if let display {
                Toggle("Use global profile", isOn: Binding {
                    engine.profiles.overrides[display.rawValue] == nil
                } set: { inherit in
                    engine.setProfile(inherit ? nil : engine.profiles.global, for: display)
                })
            }
            Section {
                Picker("Frame rate limit", selection: profile.frameRate) {
                    ForEach(FrameRateLimit.allCases, id: \.self) { limit in
                        Text(limit == .source ? "Source / default" : "\(limit.rawValue) FPS").tag(limit)
                    }
                }
                Toggle("Pause in Low Power Mode", isOn: profile.pauseInLowPowerMode)
            } footer: {
                Text("Video plays at its source cadence. Frame limits apply to renderers that schedule frames.")
            }
            .disabled(display.map { engine.profiles.overrides[$0.rawValue] == nil } ?? false)
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .onChange(of: engine.displays) { _, screens in
            if let display, !screens.contains(where: { $0.id == display }) { self.display = nil }
        }
    }
}
