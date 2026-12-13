import SwiftUI
import CoreText

/// The web palette, carried across so the app and the site read as one product.
///
/// Light throughout. The app deliberately does not follow the system dark mode:
/// partner photography is colour-graded for a paper background, and a dark
/// variant would need a second grade nobody is going to maintain.
enum Theme {
    static let paper = Color(red: 1.000, green: 1.000, blue: 1.000)
    static let paperSoft = Color(red: 0.961, green: 0.969, blue: 0.973)
    static let paperTint = Color(red: 0.933, green: 0.949, blue: 0.957)
    static let panel = Color(red: 1.000, green: 1.000, blue: 1.000)

    static let ink = Color(red: 0.090, green: 0.114, blue: 0.141)
    static let inkSoft = Color(red: 0.165, green: 0.196, blue: 0.231)
    static let inkFaint = Color(red: 0.271, green: 0.306, blue: 0.345)

    static let aqua = Color(red: 0.180, green: 0.612, blue: 0.659)
    static let aquaSoft = Color(red: 0.310, green: 0.702, blue: 0.749)
    static let aquaTint = Color(red: 0.902, green: 0.953, blue: 0.961)

    static let line = Color(red: 0.886, green: 0.910, blue: 0.918)

    /// Text and icons sitting *on* an aqua fill.
    static let onAccent = Color.white

    static let display = "Cormorant Garamond"

    /// Headings, deep petrol like the headings of TheONE Business Information.
    static let heading = Color(red: 0.051, green: 0.247, blue: 0.271)

    /// Text that used to be aqua (labels, prices, links): deep petrol, so it
    /// reads as well as the rest. Aqua stays for symbols, fills and lines.
    /// Champagne gold, only in TheONE MARKETPLACE: fine lines, small labels,
    /// prices. The rest of the app stays without gold.
    static let gold = Color(red: 0.659, green: 0.529, blue: 0.290)
    static let goldLine = Color(red: 0.788, green: 0.671, blue: 0.431)
    static let goldTint = Color(red: 0.969, green: 0.953, blue: 0.918)

    /// The website's petrol button gradient (#2e8f99 to #1a626b) and its shadow (#004444).
    static let petrolLight = Color(red: 0.180, green: 0.561, blue: 0.600)
    static let petrolDeep = Color(red: 0.102, green: 0.384, blue: 0.420)
    static let petrolShadow = Color(red: 0.0, green: 0.267, blue: 0.267)

    static let accentText = Color(red: 0.039, green: 0.208, blue: 0.231)
}

/// TheONE's typeface, Inter, as in TheONE Business Information: one face
/// for everything, headings and text alike. Scripts it lacks (Arabic,
/// Chinese) fall back to the system's own.
extension Font {
    /// A heading: Inter for display sizes, regular, deep petrol in use.
    static func theoneHeading(_ size: CGFloat, medium: Bool = false) -> Font {
        .custom(medium ? "TheONEInter-Medium" : "TheONEInter-Regular", size: size)
    }

    /// Any other text: Inter cut for reading sizes, in the weight asked for.
    static func theone(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let face: String
        switch weight {
        case .ultraLight, .thin, .light: face = "Light"
        case .medium: face = "Medium"
        case .semibold: face = "SemiBold"
        case .bold, .heavy, .black: face = "Bold"
        default: face = "Regular"
        }
        return .custom("TheONEInterText-\(face)", size: size)
    }
}

/// Makes the bundled fonts known to the app, once, at launch.
enum TheONEFonts {
    static func register() {
        let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        let nested = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? []
        for url in urls + nested {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

extension View {
    /// The card used throughout the app. On paper the separation comes from a
    /// hairline and a shadow rather than a translucent fill.
    func glassCard(padding: CGFloat = 18) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.panel)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Theme.line, lineWidth: 1)
                    )
                    .shadow(color: Theme.ink.opacity(0.05), radius: 12, y: 4)
            )
    }

    /// The website's ground: pale petrol with light ribbons sweeping across.
    /// Every screen uses it, so the whole app reads as one material.
    func paperBackground() -> some View {
        background(HomeBackground())
    }
}

/// The website's petrol button: a petrol gradient running top to bottom with softly
/// squared corners and a deep shadow, so it reads as business, not as an app pill.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.theone(16, weight: .semibold))
            .foregroundStyle(Theme.onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Theme.petrolLight, Theme.petrolDeep],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: Theme.petrolShadow.opacity(0.45), radius: 12, y: 8)
            )
            .opacity(configuration.isPressed ? 0.88 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// The quieter action next to a petrol button: white with a petrol outline and
/// petrol type, the same shape as the primary.
struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.theone(15, weight: .semibold))
            .foregroundStyle(Theme.petrolDeep)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(configuration.isPressed ? Theme.aquaTint : Theme.paper)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Theme.petrolDeep.opacity(0.55), lineWidth: 1.2)
                    )
            )
    }
}

/// The "TheONE" lettering, cut from the logo artwork itself.
///
/// Never re-set in a font: the owner wants the name to look exactly like the
/// logo everywhere. As an image it also reads left to right in Arabic, where
/// two text pieces side by side would swap into "ONEThe".
struct Wordmark: View {
    /// Roughly the cap height of the text it replaces.
    var size: CGFloat = 22

    var body: some View {
        Image("WordmarkTheONE")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(height: size * 1.05)
            .accessibilityLabel(Text(verbatim: "TheONE"))
    }
}

/// The app icon's mark: the white O on its teal square.
struct BrandMark: View {
    var size: CGFloat = 30

    var body: some View {
        Image("BrandMark")
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityLabel("TheONE")
    }
}


extension View {
    /// Puts the mark in the middle of the navigation bar. A large title, where
    /// a screen has one, still sits underneath.
    func brandedNavigationBar() -> some View {
        toolbar {
            ToolbarItem(placement: .principal) {
                // Near the most a 44pt bar holds without crowding its edges.
                BrandMark(size: 38)
            }
        }
    }
}

/// The petrol button surface on its own, for buttons that size themselves.
struct PetrolFill: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Theme.petrolLight, Theme.petrolDeep],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .shadow(color: Theme.petrolShadow.opacity(0.4), radius: 10, y: 6)
    }
}

/// The scans' ground while the photo is taken and read (owner, 2026-12-13):
/// deep, rich petrol with large white molecules. White and light petrol were
/// tried and set aside.
struct MoleculeBackground: View {
    /// Molecules in a 260 × 540 frame, stretched to the screen: atoms
    /// (x, y, radius) and the bonds between them by index.
    private static let molecules: [(atoms: [(CGFloat, CGFloat, CGFloat)], bonds: [(Int, Int)])] = [
        ([(30, 40, 7), (58, 26, 5), (80, 48, 8), (62, 74, 5), (34, 70, 4)], [(0, 1), (1, 2), (2, 3), (3, 4), (4, 0)]),
        ([(200, 70, 9), (228, 92, 5), (214, 124, 6), (182, 104, 4), (246, 64, 4)], [(0, 1), (1, 2), (2, 3), (3, 0), (1, 4)]),
        ([(18, 230, 5), (44, 252, 8), (36, 286, 5), (72, 240, 4)], [(0, 1), (1, 2), (1, 3)]),
        ([(222, 300, 6), (246, 326, 9), (226, 356, 5), (198, 340, 4), (252, 372, 4)], [(0, 1), (1, 2), (2, 3), (3, 0), (2, 4)]),
        ([(56, 430, 8), (86, 450, 5), (80, 486, 7), (46, 494, 4), (24, 462, 5), (112, 430, 4)], [(0, 1), (1, 2), (2, 3), (3, 4), (4, 0), (1, 5)]),
        ([(190, 470, 5), (214, 492, 7), (240, 476, 4), (206, 522, 5)], [(0, 1), (1, 2), (1, 3)]),
        ([(130, 170, 4), (150, 186, 6), (140, 210, 4)], [(0, 1), (1, 2)]),
    ]

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.047, green: 0.243, blue: 0.267),
                    Color(red: 0.067, green: 0.306, blue: 0.333),
                    Color(red: 0.031, green: 0.196, blue: 0.216),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            Canvas { context, size in
                let sx = size.width / 260, sy = size.height / 540
                let s = min(sx, sy)
                // Large molecules (owner, 2026-12-13: they were far too small):
                // each spread from its centre and every atom drawn bigger.
                let spread: CGFloat = 1.9, grow: CGFloat = 2.3
                for molecule in Self.molecules {
                    let cx = molecule.atoms.map(\.0).reduce(0, +) / CGFloat(molecule.atoms.count)
                    let cy = molecule.atoms.map(\.1).reduce(0, +) / CGFloat(molecule.atoms.count)
                    let points = molecule.atoms.map {
                        CGPoint(x: (cx + ($0.0 - cx) * spread) * sx, y: (cy + ($0.1 - cy) * spread) * sy)
                    }
                    for (a, b) in molecule.bonds {
                        var bond = Path()
                        bond.move(to: points[a])
                        bond.addLine(to: points[b])
                        context.stroke(bond, with: .color(.white.opacity(0.18)), lineWidth: 2.6 * s)
                    }
                    for (index, atom) in molecule.atoms.enumerated() {
                        let r = atom.2 * grow * s
                        let rect = CGRect(x: points[index].x - r, y: points[index].y - r, width: 2 * r, height: 2 * r)
                        context.fill(
                            Path(ellipseIn: rect),
                            with: .radialGradient(
                                Gradient(colors: [.white.opacity(0.45), Theme.aqua.opacity(0.18)]),
                                center: CGPoint(x: rect.minX + r * 0.7, y: rect.minY + r * 0.6),
                                startRadius: 0,
                                endRadius: r * 1.3
                            )
                        )
                        context.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.3)), lineWidth: 1.2 * s)
                    }
                }
            }
        }
        .ignoresSafeArea()
    }
}

/// The box that tells the member how to take the photo: light aqua with dark
/// petrol text, so it stands out on the deep petrol scan ground (owner,
/// 2026-12-13: a colour other than white).
struct ScanHintBox<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.aquaTint)
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.aqua.opacity(0.6), lineWidth: 1.2))
                    .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
            )
    }
}
