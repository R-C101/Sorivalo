import SwiftUI

/// The native panel can publish hundreds of samples during a drag. Show them
/// in the wells immediately and rebuild lighting after the wheel settles.
struct ColorEditor: View {
    @ObservedObject var p: Preferences
    @State private var fields: [String]
    private let labels = ["First", "Middle", "Last"]

    init(p: Preferences) {
        self.p = p
        _fields = State(initialValue: p.customColors.values.map(CustomColors.hex))
    }

    var body: some View {
        let values = fields.compactMap(CustomColors.parse)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ForEach(fields.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(labels[i]).foregroundStyle(.secondary)
                        HStack(spacing: 5) {
                            ColorPicker(labels[i], selection: binding(i), supportsOpacity: false)
                                .labelsHidden()
                            TextField("Hex", text: $fields[i])
                                .textFieldStyle(.roundedBorder).labelsHidden().monospaced()
                                .accessibilityLabel(labels[i] + " color hex code")
                        }
                    }
                }
                Button("Reset") { fields = CustomColors.initial.map(CustomColors.hex) }
                    .padding(.top, 18)
            }
            if values.count != 3 {
                Text("Enter six digits from 0–9 or A–F, like #47E7FF.").foregroundStyle(.orange)
            } else {
                Text(
                    "Pick a color or type its hex code. Bars use all three colors. The glow and 3D visuals use the first and last."
                )
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: fields) {
            guard values.count == 3, values != p.customColors.values else { return }
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled { p.customColors = CustomColors(values) }
        }
        .onDisappear {
            if values.count == 3 && values != p.customColors.values { p.customColors = CustomColors(values) }
        }
    }

    private func binding(_ i: Int) -> Binding<SwiftUI.Color> {
        Binding(
            get: { SwiftUI.Color(nsColor: rgb(CustomColors.parse(fields[i]) ?? p.customColors.values[i])) },
            set: { if let value = CustomColors.value(NSColor($0)) { fields[i] = CustomColors.hex(value) } })
    }
}
