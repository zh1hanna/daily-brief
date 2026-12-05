import CoreText
import SwiftUI

// A soft scrapbook theme in two colors, tomato red and light blue:
// a light-blue backdrop with a gentle blurred haze, out-of-focus tomatoes,
// grid-paper cards, pale-blue sticky notes, and handwriting.

enum Palette {
    static let sky = Color(red: 0.84, green: 0.90, blue: 0.95)
    /// A lighter blue haze blurred into the backdrop so it isn't flat.
    static let haze = Color(red: 0.93, green: 0.96, blue: 0.99)

    static let tomato = Color(red: 0.91, green: 0.42, blue: 0.36)
    /// Tomato stems only.
    static let leaf = Color(red: 0.24, green: 0.55, blue: 0.33)
    /// Breaks, and blue accents. Deeper than `sky` so it reads on white paper.
    static let blue = Color(red: 0.42, green: 0.60, blue: 0.82)

    static let card = Color(red: 0.995, green: 0.993, blue: 0.988)
    /// Pale blue sticky notes, lighter than the background.
    static let stickyNote = Color(red: 0.90, green: 0.94, blue: 0.99)
    static let noteEdge = Color(red: 0.42, green: 0.60, blue: 0.82).opacity(0.35)
    static let grid = Color(red: 0.78, green: 0.85, blue: 0.93)
    static let ink = Color(red: 0.31, green: 0.27, blue: 0.27)
    static let pencil = Color(red: 0.56, green: 0.52, blue: 0.51)

}

extension Font {
    /// Handwritten font: Gaegu (SIL Open Font License), bundled in /Fonts.
    static func hand(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Gaegu-Bold" : "Gaegu-Regular", size: size)
    }
}

/// Quicksand, for the countdown (bundled in /Fonts).
enum TimerFont: String {
    case timerLight = "Quicksand-Light"
    case timerMedium = "Quicksand-Medium"
}

/// Draws a clock string with every digit in a fixed-width slot. Quicksand's digits
/// have different widths ("1" is much narrower than "0"), so without this the
/// countdown would shuffle sideways every second.
struct FixedDigits: View {
    let text: String
    let font: TimerFont
    let size: CGFloat

    static let digitSlot: CGFloat = 0.6   // in ems; Quicksand's widest digit is 0.59
    static let colonSlot: CGFloat = 0.26

    static func width(of text: String, size: CGFloat) -> CGFloat {
        text.reduce(0) { $0 + ($1 == ":" ? colonSlot : digitSlot) } * size
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, ch in
                Text(String(ch))
                    .font(.custom(font.rawValue, size: size))
                    .frame(width: (ch == ":" ? Self.colonSlot : Self.digitSlot) * size)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

enum FontLoader {
    /// Registers the bundled fonts for this process. Looks in the .app's
    /// Resources/Fonts first, then the package's Fonts folder (for `swift run`).
    static func registerBundledFonts() {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
            URL(fileURLWithPath: #filePath)  // .../Sources/Pomodoro/Theme.swift
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fonts"),
        ].compactMap { $0 }

        for dir in candidates {
            guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            let fonts = files.filter { ["ttf", "otf"].contains($0.pathExtension.lowercased()) }
            guard !fonts.isEmpty else { continue }
            for url in fonts {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
            return
        }
    }
}

extension TimerMode {
    var tabLabel: String {
        switch self {
        case .classic: return "🍅 classic"
        case .tasks: return "✏️ todo"
        }
    }
}

extension SegmentKind {
    var color: Color {
        switch self {
        case .focus, .task: return Palette.tomato
        case .shortBreak, .longBreak: return Palette.blue
        }
    }

    var symbol: String {
        switch self {
        case .focus: return "brain.head.profile"
        case .task: return "pencil"
        case .shortBreak: return "cup.and.saucer.fill"
        case .longBreak: return "figure.walk"
        }
    }
}

// MARK: - Backdrop

struct BlurryBackdrop: View, Equatable {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                Palette.sky
                Circle()
                    .fill(Palette.haze)
                    .frame(width: w * 1.05, height: w * 1.05)
                    .blur(radius: w * 0.17)
                    .position(x: w * 0.5, y: h * 0.42)

                BlurryTomato(size: w * 0.24, stemAngle: -15)
                    .opacity(0.55)
                    .position(x: w * 0.92, y: h * 0.10)
                BlurryTomato(size: w * 0.15, stemAngle: 25)
                    .opacity(0.7)
                    .position(x: w * 0.06, y: h * 0.62)
                BlurryTomato(size: w * 0.11, stemAngle: 40)
                    .opacity(0.6)
                    .position(x: w * 0.90, y: h * 0.86)
            }
        }
        .drawingGroup()
        .ignoresSafeArea()
    }
}

/// An out-of-focus tomato with a little green star on top.
struct BlurryTomato: View {
    var size: CGFloat
    var color: Color = Palette.tomato
    var showsStem = true
    var stemAngle: Double = 0
    /// Where the stem sits, relative to the tomato's size (0,0 = centre).
    var stem = CGPoint(x: 0.04, y: -0.27)
    /// Stem size relative to the tomato (bigger reads better at tiny sizes).
    var stemScale: CGFloat = 0.3

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [color.opacity(0.95), color.opacity(0.7)],
                    center: .center, startRadius: 0, endRadius: size / 2))
                .blur(radius: size * 0.09)
            if showsStem {
                Calyx()
                    .fill(Palette.leaf.opacity(0.9))
                    .frame(width: size * stemScale, height: size * stemScale)
                    .rotationEffect(.degrees(stemAngle))
                    .blur(radius: max(0.4, size * 0.006))
                    .offset(x: size * stem.x, y: size * stem.y)
            }
        }
        .frame(width: size, height: size)
    }
}

/// A tomato sliced in half: red skin, lighter flesh, three jelly-filled seed
/// pockets and a pale core, blurred to match `BlurryTomato`. Used for breaks.
struct SlicedTomato: View {
    var size: CGFloat
    /// Blur relative to size; the menu bar uses a little less so the pockets still show.
    var softness: CGFloat = 0.035
    var stemAngle: Double = 10
    /// Where the stem sits, relative to size (on the rim, like the slice's top edge).
    var stem = CGPoint(x: 0.04, y: -0.4)
    var stemScale: CGFloat = 0.3

    private static let flesh = Color(red: 0.94, green: 0.49, blue: 0.42)
    private static let jelly = Color(red: 0.99, green: 0.76, blue: 0.68)
    private static let core = Color(red: 0.97, green: 0.66, blue: 0.58)
    private static let seed = Color(red: 1.0, green: 0.93, blue: 0.82)

    var body: some View {
        ZStack {
            slice
            Calyx()
                .fill(Palette.leaf.opacity(0.9))
                .frame(width: size * stemScale, height: size * stemScale)
                .rotationEffect(.degrees(stemAngle))
                .blur(radius: max(0.4, size * 0.006))
                .offset(x: size * stem.x, y: size * stem.y)
        }
        .frame(width: size, height: size)
    }

    private var slice: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Palette.tomato.opacity(0.95), Palette.tomato.opacity(0.75)],
                    center: .center, startRadius: 0, endRadius: size / 2))
            Circle()
                .fill(Self.flesh)
                .frame(width: size * 0.8, height: size * 0.8)
            ForEach(0..<3, id: \.self) { i in
                Ellipse()
                    .fill(Self.jelly)
                    .frame(width: size * 0.3, height: size * 0.23)
                    .overlay(
                        HStack(spacing: size * 0.05) {
                            Circle().fill(Self.seed).frame(width: size * 0.05, height: size * 0.05)
                            Circle().fill(Self.seed).frame(width: size * 0.05, height: size * 0.05)
                        }
                    )
                    .offset(y: -size * 0.21)
                    .rotationEffect(.degrees(Double(i) * 120 + 60))  // a wall (not a pocket) under the stem
            }
            Circle()
                .fill(Self.core)
                .frame(width: size * 0.16, height: size * 0.16)
        }
        .frame(width: size, height: size)
        .blur(radius: size * softness)
    }
}

/// Five skinny leaves, like a tomato's calyx.
struct Calyx: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * 0.2
        var p = Path()
        for i in 0..<10 {
            let angle = Double(i) * .pi / 5 - .pi / 2
            let r = i.isMultiple(of: 2) ? outer * (i == 4 ? 0.8 : 1) : inner
            let pt = CGPoint(x: c.x + CGFloat(cos(angle)) * r, y: c.y + CGFloat(sin(angle)) * r)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

// MARK: - Paper

struct GridPaper: View {
    var spacing: CGFloat = 18
    var color: Color = Palette.grid.opacity(0.6)

    var body: some View {
        Canvas { ctx, size in
            var path = Path()
            var x: CGFloat = 0
            while x <= size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += spacing
            }
            var y: CGFloat = 0
            while y <= size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += spacing
            }
            ctx.stroke(path, with: .color(color), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }
}

struct PaperCard: ViewModifier {
    var tilt: Double = 0
    var fill: Color = Palette.card
    var grid = true
    var alignment: Alignment = .leading

    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: alignment)
            .background(
                // Only the paper is tilted, so text and fields stay crisp.
                ZStack {
                    fill
                    if grid { GridPaper() }
                }
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .stroke(fill == Palette.stickyNote ? Palette.noteEdge : .clear, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.10), radius: 8, x: 0, y: 4)
                .rotationEffect(.degrees(tilt))
            )
    }
}

extension View {
    func paperCard(
        tilt: Double = 0,
        fill: Color = Palette.card,
        grid: Bool = true,
        alignment: Alignment = .leading
    ) -> some View {
        modifier(PaperCard(tilt: tilt, fill: fill, grid: grid, alignment: alignment))
    }
}

// MARK: - Small pieces

/// A handwritten heading with a highlighter swipe behind it.
struct HandTitle: View {
    let text: String
    var color: Color = Palette.tomato

    var body: some View {
        Text(text)
            .font(.hand(20, bold: true))
            .foregroundStyle(Palette.ink)
            .background(alignment: .bottom) {
                Capsule()
                    .fill(color.opacity(0.28))
                    .frame(height: 9)
                    .padding(.horizontal, -4)
                    .offset(y: -4)
            }
    }
}

struct DashedUnderline: View {
    var color: Color = Palette.pencil.opacity(0.5)

    var body: some View {
        GeometryReader { g in
            Path { p in
                p.move(to: CGPoint(x: 0, y: 0.5))
                p.addLine(to: CGPoint(x: g.size.width, y: 0.5))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        .frame(height: 1)
        .allowsHitTesting(false)
    }
}

struct TinyButton: View {
    let symbol: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(Palette.card))
                .overlay(Circle().stroke(Palette.ink.opacity(0.25), lineWidth: 1))
                .foregroundStyle(Palette.ink.opacity(isEnabled ? 0.8 : 0.3))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

/// A hand-drawn checkbox.
struct ScrapCheckbox: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Palette.card)
                        .frame(width: 18, height: 18)
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(Palette.ink.opacity(0.55), lineWidth: 1.3)
                        .frame(width: 18, height: 18)
                        .rotationEffect(.degrees(-3))
                    if configuration.isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .heavy))
                            .foregroundStyle(Palette.tomato)
                            .offset(x: 2, y: -2)
                    }
                }
                configuration.label
                    .font(.hand(15))
                    .foregroundStyle(Palette.ink)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A chunky sticker-like pill button with a stitched edge.
struct StickerButtonStyle: ButtonStyle {
    var color: Color = Palette.tomato
    var foreground: Color = .white
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.hand(19, bold: true))
            .foregroundStyle(foreground)
            .padding(.vertical, 10)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(color))
            .overlay(
                Capsule()
                    .inset(by: 4)
                    .stroke(foreground.opacity(0.45), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            )
            .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Capsule())
    }
}

struct RoundPaperButtonStyle: ButtonStyle {
    var size: CGFloat = 44
    var fill: Color = Palette.card
    var foreground: Color = Palette.ink

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.34, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(width: size, height: size)
            .background(Circle().fill(fill))
            .overlay(
                Circle()
                    .inset(by: 4)
                    .stroke(foreground.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            )
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .contentShape(Circle())
    }
}
