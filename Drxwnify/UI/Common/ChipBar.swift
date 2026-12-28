import SwiftUI
import UIKit

/// Горизонтальный ряд фильтров-«капсул»:
/// - **iOS 26+**: нативный Liquid Glass (`AdaptiveGlassContainer` + интерактивные стеклянные капсулы).
/// - **iOS 15–25**: проверенная UIKit-реализация (`UIScrollView` + `UITapGestureRecognizer`).
struct ChipBar: View {
    struct Item: Equatable, Identifiable {
        let id: String
        let title: String
    }

    let items: [Item]
    let selected: String?
    var height: CGFloat = 34
    var horizontalPadding: CGFloat = 16
    var onSelect: (String) -> Void

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            ScrollView(.horizontal, showsIndicators: false) {
                AdaptiveGlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(items) { item in
                            let isSelected = item.id == selected
                            Button(action: {
                                UISelectionFeedbackGenerator().selectionChanged()
                                onSelect(item.id)
                            }) {
                                Text(item.title)
                                    .font(AppTheme.current.monospaced
                                          ? .system(.subheadline, design: .monospaced).weight(.medium)
                                          : .subheadline.weight(.medium))
                                    .foregroundColor(isSelected ? Color(.systemBackground) : .primary)
                                    .padding(.horizontal, 16)
                                    .frame(height: height)
                                    .adaptiveGlassCapsule(tint: isSelected ? Color.accentColor : nil, interactive: true)
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(AppTheme.current == .satanic ? AppTheme.current.ink.opacity(isSelected ? 0.85 : 0.32) : .clear, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(PlainButtonStyle())
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.vertical, 2)
                }
            }
        } else {
            ClassicUIKitChipBar(items: items, selected: selected, height: height, horizontalPadding: horizontalPadding, onSelect: onSelect)
        }
        #else
        ClassicUIKitChipBar(items: items, selected: selected, height: height, horizontalPadding: horizontalPadding, onSelect: onSelect)
        #endif
    }
}

private struct ClassicUIKitChipBar: UIViewRepresentable {
    let items: [ChipBar.Item]
    let selected: String?
    var height: CGFloat = 34
    var horizontalPadding: CGFloat = 16
    var onSelect: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceVertical = false
        scroll.backgroundColor = .clear
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: horizontalPadding),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -horizontalPadding),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        context.coordinator.stack = stack
        context.coordinator.attach(scroll)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        let c = context.coordinator
        c.onSelect = onSelect
        if c.items != items { c.rebuild(items, height: height) }
        c.style(selected: selected)
    }

    final class Coordinator: NSObject {
        weak var stack: UIStackView?
        var items: [ChipBar.Item] = []
        var chips: [UILabel] = []
        var onSelect: (String) -> Void = { _ in }

        func attach(_ scroll: UIScrollView) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            tap.cancelsTouchesInView = false
            scroll.addGestureRecognizer(tap)
        }

        func rebuild(_ items: [ChipBar.Item], height: CGFloat) {
            self.items = items
            chips.forEach { $0.removeFromSuperview() }
            chips = items.map { item in
                let l = PaddedLabel()
                l.text = item.title
                let size = UIFont.preferredFont(forTextStyle: .subheadline).pointSize
                l.font = AppTheme.current.monospaced
                    ? .monospacedSystemFont(ofSize: size, weight: .medium) : .systemFont(ofSize: size, weight: .medium)
                l.textAlignment = .center
                l.layer.cornerRadius = height / 2
                l.layer.cornerCurve = .continuous
                l.clipsToBounds = true
                l.isAccessibilityElement = true
                l.translatesAutoresizingMaskIntoConstraints = false
                l.heightAnchor.constraint(equalToConstant: height).isActive = true
                stack?.addArrangedSubview(l)
                return l
            }
        }

        func style(selected: String?) {
            let accent = AppTheme.current.palette.map { UIColor(hex: $0.accent) } ?? UIColor(Color.accentColor)
            for (i, l) in chips.enumerated() {
                let on = items[i].id == selected
                l.backgroundColor = on ? accent : UIColor.secondaryLabel.withAlphaComponent(0.2)
                l.textColor = on ? .systemBackground : .label
                l.accessibilityTraits = on ? [.button, .selected] : .button
            }
        }

        @objc private func tapped(_ g: UITapGestureRecognizer) {
            guard g.state == .ended else { return }
            var best: (Int, CGFloat)?
            for (i, l) in chips.enumerated() {
                let x = g.location(in: l).x
                let d = x < 0 ? -x : max(0, x - l.bounds.width)
                if d <= 6, best == nil || d < best!.1 { best = (i, d) }
            }
            guard let i = best?.0 else { return }
            let l = chips[i]
            l.alpha = 0.6
            UIView.animate(withDuration: 0.2) { l.alpha = 1 }
            onSelect(items[i].id)
        }
    }
}

private final class PaddedLabel: UILabel {
    var inset: CGFloat = 16
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + inset * 2, height: s.height)
    }
}
