import SwiftUI

/**
 * Fusion design (docs/entscheidungen.md): a light device body with raised keys, a black dot-matrix display and
 * recording paper. Colours are RGBA, light and dark.
 */
enum Palette {
    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { rgba($0.userInterfaceStyle == .dark ? dark : light) })
    }

    private static func rgba(_ v: UInt32) -> UIColor {
        UIColor(red: CGFloat(v >> 24 & 0xFF) / 255, green: CGFloat(v >> 16 & 0xFF) / 255,
                blue: CGFloat(v >> 8 & 0xFF) / 255, alpha: CGFloat(v & 0xFF) / 255)
    }

    private static func fixed(_ v: UInt32) -> Color { Color(uiColor: rgba(v)) }

    // Device body
    static let bodyTop = dynamic(0xF1F2F4FF, 0x232427FF)
    static let bodyBottom = dynamic(0xDFE1E5FF, 0x141517FF)
    static let text = dynamic(0x15161AFF, 0xF3F3F1FF)
    static let muted = dynamic(0x4F5259FF, 0xB3B4B8FF)
    static let warn = dynamic(0x855000FF, 0xFFBD5AFF)
    static let error = dynamic(0xC8152AFF, 0xFF5B62FF)
    static let line = dynamic(0x00000033, 0xFFFFFF30)
    static let rim = dynamic(0xFFFFFF99, 0xFFFFFF20)
    static let hole = dynamic(0x83868DFF, 0x050506FF)
    static let glass = dynamic(0xF4F5F6D9, 0x2B2C2FE0)
    static let selected = dynamic(0xD5D8DCFF, 0x0D0E0FFF)
    static let linked = dynamic(0x17834AFF, 0x33B06CFF)

    // Recess for paper
    static let well = dynamic(0xCFD2D7FF, 0x0D0E0FFF)
    static let wellShade = dynamic(0x00000055, 0x000000FF)
    static let wellEdge = dynamic(0xFFFFFFFF, 0xFFFFFF1C)

    // Keys
    static let keyTop = dynamic(0xFFFFFFFF, 0x3F4044FF)
    static let keyBottom = dynamic(0xECEEF0FF, 0x2C2D30FF)
    static let keySide = dynamic(0xB0B3BAFF, 0x0A0A0BFF)
    static let keyEdge = dynamic(0xFFFFFFFF, 0xFFFFFF30)
    static let keyShadow = dynamic(0x00000055, 0x000000FF)
    static let orange = Color(.displayP3, red: 0.979, green: 0.401, blue: 0.006)
    static let orangeTop = Color(.displayP3, red: 1, green: 0.549, blue: 0.251)
    static let orangeBottom = Color(.displayP3, red: 0.917, green: 0.326, blue: 0.005)
    static let orangeSide = fixed(0x9A3603FF)
    static let orangeEdge = fixed(0xFFFFFF80)
    static let onOrange = fixed(0x2B0F00FF)

    // Paper
    static let paper = dynamic(0xFFFAF8FF, 0x1B1716FF)
    static let gridMinor = dynamic(0xF6DFD9FF, 0x2C2120FF)
    static let gridMajor = dynamic(0xE9B9AEFF, 0x54352FFF)
    static let ink = dynamic(0x1B1A1DFF, 0xF6EFEBFF)
    static let paperMuted = dynamic(0x5D595AFF, 0xB3A9A5FF)
    static let pen = dynamic(0x1F3FBFFF, 0x93A9FFFF)

    // Display and recorder head: the same in light and dark
    static let displayTop = fixed(0x17181AFF)
    static let displayBottom = fixed(0x0A0B0CFF)
    static let displayText = fixed(0xF3F3F1FF)
    static let displayMuted = fixed(0xB3B4B8FF)
    static let displayOff = fixed(0xFFFFFF22)
    static let displaySaved = fixed(0x33B06CFF)
    static let displayWarn = fixed(0xFFBD5AFF)
    static let displayError = fixed(0xFF5B62FF)
    static let headLeft = fixed(0x26272AFF)
    static let headRight = fixed(0x0D0E0FFF)
    static let penIdleTop = fixed(0x8B8E95FF)
    static let penIdleBottom = fixed(0x5D6067FF)
}

/** B612 on paper, Doto for the big digits, both under the SIL Open Font License (Fonts/OFL-*.txt). */
extension Font {
    static func paper(_ size: CGFloat, bold: Bool = false, relativeTo style: Font.TextStyle = .subheadline) -> Font {
        .custom(bold ? "B612-Bold" : "B612-Regular", size: size, relativeTo: style)
    }

    static let dots = Font.custom("Doto-Black", fixedSize: 52)
    static let display = Font.system(.footnote, design: .monospaced).weight(.medium)
}

struct DeviceBody: View {
    var body: some View {
        LinearGradient(colors: [Palette.bodyTop, Palette.bodyBottom], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
    }
}

// MARK: Keys

/**
 * A raised key that goes down when pressed; the orange one is the main action of a screen. It taps lightly as it goes
 * down, unless it is `silent` because its action has a haptic of its own.
 */
struct KeyStyle: ButtonStyle {
    var orange = false
    var radius: CGFloat = 16
    var silent = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var calm

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        let down = configuration.isPressed
        configuration.label
            .foregroundStyle(orange ? Palette.onOrange : Palette.text)
            .background(shape.fill(face))
            .offset(y: down ? 4 : 0)
            .background(shape.fill(orange ? Palette.orangeSide : Palette.keySide).offset(y: 4))
            .background(shape.fill(Palette.keyShadow).padding(4).offset(y: down ? 4 : 9).blur(radius: down ? 2 : 7))
            .compositingGroup() // a disabled key fades as a whole, its side must not show through the face
            .opacity(enabled ? 1 : 0.45)
            .contentShape(shape)
            .animation(calm ? nil : .easeOut(duration: 0.09), value: down)
            .onChange(of: down) { _, pressed in
                if pressed && !silent { Haptics.app.signal(.keyPress) }
            }
    }

    private var face: AnyShapeStyle {
        if orange {
            // 75 % of the way to the farthest corner of the 108 pt key
            let gradient = RadialGradient(colors: [Palette.orangeTop, Palette.orangeBottom],
                                          center: UnitPoint(x: 0.5, y: 0.28), startRadius: 0, endRadius: 71)
            return AnyShapeStyle(gradient.shadow(.inner(color: Palette.orangeEdge, radius: 0, y: 1)))
        }
        let gradient = LinearGradient(colors: [Palette.keyTop, Palette.keyBottom], startPoint: .top, endPoint: .bottom)
        return AnyShapeStyle(gradient.shadow(.inner(color: Palette.keyEdge, radius: 0, y: 1)))
    }
}

/** A small key: strap, back, menu, paging. */
struct SmallKeyLabel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 9) { content }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 15)
            .frame(minWidth: 46, minHeight: 46)
    }
}

/** The round orange key. */
struct MainKeyLabel<Symbol: View>: View {
    let title: String
    @ViewBuilder var symbol: Symbol

    var body: some View {
        VStack(spacing: 5) {
            symbol
            Text(title).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 8)
        .frame(width: 108, height: 108)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/** The wide key next to the round one. */
struct WideKeyLabel<Symbol: View>: View {
    let title: String
    @ViewBuilder var symbol: Symbol

    var body: some View {
        HStack(spacing: 9) {
            symbol
            Text(title).font(.headline).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 84)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/** Number of a marker, drawn as on the paper. */
struct MarkerRing: View {
    let number: Int

    var body: some View {
        Text("\(number)").font(.custom("B612-Bold", fixedSize: 11)).foregroundStyle(Palette.pen)
            .lineLimit(1).minimumScaleFactor(0.6).padding(2)
            .frame(width: 20, height: 20)
            .overlay(Circle().strokeBorder(Palette.pen, lineWidth: 2.5))
    }
}

// MARK: Housing

/** Holes of the loudspeaker; they fill whatever the keys of the top row leave free. */
struct Grille: View {
    var body: some View {
        Canvas { ctx, size in
            let columns = max(1, (size.width / 9).rounded()), step = size.width / columns
            var dots = Path()
            for row in 0..<4 {
                for column in 0..<Int(columns) {
                    dots.addEllipse(in: CGRect(x: (CGFloat(column) + 0.5) * step - 2.5, y: CGFloat(row) * 9 + 2, width: 5, height: 5))
                }
            }
            ctx.fill(dots, with: .color(Palette.hole))
        }
        .frame(height: 36)
        .accessibilityHidden(true)
    }
}

/** Top row of every screen: keys left and right, holes in between. */
struct TopRow<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            leading
            Grille()
            trailing
        }
        .padding(EdgeInsets(top: 6, leading: 16, bottom: 14, trailing: 16))
    }
}

/** The black display: a line of text, big dots, a line of text. */
struct DisplayPanel<Bottom: View>: View {
    let left: String
    var right = ""
    var rightColor = Palette.displayText
    let big: String
    var bigLabel: String?
    @ViewBuilder var bottom: Bottom

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Ends {
                Text(left).foregroundStyle(Palette.displayMuted).accessibilityIdentifier("displayLeft")
            } trailing: {
                Text(right).foregroundStyle(rightColor).accessibilityIdentifier("displayRight")
            }
            .displayLine()
            Text(big).font(.dots).tracking(-2.6).foregroundStyle(Palette.displayText)
                .fixedSize().frame(height: 52)
                .padding(EdgeInsets(top: 6, leading: -2, bottom: 8, trailing: 0))
                .accessibilityLabel(bigLabel ?? big)
                .accessibilityIdentifier("displayBig")
            bottom.displayLine()
        }
        .padding(EdgeInsets(top: 13, leading: 16, bottom: 12, trailing: 16))
        .background {
            let shape = RoundedRectangle(cornerRadius: 20)
            let glass = LinearGradient(stops: [.init(color: Palette.displayTop, location: 0), .init(color: Palette.displayBottom, location: 0.45)],
                                       startPoint: UnitPoint(x: 0.42, y: 0), endPoint: UnitPoint(x: 0.58, y: 1))
            shape.fill(Palette.rim).offset(y: 7)
            RoundedRectangle(cornerRadius: 26).fill(Palette.well).padding(-6)
            shape.fill(glass.shadow(.inner(color: .black, radius: 5, y: 2)))
            shape.strokeBorder(.black, lineWidth: 1)
        }
        .padding(.horizontal, 22)
        .accessibilityElement(children: .contain)
    }
}

private extension View {
    func displayLine() -> some View {
        font(.display).lineLimit(1).minimumScaleFactor(0.7).frame(minHeight: 18)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/** Two texts for the lower line of the display. */
struct DisplayPair: View {
    let left: String
    let right: String

    var body: some View {
        Ends {
            Text(left).foregroundStyle(Palette.displayMuted)
        } trailing: {
            Text(right).foregroundStyle(Palette.displayText).accessibilityIdentifier("displaySummary")
        }
    }
}

/** A line with something at both ends; with very large type below each other, so that nothing is cut off. */
struct Ends<Leading: View, Trailing: View>: View {
    var alignment = VerticalAlignment.firstTextBaseline
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let large = type.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: alignment))
        layout {
            leading
            if !large { Spacer(minLength: 8) }
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/** Recess in the body where paper lies. */
struct Well<S: Shape>: View {
    let shape: S

    var body: some View {
        shape.fill(Palette.wellEdge).offset(y: 1)
        shape.fill(Palette.well.shadow(.inner(color: Palette.wellShade, radius: 3, y: 3)))
    }
}

/** The compartment with torn-off strips; fills the rest of a screen down to the edge. */
struct Tray<Content: View>: View {
    var bottom: CGFloat = 100
    @ViewBuilder var content: Content

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 18, topTrailingRadius: 18)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) { content }
                .padding(.top, 14).padding(.bottom, bottom)
        }
        .scrollIndicators(.hidden)
        .background(Well(shape: shape))
        .clipShape(shape)
        .padding(EdgeInsets(top: 22, leading: 12, bottom: 0, trailing: 12))
        .ignoresSafeArea(edges: .bottom)
    }
}

let notMedical = "Kein Medizinprodukt. Keine Diagnose, kein Ersatz für ärztliche Untersuchung. Bei Beschwerden zum Arzt."

/** Small print on the body: the standing notice, or a hint that matters right now. */
struct Note: View {
    let text: String
    var color = Palette.muted
    var inset: CGFloat = 24

    var body: some View {
        Text(text).font(.footnote).foregroundStyle(color)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, inset)
    }
}

// MARK: Tabs

/** The floating tab bar of the design; drawn here because the system one colours the labels orange, too weak to read. */
struct TabPill: View {
    @Binding var tab: Tab

    var body: some View {
        HStack(spacing: 0) {
            item(.record, "Aufnahme", PulseSymbol())
            item(.list, "Aufzeichnungen", LinesSymbol())
        }
        .padding(4)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Palette.glass, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private func item(_ value: Tab, _ title: String, _ symbol: some Shape) -> some View {
        let on = tab == value
        return Button { tab = value } label: {
            VStack(spacing: 2) {
                symbol.stroke(on ? Palette.orange : Palette.text, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .frame(width: 24, height: 22)
                Text(title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Palette.text)
            }
            .frame(width: 112, height: 52)
            .background(on ? Palette.selected : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(value == .record ? "tab.record" : "tab.list")
    }
}

private struct PulseSymbol: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in p.addLines([(2, 12), (7, 12), (10, 3), (14, 19), (17, 12), (22, 12)].map { CGPoint(x: $0.0, y: $0.1) }) }
    }
}

private struct LinesSymbol: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            for y in [5.0, 11, 17] { p.move(to: CGPoint(x: 3, y: y)); p.addLine(to: CGPoint(x: 21, y: y)) }
        }
    }
}

// MARK: Dates

extension Date {
    /** `22.12.2026 · 18:05` */
    var full: String { format("d.M.yyyy · HH:mm") }

    /** `Heute · 07:52`, `22.12. · 18:05`; with the year once it is over. */
    var short: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return "Heute · " + format("HH:mm") }
        return format(calendar.isDate(self, equalTo: .now, toGranularity: .year) ? "d.M. · HH:mm" : "d.M.yyyy · HH:mm")
    }

    /** `24.12.2026` */
    var day: String { format("d.M.yyyy") }

    /** `heute 11:20`, `gestern 19:12`, `22.12. 18:05` */
    var moment: String {
        if Calendar.current.isDateInYesterday(self) { return "gestern " + format("HH:mm") }
        return short.replacingOccurrences(of: " · ", with: " ").replacingOccurrences(of: "Heute", with: "heute")
    }

    private func format(_ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = pattern
        return f.string(from: self)
    }
}
