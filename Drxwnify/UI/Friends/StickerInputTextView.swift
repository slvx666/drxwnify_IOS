import SwiftUI
import UIKit
import ImageIO

/// A rich text input field for chat that renders inline sticker tokens (`\u{E000}id\u{E001}`)
/// as `NSTextAttachment` images instead of raw unicode characters.
struct StickerInputTextView: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var canWrite: Bool
    var onTyping: () -> Void
    var onSend: () -> Void

    static let stickerAttrKey = NSAttributedString.Key("drx_sticker_id")

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.backgroundColor = .clear
        tv.font = UIFont.systemFont(ofSize: 16)
        tv.textColor = .label
        tv.delegate = context.coordinator
        tv.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        tv.textContainer.lineFragmentPadding = 0
        tv.isScrollEnabled = false
        tv.returnKeyType = .send
        tv.enablesReturnKeyAutomatically = true
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let placeholderLabel = UILabel()
        placeholderLabel.text = placeholder
        placeholderLabel.font = UIFont.systemFont(ofSize: 16)
        placeholderLabel.textColor = .placeholderText
        placeholderLabel.tag = 999
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        tv.addSubview(placeholderLabel)

        NSLayoutConstraint.activate([
            placeholderLabel.leadingAnchor.constraint(equalTo: tv.leadingAnchor, constant: 8),
            placeholderLabel.centerYAnchor.constraint(equalTo: tv.centerYAnchor)
        ])

        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        uiView.isUserInteractionEnabled = canWrite
        if let ph = uiView.viewWithTag(999) as? UILabel {
            ph.isHidden = !text.isEmpty
            ph.text = placeholder
        }

        if context.coordinator.currentText != text {
            context.coordinator.isUpdating = true
            context.coordinator.currentText = text
            uiView.attributedText = Self.attributedString(from: text, font: uiView.font ?? UIFont.systemFont(ofSize: 16))
            context.coordinator.isUpdating = false
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: StickerInputTextView
        var currentText: String = ""
        var isUpdating = false

        init(_ parent: StickerInputTextView) {
            self.parent = parent
            self.currentText = parent.text
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !isUpdating else { return }
            let raw = StickerInputTextView.rawString(from: textView.attributedText)
            currentText = raw
            parent.text = raw
            if let ph = textView.viewWithTag(999) {
                ph.isHidden = !raw.isEmpty
            }
            if !raw.isEmpty {
                parent.onTyping()
            }
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text == "\n" {
                if !parent.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    parent.onSend()
                }
                return false
            }
            return true
        }
    }

    // MARK: - Conversions

    static func attributedString(from text: String, font: UIFont) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let parts = StickerStore.parts(text)
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor.label
        ]

        for part in parts {
            switch part {
            case .text(let str):
                result.append(NSAttributedString(string: str, attributes: baseAttrs))
            case .image(let id):
                if let img = loadStickerThumb(id: id, size: font.lineHeight) {
                    let attachment = NSTextAttachment()
                    attachment.image = img
                    attachment.bounds = CGRect(x: 0, y: font.descender, width: font.lineHeight, height: font.lineHeight)
                    let attrString = NSMutableAttributedString(attachment: attachment)
                    attrString.addAttributes([
                        stickerAttrKey: id,
                        .font: font
                    ], range: NSRange(location: 0, length: attrString.length))
                    result.append(attrString)
                } else {
                    result.append(NSAttributedString(string: "\(Stickers.start)\(id)\(Stickers.end)", attributes: baseAttrs))
                }
            }
        }
        return result
    }

    static func rawString(from attrString: NSAttributedString) -> String {
        var result = ""
        let fullRange = NSRange(location: 0, length: attrString.length)

        attrString.enumerateAttributes(in: fullRange, options: []) { attrs, range, _ in
            if let stickerId = attrs[stickerAttrKey] as? String {
                result.append("\(Stickers.start)\(stickerId)\(Stickers.end)")
            } else {
                let sub = (attrString.string as NSString).substring(with: range)
                // Filter out any stray object replacement characters
                let cleaned = sub.replacingOccurrences(of: "\u{FFFC}", with: "")
                result.append(cleaned)
            }
        }
        return result
    }

    private static var thumbCache: [String: UIImage] = [:]

    static func loadStickerThumb(id: String, size: CGFloat) -> UIImage? {
        if let cached = thumbCache[id] { return cached }
        guard let url = StickerStore.byId[id]?.url ?? Bundle.main.url(forResource: id, withExtension: "webp"),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }

        let original = UIImage(cgImage: cg)
        let targetSize = CGSize(width: size, height: size)
        UIGraphicsBeginImageContextWithOptions(targetSize, false, UIScreen.main.scale)
        original.draw(in: CGRect(origin: .zero, size: targetSize))
        let thumb = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()

        if let t = thumb {
            thumbCache[id] = t
            return t
        }
        return original
    }
}
