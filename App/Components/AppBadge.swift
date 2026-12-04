import DuostoreCore
import SwiftUI

/// A tinted rounded square with the app's initial. Decorative: the app name sits next to it.
struct AppBadge: View {
    enum Size {
        /// 16 pt, radius 4 (filter chips).
        case small
        /// 20 pt, radius 5 (sidebar).
        case regular
        /// 24 pt, radius 6 (table rows).
        case large

        var side: CGFloat {
            switch self {
            case .small: 16
            case .regular: 20
            case .large: 24
            }
        }

        var radius: CGFloat {
            switch self {
            case .small: 4
            case .regular: 5
            case .large: 6
            }
        }

        var fontSize: CGFloat {
            switch self {
            case .small: 9
            case .regular: 10
            case .large: 11
            }
        }
    }

    private let initial: String
    private let tint: AppTint
    private let size: Size

    init(app: AppSummary, size: Size = .regular) {
        self.init(name: app.name, tint: app.tint, size: size)
    }

    init(name: String, tint: AppTint, size: Size = .regular) {
        initial = name.first.map { String($0).uppercased() } ?? "?"
        self.tint = tint
        self.size = size
    }

    var body: some View {
        Text(initial)
            .font(.system(size: size.fontSize, weight: .bold))
            .foregroundStyle(Theme.Color.textOnAccent)
            .frame(width: size.side, height: size.side)
            .background(Theme.Color.tint(tint), in: RoundedRectangle(cornerRadius: size.radius))
            .accessibilityHidden(true)
    }
}
