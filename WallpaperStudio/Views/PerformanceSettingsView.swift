import SwiftUI

struct PerformanceSettingsView: View {
    @ObservedObject var engine: WallpaperEngine

    var body: some View {
        Form {
            Toggle("Pause wallpapers in Low Power Mode", isOn: Binding {
                engine.profiles.global.pauseInLowPowerMode
            } set: { enabled in
                engine.setLowPowerPreference(enabled)
            })
        }
        .formStyle(.grouped)
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
    }
}
