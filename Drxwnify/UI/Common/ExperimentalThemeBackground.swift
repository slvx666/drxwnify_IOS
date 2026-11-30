import SwiftUI

struct ExperimentalThemeBackground: View {
    let theme: AppTheme

    var body: some View {
        switch theme {
        case .satanic:
            let suffix = theme.satanicMode == "OFF" ? "_light" : (theme.satanicMode == "DUSK" ? "_dusk" : "")
            if let image = UIImage(named: "satanic_library" + suffix) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .opacity(0.9)
            }
        case .gothic:
            if let image = UIImage(named: "gothic_home") {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .opacity(0.72)
            }
        case .street:
            Canvas { context, size in
                let paint = Color(UIColor(hex: 0xE38BD2)).opacity(0.2)
                for index in 0..<48 {
                    let x = CGFloat((index * 83 + 29) % 101) / 100 * size.width
                    let y = CGFloat((index * 47 + 17) % 103) / 102 * size.height
                    let radius = CGFloat(index % 4 + 1)
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius, height: radius)), with: .color(paint))
                }
                var halo = Path()
                halo.addEllipse(in: CGRect(x: size.width - 92, y: size.height * 0.18, width: 110, height: 110))
                context.stroke(halo, with: .color(paint), lineWidth: 5)
            }
        case .breakcore:
            Canvas { context, size in
                let line = Color(UIColor(hex: 0xA69BD6)).opacity(0.07)
                var y: CGFloat = 0
                while y < size.height {
                    context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(line))
                    y += 4
                }
            }
        default:
            EmptyView()
        }
    }
}
