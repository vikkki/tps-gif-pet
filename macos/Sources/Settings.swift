import SwiftUI

final class Options: ObservableObject {
    @Published var value = Preferences.load() {
        didSet {
            value.save()
            changed?()
        }
    }
    @Published var reading = String(localized: "Connecting to Codex")
    var changed: (() -> Void)?
    var preview: (() -> Void)?
    var choose: (() -> Void)?
    var select: ((Skin) -> Void)?
}

struct SettingsView: View {
    @ObservedObject var model: Options
    @State private var section = 0
    private let accent = Color(red: 0.43, green: 0.35, blue: 0.84)

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "pawprint.fill")
                    .font(.system(size: 22)).foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(accent, in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Codex TPS Pet").font(.system(size: 17, weight: .semibold))
                    Text(model.reading).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Preview (8s)"), systemImage: "play.fill") { model.preview?() }
            }
            Picker(String(localized: "Preferences"), selection: $section) {
                Text(String(localized: "Appearance")).tag(0)
                Text(String(localized: "Speed")).tag(1)
                Text(String(localized: "Interaction")).tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            Group {
                switch section {
                case 0: appearance
                case 1: speed
                default: interaction
                }
            }
            .frame(maxWidth: .infinity, minHeight: 278, alignment: .topLeading)
            Divider()
            HStack {
                Text(String(localized: "Changes save automatically")).foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button(String(localized: "Restore Defaults")) {
                    model.select?(Preferences().skin)
                    model.value = Preferences()
                }
            }
        }
        .padding(22)
        .frame(width: 510)
        .tint(accent)
    }

    private var appearance: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(String(localized: "Skin")).frame(width: 80, alignment: .leading)
                Picker(String(localized: "Skin"), selection: Binding(get: { model.value.skin }, set: { model.select?($0) })) {
                    ForEach(Skin.allCases, id: \.self) { skin in
                        if skin != .custom || model.value.customPath != nil {
                            Text(skin.label).tag(skin)
                        }
                    }
                }.labelsHidden()
                Button(String(localized: "Choose GIF…")) { model.choose?() }
            }
            slider(String(localized: "Size"), $model.value.size, 80...240, 4, "\(Int(model.value.size)) pt")
            slider(String(localized: "Opacity"), $model.value.opacity, 0.3...1, 0.05, "\(Int((100 * model.value.opacity).rounded()))%")
            Divider()
            HStack {
                Text(String(localized: "Position")).frame(width: 80, alignment: .leading)
                Button(String(localized: "Left")) { model.value.dock(left: true) }
                Button(String(localized: "Right")) { model.value.dock(left: false) }
                Text(String(localized: "Or drag the pet to move it")).foregroundStyle(.secondary).font(.callout)
            }
            HStack(spacing: 18) {
                Toggle(String(localized: "Mirror on the left"), isOn: $model.value.autoMirror)
                Toggle(String(localized: "Flip horizontally"), isOn: $model.value.flip)
            }
            Toggle(String(localized: "Show Speed Badge"), isOn: $model.value.showBadge)
            Toggle(String(localized: "Show in Other Apps"), isOn: $model.value.pinned)
        }
    }

    private var speed: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(String(localized: "Curve")).frame(width: 80, alignment: .leading)
                Picker(String(localized: "Curve"), selection: $model.value.curve) {
                    ForEach(ResponseCurve.allCases, id: \.self) { Text($0.label).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            slider(String(localized: "Min speed"), $model.value.minimum, 0.1...1.5, 0.1, String(format: "%.1f×", model.value.minimum))
            slider(String(localized: "Max speed"), $model.value.maximum, 1.5...8, 0.25, String(format: "%.2f×", model.value.maximum))
            slider(String(localized: "Start at"), $model.value.floor, 0...30, 1, "\(Int(model.value.floor)) tok/s")
            slider(String(localized: "Max at"), $model.value.ceiling, 35...300, 5, "\(Int(model.value.ceiling)) tok/s")
            HStack {
                Text(String(localized: "Idle")).frame(width: 80, alignment: .leading)
                Picker(String(localized: "Idle"), selection: $model.value.idle) {
                    ForEach(IdleMode.allCases, id: \.self) { Text($0.label).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            Text(String(localized: "Speed estimates use the latest local Codex session. Readings may lag while Codex batches usage updates."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var interaction: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 18) {
                Toggle(String(localized: "Spin Entire Pet"), isOn: $model.value.alwaysSpin)
                Toggle(String(localized: "Spin on double-click"), isOn: $model.value.spin)
                    .disabled(model.value.alwaysSpin)
            }
            Text(String(localized: "Double-click to speed up. Keep clicking to cycle through the lines below.")).foregroundStyle(.secondary)
            TextEditor(text: $model.value.phrases)
                .font(.body).padding(6).frame(height: 144)
                .scrollContentBackground(.hidden)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
            Text(String(localized: "One phrase per line. Up to 20 lines, 60 characters each."))
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func slider(_ name: String, _ val: Binding<Double>, _ range: ClosedRange<Double>,
                        _ increment: Double, _ label: String) -> some View {
        HStack {
            Text(name).frame(width: 80, alignment: .leading)
            Slider(value: Binding(get: { val.wrappedValue }, set: { raw in
                let rounded = (raw / increment).rounded() * increment
                let bounded = min(range.upperBound, max(range.lowerBound, rounded))
                if val.wrappedValue != bounded { val.wrappedValue = bounded }
            }), in: range).accessibilityLabel(name)
            Text(label).monospacedDigit().foregroundStyle(.secondary).frame(width: 76, alignment: .trailing)
        }
    }
}
