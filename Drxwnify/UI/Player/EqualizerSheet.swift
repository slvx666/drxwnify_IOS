import SwiftUI

/// Эквалайзер (Android `EqScreen` + `GraphicEq`): вкл/выкл, пресеты, 10 вертикальных полос ±12 дБ,
/// плюс стереобаланс (Android `BalanceAudioProcessor`) и предупреждение для HLS-потоков.
struct EqualizerSheet: View {
    @ObservedObject private var eq = Equalizer.shared
    @EnvironmentObject private var player: PlayerController
    @Environment(\.presentationMode) private var presentation

    private var isHlsNow: Bool {
        !player.servingLocal && Equalizer.isHls(player.servingStream?.url)
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 18) {
                    if isHlsNow {
                        HStack(spacing: 10) {
                            Image(systemName: "info.circle.fill").foregroundColor(.orange)
                            Text("Текущий поток идёт по HLS — системный аудио-тап iOS работает на скачанных файлах и прямых MP3/M4A потоках.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .adaptiveGlassRect(cornerRadius: 14, interactive: false)
                    }

                    Picker("", selection: Binding(get: { eq.enabled }, set: { on in
                        eq.enabled = on
                        if on { player.applyEqualizer() }
                    })) {
                        Text(L("eq_off")).tag(false)
                        Text(L("eq_on")).tag(true)
                    }
                    .pickerStyle(SegmentedPickerStyle())

                    ScrollView(.horizontal, showsIndicators: false) {
                        AdaptiveGlassContainer(spacing: 8) {
                            HStack(spacing: 8) {
                                ForEach(Equalizer.Preset.allCases, id: \.self) { p in
                                    let selected = eq.matchingPreset == p
                                    Button(action: { select(p) }) {
                                        Text(p.title)
                                            .font(.subheadline.weight(.medium))
                                            .padding(.horizontal, 14).frame(height: 34)
                                            .foregroundColor(selected ? Color(.systemBackground) : .primary)
                                            .adaptiveGlassCapsule(tint: selected ? Color.accentColor : nil, interactive: true)
                                    }
                                    .buttonStyle(PlainButtonStyle())
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(Equalizer.frequencies.indices, id: \.self) { i in band(i).frame(maxWidth: .infinity) }
                    }
                    .frame(height: 240)
                    .opacity(eq.enabled ? 1 : 0.45)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(L("stereo_balance")).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(balanceLabel).font(.caption.monospacedDigit()).foregroundColor(.secondary)
                        }
                        HStack(spacing: 8) {
                            Text(L("stereo_left_short")).font(.caption2).foregroundColor(.secondary)
                            Slider(value: Binding(
                                get: { Double(eq.stereoBalance) },
                                set: { v in
                                    let snapped = abs(v) < 0.05 ? 0 : (v * 20).rounded() / 20
                                    eq.stereoBalance = Float(snapped)
                                    player.applyEqualizer()
                                }
                            ), in: -1.0...1.0)
                            Text(L("stereo_right_short")).font(.caption2).foregroundColor(.secondary)
                        }
                    }
                    .padding(14)
                    .adaptiveGlassRect(cornerRadius: 16, interactive: false)

                    Button(L("eq_reset")) {
                        eq.gains = Equalizer.Preset.flat.gains
                        eq.stereoBalance = 0
                    }
                    .disabled(eq.gains == Equalizer.Preset.flat.gains && eq.stereoBalance == 0)
                }
                .padding(16)
            }
            .background(AppTheme.rowBackground.ignoresSafeArea())
            .navigationTitle(L("equalizer_header"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(trailing: Button(L("close")) { presentation.wrappedValue.dismiss() })
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .themedSheet()
    }

    private var balanceLabel: String {
        if abs(eq.stereoBalance) < 0.01 { return L("stereo_balance_center") }
        let left = eq.stereoBalance > 0 ? Int(((1 - eq.stereoBalance) * 100).rounded()) : 100
        let right = eq.stereoBalance < 0 ? Int(((1 + eq.stereoBalance) * 100).rounded()) : 100
        return L("stereo_balance_value", left, right)
    }

    private func select(_ p: Equalizer.Preset) {
        eq.gains = p.gains
        if !eq.enabled {
            eq.enabled = true
            player.applyEqualizer()
        }
    }

    private func band(_ i: Int) -> some View {
        let g = eq.gains[i]
        return VStack(spacing: 6) {
            Text((g > 0 ? "+" : "") + String(format: "%.0f", g)).font(.caption2.monospacedDigit()).foregroundColor(.secondary)
            GeometryReader { geo in
                Slider(value: Binding(get: { Double(eq.gains[i]) }, set: { v in
                    var gains = eq.gains
                    gains[i] = Float((v * 2).rounded() / 2)
                    eq.gains = gains
                    if !eq.enabled { eq.enabled = true; player.applyEqualizer() }
                }), in: Double(-Equalizer.maxDb)...Double(Equalizer.maxDb))
                .frame(width: geo.size.height)
                .rotationEffect(.degrees(-90))
                .frame(width: geo.size.width, height: geo.size.height)
            }
            Text(Equalizer.labels[i]).font(.caption2).foregroundColor(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(Equalizer.labels[i]) Hz")
    }
}
