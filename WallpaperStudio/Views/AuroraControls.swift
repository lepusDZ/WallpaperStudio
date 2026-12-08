import SwiftUI

struct AuroraControls: View {
    let settings: AuroraSettings
    let resetEnabled: Bool
    let resetTitle: String
    let save: (AuroraSettings) -> Void

    let reset: () -> Void
    let preview: (AuroraSettings?) -> Void
    @State private var draft: AuroraSettings

    init(settings: AuroraSettings, resetEnabled: Bool, resetTitle: String,
         save: @escaping (AuroraSettings) -> Void, reset: @escaping () -> Void,
         preview: @escaping (AuroraSettings?) -> Void = { _ in }) {
        self.settings = settings
        self.resetEnabled = resetEnabled
        self.resetTitle = resetTitle
        self.save = save
        self.reset = reset
        self.preview = preview
        _draft = State(initialValue: settings)
    }

    init(item: Wallpaper, preview: @escaping (AuroraSettings?) -> Void, save: @escaping (AuroraSettings) -> Void) {
        self.init(settings: item.auroraSettings, resetEnabled: item.auroraOverride != nil,
                  resetTitle: "Reset Appearance", save: save, reset: { save(item.packageDefaults) }, preview: preview)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Scene appearance").font(.headline)
            Picker("Pattern", selection: $draft.style) {
                ForEach(SceneStyle.allCases) { Text($0.title).tag($0) }
            }
            SceneAppearanceFields(draft: $draft)
            HStack {
                Button("Save Appearance") { save(draft) }.disabled(draft == settings)
                Button("Revert") { draft = settings }.disabled(draft == settings)
            }
            Button(resetTitle, action: reset).disabled(!resetEnabled)
        }
        .onChange(of: settings) { _, saved in draft = saved }
        .onChange(of: draft) { _, value in preview(value == settings ? nil : value) }
    }
}

struct SceneAppearanceFields: View {
    @Binding var draft: AuroraSettings

    var body: some View {
        Group {
            ColorPicker("First color", selection: color(\.violet), supportsOpacity: false)
            ColorPicker("Second color", selection: color(\.teal), supportsOpacity: false)
            Stepper(value: number(\.speed), in: AuroraSettings.speedProperty.range, step: AuroraSettings.speedProperty.step) {
                Text("Speed \(draft.speed.formatted())×")
            }
            Stepper(value: number(\.intensity), in: AuroraSettings.intensityProperty.range, step: AuroraSettings.intensityProperty.step) {
                Text("Intensity \(draft.intensity.formatted(.percent))")
            }
            Toggle("React to pointer", isOn: $draft.followsPointer)
        }
    }

    private func number(_ key: WritableKeyPath<AuroraSettings, Double>) -> Binding<Double> {
        Binding(get: { draft[keyPath: key] }, set: { draft[keyPath: key] = $0 })
    }

    private func color(_ key: WritableKeyPath<AuroraSettings, AuroraSettings.RGB>) -> Binding<Color> {
        Binding(get: { draft[keyPath: key].color }, set: { value in
            guard let rgb = NSColor(value).usingColorSpace(.sRGB) else { return }
            draft[keyPath: key] = .init(red: Double(rgb.redComponent), green: Double(rgb.greenComponent),
                                          blue: Double(rgb.blueComponent))
        })
    }
}

extension AuroraSettings.RGB {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
}
