import AppKit
import Combine
import SwiftUI

/// Reopens the main window from outside SwiftUI's scene tree (the menu bar panel).
enum MainWindow {
    /// Set by ContentView the first time the window appears.
    static var openAction: (() -> Void)?

    static func show() {
        if let openAction {
            openAction()
        } else {
            NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// The menu bar item: a little tomato (blue dot on breaks) and the countdown in Quicksand.
/// Clicking it opens a themed panel instead of a plain system menu.
///
/// A standard menu bar item only shows system-font text, so this one hosts a SwiftUI
/// view inside the status bar button. The view inherits the menu bar's appearance,
/// so `.primary` text is black on a light menu bar and white on a dark one.
final class StatusBarController: NSObject {
    private let store: AppStore
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()

    private static let digitSize: CGFloat = 13.5
    private static let iconWidth: CGFloat = 14
    private static let gap: CGFloat = 5
    private static let sidePadding: CGFloat = 7

    init(store: AppStore) {
        self.store = store
        super.init()

        if let button = statusItem.button {
            let label = PassthroughHostingView(rootView: StatusItemLabel(engine: store.engine))
            label.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                label.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                label.topAnchor.constraint(equalTo: button.topAnchor),
                label.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            ])
            button.target = self
            button.action = #selector(togglePanel(_:))
            button.setAccessibilityTitle("Pomodoro")
        }

        popover.behavior = .transient
        popover.animates = true
        popover.appearance = NSAppearance(named: .aqua)
        let panel = NSHostingController(
            rootView: MenuPanel(close: { [weak self] in self?.popover.performClose(nil) })
                .environmentObject(store)
                .environmentObject(store.engine)
                .environmentObject(store.stats)
        )
        panel.sizingOptions = [.preferredContentSize]  // popover follows the panel's height
        popover.contentViewController = panel

        // @Published emits the new values before the properties change, so use the emitted values.
        store.engine.$remaining
            .combineLatest(store.engine.$state)
            .receive(on: RunLoop.main)
            .sink { [weak self] remaining, state in
                self?.resize(active: state == .running || state == .paused, remaining: remaining)
            }
            .store(in: &cancellables)
    }

    /// Fixed width per clock length, so the item never jiggles the icons beside it.
    private func resize(active: Bool, remaining: TimeInterval) {
        var width = Self.iconWidth + Self.sidePadding * 2
        if active {
            width += Self.gap + FixedDigits.width(of: formatClock(remaining), size: Self.digitSize)
        }
        if abs(statusItem.length - width) > 0.5 { statusItem.length = width }
    }

    @objc private func togglePanel(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}

/// Lets clicks fall through to the status bar button underneath.
final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct StatusItemLabel: View {
    @ObservedObject var engine: TimerEngine

    var body: some View {
        HStack(spacing: 5) {
            StatusDot(isBreak: engine.isActive && (engine.current?.kind.isBreak ?? false))
            if engine.isActive {
                FixedDigits(text: formatClock(engine.remaining), font: .timerMedium, size: 13.5)
                    .opacity(engine.state == .paused ? 0.45 : 1)
            }
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 14pt ombre tomato for focus and tasks; an ombre blue dot for breaks.
struct StatusDot: View {
    let isBreak: Bool

    /// Light highlight near the top-left, deepening to the base color, then fading at the
    /// edge so it looks soft like the blurry tomatoes in the window.
    private var ombre: RadialGradient {
        let base = isBreak ? Palette.blue : Palette.tomato
        let highlight = isBreak ? Color(red: 0.80, green: 0.88, blue: 0.97) : Color(red: 0.99, green: 0.74, blue: 0.68)
        let deep = isBreak ? Color(red: 0.30, green: 0.48, blue: 0.74) : Color(red: 0.80, green: 0.30, blue: 0.26)
        return RadialGradient(
            stops: [
                .init(color: highlight, location: 0),
                .init(color: base, location: 0.45),
                .init(color: deep.opacity(0.9), location: 0.8),
                .init(color: deep.opacity(0.35), location: 1),
            ],
            center: UnitPoint(x: 0.35, y: 0.32), startRadius: 0, endRadius: 7.5)
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(ombre)
                .frame(width: 12, height: 12)
                .blur(radius: 0.35)
                .offset(y: 1)
            if !isBreak {
                Calyx()
                    .fill(Palette.leaf)
                    .frame(width: 6.5, height: 6.5)
                    .offset(x: 0.5, y: -4)
            }
        }
        .frame(width: 14, height: 16)
    }
}

// MARK: - Panel

struct MenuPanel: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var engine: TimerEngine
    @EnvironmentObject var stats: StatsStore
    let close: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            if engine.isActive, let seg = engine.current {
                running(seg)
            } else {
                idle
            }
            DashedUnderline()
            footer
        }
        .padding(18)
        .frame(width: 300)
        .background(BlurryBackdrop().equatable())
        .foregroundStyle(Palette.ink)
        .preferredColorScheme(.light)
    }

    private func running(_ seg: Segment) -> some View {
        VStack(spacing: 12) {
            HStack {
                KindTag(kind: seg.kind)
                Spacer()
                Text("\(engine.index + 1) of \(engine.segments.count)")
                    .font(.hand(14))
                    .foregroundStyle(Palette.pencil)
            }

            ZStack {
                BlurryTomato(size: 112, color: seg.kind.color, showsStem: !seg.kind.isBreak,
                             stemAngle: 12, stem: CGPoint(x: 0.05, y: -0.4))
                    .opacity(0.5)
                ProgressRing(progress: engine.progress, color: seg.kind.color, lineWidth: 7)
                    .frame(width: 146, height: 146)
                VStack(spacing: 0) {
                    FixedDigits(text: formatClock(engine.remaining), font: .timerLight, size: 36)
                    Text(seg.title)
                        .font(.hand(15))
                        .lineLimit(1)
                        .frame(maxWidth: 104)
                }
            }
            .frame(width: 152, height: 152)
            .opacity(engine.state == .paused ? 0.7 : 1)

            HStack(spacing: 20) {
                Button { engine.restartSegment() } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(RoundPaperButtonStyle(size: 36))
                    .help("Restart this block")
                Button { engine.toggle() } label: {
                    Image(systemName: engine.state == .running ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .bold))
                }
                .buttonStyle(RoundPaperButtonStyle(size: 52, fill: seg.kind.color, foreground: .white))
                .keyboardShortcut(.space, modifiers: [])
                Button { engine.skip() } label: {
                    Image(systemName: seg.kind == .task ? "checkmark" : "forward.end.fill")
                }
                .buttonStyle(RoundPaperButtonStyle(size: 36))
                .help(seg.kind == .task ? "Mark done and move on" : "Skip to next block")
            }

            Text(engine.next.map { "up next: \($0.title.lowercased()) · \(formatDuration($0.duration))" } ?? "last one, almost there!")
                .font(.hand(14))
                .foregroundStyle(Palette.pencil)
        }
    }

    private var idle: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                BlurryTomato(size: 38, stemAngle: 15)
                VStack(alignment: .leading, spacing: 0) {
                    Text("ready when you are").font(.hand(18, bold: true))
                    Text("pick a mode to begin").font(.hand(14)).foregroundStyle(Palette.pencil)
                }
                Spacer()
            }
            Button { store.start(.classic) } label: {
                Label("begin classic", systemImage: "play.fill")
            }
            .buttonStyle(StickerButtonStyle())
            Button { store.start(.tasks) } label: {
                Label("begin todo", systemImage: "checklist")
            }
            .buttonStyle(StickerButtonStyle(color: Palette.card, foreground: Palette.ink))
            .disabled(store.taskPlan.segments().isEmpty)
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Text("today · \(formatDuration(stats.today.focusSeconds)) studied · \(stats.today.blocksDone) done")
                .font(.hand(14))
            HStack {
                footerButton("open window") { close(); MainWindow.show() }
                Spacer()
                footerButton("study log") {
                    close()
                    store.showingStats = true
                    MainWindow.show()
                }
                Spacer()
                footerButton("quit") { NSApp.terminate(nil) }
            }
        }
    }

    private func footerButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).underline() }
            .buttonStyle(.plain)
            .font(.hand(14))
            .foregroundStyle(Palette.pencil)
    }
}
