import SwiftUI
import InventoryCore

// The look: full of colour, tight, a large icon on everything. Every app keeps ONE colour (from `AppCatalog`),
// every part of this app has its own colour for its headings, buttons and marks. No teal. No grey main buttons.

extension Color {
    /// "E8604C" → colour.
    init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

enum Theme {
    // The parts of the app, each with its own colour. No teal anywhere.
    static let inventory = Color(hex: "534AB7")   // violet: Inventory, the first tab (0.3)
    static let rooms = Color(hex: "185FA5")       // blue: Rooms
    static let lookAfter = Color(hex: "BA7517")   // amber: Look after
    static let papers = Color(hex: "BA7517")      // amber: Papers live under Look after since 0.3
    static let settings = Color(hex: "5F5E5A")    // grey: Settings headings and marks only
    static let settingsMain = Color(hex: "3C3489")// indigo: Settings' main buttons (a main button is never grey)
    static let scan = Color(hex: "D85A30")        // coral: Scan and the room walk
    static let money = Color(hex: "2E8B57")       // green: values in kronor
    // Signal colours, each with ONE meaning.
    static let late = Color(hex: "C62F2F")        // red: overdue / ended
    static let soon = Color(hex: "C9A100")        // yellow: within 30 days (not the amber of Look after)
    static let done = Color(hex: "3C3489")        // indigo: claim-ready / done (green is only money)
    static let gone = Color(hex: "6F6480")        // grey-purple: gone
    static let lent = Color(hex: "7A5C3E")        // brown: lent out
    static let other = Color(hex: "5F5E5A")       // grey: "not the same" (look-alikes)
    static let warn = Color(hex: "B5307A")        // magenta: something went wrong (not "overdue")

    /// Each kind of thing has its own colour for its large sign (0.3). No teal.
    static func kind(_ k: String) -> Color {
        switch k {
        case "Electronics": Color(hex: "185FA5"); case "Appliances": Color(hex: "3B6D11"); case "Furniture": Color(hex: "854F0B")
        case "Kitchen": Color(hex: "D85A30"); case "Tools": Color(hex: "5F5E5A"); case "Sport": Color(hex: "C62F2F")
        case "Clothes": Color(hex: "993556"); case "Books and media": Color(hex: "534AB7"); case "Decor": Color(hex: "D4537E")
        case "Garden": Color(hex: "639922"); case "Vehicle": Color(hex: "0C447C"); case "Jewellery": Color(hex: "BA7517")
        default: Color(hex: "7F77DD")
        }
    }

    // Tight spacing everywhere.
    static let edge: CGFloat = 8
    static let gap: CGFloat = 6
    static let corner: CGFloat = 14

    static func page(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: "15131A") : Color(hex: "FBF6EC") }
    static func card(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: "221F2A") : .white }
    /// A card washed in a colour: a light tint by day, a deeper one at night.
    static func wash(_ c: Color, _ scheme: ColorScheme) -> Color { c.opacity(scheme == .dark ? 0.30 : 0.16) }
    /// Words in a colour on the page: brighter at night so they stay readable.
    static func ink(_ c: Color, _ scheme: ColorScheme) -> Color { scheme == .dark ? c.mix(with: .white, by: 0.45) : c }
    /// The colour for buttons and links (Cancel, Save, pickers): itself by day, 45 % lighter at night so it reads on dark.
    static func tint(_ c: Color) -> Color {
        let base = UIColor(c)
        return Color(UIColor { t in
            guard t.userInterfaceStyle == .dark else { return base }
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            base.getRed(&r, green: &g, blue: &b, alpha: &a)
            return UIColor(red: r + (1 - r) * 0.45, green: g + (1 - g) * 0.45, blue: b + (1 - b) * 0.45, alpha: a)
        })
    }
}

/// "iPad" on an iPad, "iPhone" on an iPhone — for every sentence that names the thing in the hand.
enum Device {
    @MainActor static var name: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
}

/// A large symbol in a full-colour rounded square — the start of every row and field.
struct IconBadge: View {
    var symbol: String
    var colour: Color
    var size: CGFloat = 36
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(colour, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The main button: always full colour, full width.
struct MainButtonStyle: ButtonStyle {
    var colour: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(colour.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

/// A small heading in the part's colour.
struct PartHeading: View {
    var text: String
    var colour: Color
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Text(text).font(.subheadline.weight(.bold)).foregroundStyle(Theme.ink(colour, scheme))
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
    }
}

