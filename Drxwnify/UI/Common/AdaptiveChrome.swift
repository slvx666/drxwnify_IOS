import SwiftUI
import UIKit
import MediaPlayer
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins

/// Единый слой системного интерфейса:
/// - **iOS 26+**: нативный Liquid Glass (`GlassEffectContainer`, `.glassEffect`, `.tabBarMinimizeBehavior`).
/// - **iOS 15–25**: классический iOS с материалами (`UIBlurEffect` / `.ultraThinMaterial`) и чёткой
///   вёрсткой под узкие экраны (320×568 pt).
enum AdaptiveOS {
    static var isLiquidGlass: Bool {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { return true }
        #endif
        return false
    }
}

/// Общий стек навигации: `NavigationStack` на iOS 16+, одностековый `NavigationView` на iOS 15.
struct AdaptiveNavigation<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationStack { content }
        } else {
            NavigationView { content }
                .navigationViewStyle(.stack)
        }
    }
}

/// Контейнер для рядов стеклянных кнопок: на iOS 26+ объединяет соседние элементы в единый `GlassEffectContainer`,
/// на iOS 15–25 прозрачно отдаёт содержимое без лишних обёрток.
struct AdaptiveGlassContainer<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    init(spacing: CGFloat = 10, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// Адаптивная подложка-капсула: Liquid Glass на iOS 26+, мягкий системный материал/фон на iOS 15–25.
struct AdaptiveGlassCapsule: ViewModifier {
    var tint: Color? = nil
    var interactive: Bool = true
    var classicFill: Color = Color.secondary.opacity(0.2)
    var classicStroke: Color = Color.secondary.opacity(0.32)

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if let tint = tint {
                if interactive {
                    content.glassEffect(.regular.tint(tint).interactive(), in: .capsule)
                } else {
                    content.glassEffect(.regular.tint(tint), in: .capsule)
                }
            } else {
                if interactive {
                    content.glassEffect(.regular.interactive(), in: .capsule)
                } else {
                    content.glassEffect(.regular, in: .capsule)
                }
            }
        } else {
            classicBody(content)
        }
        #else
        classicBody(content)
        #endif
    }

    @ViewBuilder private func classicBody(_ content: Content) -> some View {
        if let tint = tint {
            content
                .background(Capsule(style: .continuous).fill(tint))
        } else {
            content
                .background(Capsule(style: .continuous).fill(classicFill))
                .overlay(Capsule(style: .continuous).stroke(classicStroke, lineWidth: 0.75))
        }
    }
}

/// Адаптивная круглая кнопка: Liquid Glass на iOS 26+, классический круг на iOS 15–25.
struct AdaptiveGlassCircle: ViewModifier {
    var tint: Color? = nil
    var interactive: Bool = true
    var classicFill: Color = Color.secondary.opacity(0.2)
    var classicStroke: Color = Color.clear

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if let tint = tint {
                if interactive {
                    content.glassEffect(.regular.tint(tint).interactive(), in: .circle)
                } else {
                    content.glassEffect(.regular.tint(tint), in: .circle)
                }
            } else {
                if interactive {
                    content.glassEffect(.regular.interactive(), in: .circle)
                } else {
                    content.glassEffect(.regular, in: .circle)
                }
            }
        } else {
            classicBody(content)
        }
        #else
        classicBody(content)
        #endif
    }

    @ViewBuilder private func classicBody(_ content: Content) -> some View {
        if let tint = tint {
            content.background(Circle().fill(tint))
        } else {
            content
                .background(Circle().fill(classicFill))
                .overlay(Circle().stroke(classicStroke, lineWidth: classicStroke == .clear ? 0 : 1))
        }
    }
}

/// Адаптивная скруглённая карточка/кнопка: Liquid Glass на iOS 26+, цветная карточка темы на iOS 15–25.
struct AdaptiveGlassRect: ViewModifier {
    var cornerRadius: CGFloat = 14
    var tint: Color? = nil
    var interactive: Bool = true
    var classicFill: Color? = nil

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            if let tint = tint {
                if interactive {
                    content.glassEffect(.regular.tint(tint).interactive(), in: shape)
                } else {
                    content.glassEffect(.regular.tint(tint), in: shape)
                }
            } else {
                if interactive {
                    content.glassEffect(.regular.interactive(), in: shape)
                } else {
                    content.glassEffect(.regular, in: shape)
                }
            }
        } else {
            classicBody(content)
        }
        #else
        classicBody(content)
        #endif
    }

    @ViewBuilder private func classicBody(_ content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let fill: Color = classicFill ?? AppTheme.cardBackground ?? Color.secondary.opacity(0.2)
        content
            .background(tint ?? fill)
            .clipShape(shape)
    }
}

/// Сворачивание нижней панели вкладок при прокрутке на iOS 26+.
struct AdaptiveTabBarMinimize: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

struct AdaptiveSearchable: ViewModifier {
    @Binding var text: String
    @Binding var isPresented: Bool
    let prompt: String

    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.searchable(text: $text, isPresented: $isPresented,
                               placement: .navigationBarDrawer(displayMode: .automatic), prompt: prompt)
        } else {
            content.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .automatic), prompt: prompt)
        }
    }
}

/// Единая обёртка темы для любого `.sheet`: тёмная схема + `ThemedRoot(theme: AppTheme.current)`.
struct ThemedSheetModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .preferredColorScheme(.dark)
            .modifier(ThemedRoot(theme: AppTheme.current))
    }
}

extension View {
    func adaptiveSearchable(text: Binding<String>, isPresented: Binding<Bool>, prompt: String) -> some View {
        modifier(AdaptiveSearchable(text: text, isPresented: isPresented, prompt: prompt))
    }

    func adaptiveGlassCapsule(
        tint: Color? = nil,
        interactive: Bool = true,
        classicFill: Color = Color.secondary.opacity(0.2),
        classicStroke: Color = Color.secondary.opacity(0.32)
    ) -> some View {
        modifier(AdaptiveGlassCapsule(tint: tint, interactive: interactive, classicFill: classicFill, classicStroke: classicStroke))
    }

    func adaptiveGlassCircle(
        tint: Color? = nil,
        interactive: Bool = true,
        classicFill: Color = Color.secondary.opacity(0.2),
        classicStroke: Color = Color.clear
    ) -> some View {
        modifier(AdaptiveGlassCircle(tint: tint, interactive: interactive, classicFill: classicFill, classicStroke: classicStroke))
    }

    func adaptiveGlassRect(
        cornerRadius: CGFloat = 14,
        tint: Color? = nil,
        interactive: Bool = true,
        classicFill: Color? = nil
    ) -> some View {
        modifier(AdaptiveGlassRect(cornerRadius: cornerRadius, tint: tint, interactive: interactive, classicFill: classicFill))
    }

    func adaptiveTabBarMinimize() -> some View {
        modifier(AdaptiveTabBarMinimize())
    }

    @ViewBuilder func adaptiveZoomSource<ID: Hashable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 18.0, *) {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
        #else
        self
        #endif
    }

    @ViewBuilder func adaptiveZoomDestination<ID: Hashable>(sourceID: ID, in namespace: Namespace.ID) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 18.0, *) {
            navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self
        }
        #else
        self
        #endif
    }

    func themedSheet() -> some View {
        modifier(ThemedSheetModifier())
    }
}

// MARK: - Полоски громкости в стиле AIMP (Android 1.5.0)

final class SystemVolumeController: NSObject, ObservableObject {
    static let shared = SystemVolumeController()

    @Published var volume: Float = AVAudioSession.sharedInstance().outputVolume
    private var observation: NSKeyValueObservation?
    private weak var volumeSlider: UISlider?

    private override init() {
        super.init()
        let session = AVAudioSession.sharedInstance()
        volume = session.outputVolume
        observation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let v = change.newValue else { return }
            DispatchQueue.main.async { self?.volume = v }
        }
    }

    func bind(_ slider: UISlider?) {
        volumeSlider = slider
    }

    func set(_ value: Float) {
        let clamped = max(0, min(1, value))
        volume = clamped
        DispatchQueue.main.async { [weak self] in
            self?.volumeSlider?.setValue(clamped, animated: false)
            self?.volumeSlider?.sendActions(for: .touchUpInside)
        }
    }
}

private struct HiddenSystemVolumeBridge: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        v.alpha = 0.001
        if let slider = v.subviews.compactMap({ $0 as? UISlider }).first {
            SystemVolumeController.shared.bind(slider)
        }
        return v
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {
        if let slider = uiView.subviews.compactMap({ $0 as? UISlider }).first {
            SystemVolumeController.shared.bind(slider)
        }
    }
}

struct AimpVolumeBar: View {
    @ObservedObject private var controller = SystemVolumeController.shared
    var segments: Int = 20

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: iconName)
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
                .frame(width: 18)

            GeometryReader { geo in
                let activeCount = Int((controller.volume * Float(segments)).rounded())
                HStack(spacing: 3) {
                    ForEach(0..<segments, id: \.self) { idx in
                        let lit = idx < activeCount
                        let ratio = CGFloat(idx + 1) / CGFloat(segments)
                        let h = max(6, geo.size.height * (0.35 + 0.65 * ratio))
                        Capsule(style: .continuous)
                            .fill(lit ? Color.accentColor : Color.secondary.opacity(0.28))
                            .frame(maxWidth: .infinity)
                            .frame(height: h)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            let w = max(1, geo.size.width)
                            let fraction = Float(g.location.x / w)
                            controller.set(fraction)
                        }
                )
            }
            .frame(height: 22)

            Text("\(Int((controller.volume * 100).rounded()))%")
                .font(.caption2.monospacedDigit())
                .foregroundColor(.secondary)
                .frame(width: 34, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .adaptiveGlassCapsule(interactive: false, classicFill: Color.secondary.opacity(0.14), classicStroke: Color.secondary.opacity(0.22))
        .background(HiddenSystemVolumeBridge().frame(width: 1, height: 1).allowsHitTesting(false))
    }

    private var iconName: String {
        if controller.volume <= 0.01 { return "speaker.slash.fill" }
        if controller.volume < 0.4 { return "speaker.wave.1.fill" }
        if controller.volume < 0.75 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

// MARK: - QR-код для экрана «О приложении» (Android 2.2.0)

struct QRCodeView: View {
    let text: String
    var size: CGFloat = 180

    var body: some View {
        if let image = makeQR(text) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .padding(12)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func makeQR(_ string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
