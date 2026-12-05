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

/// The menu bar item: a little tomato (sliced open on breaks) and the countdown in Quicksand.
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
    private static let iconWidth: CGFloat = 16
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

/// The same soft, blurry tomato as in the window, shrunk to menu bar size.
/// During breaks it's a sliced-open tomato instead.
struct StatusDot: View {
    let isBreak: Bool

    var body: some View {
        Group {
            if isBreak {
                SlicedTomato(size: 15, softness: 0.055, stem: CGPoint(x: 0.04, y: -0.36), stemScale: 0.44)
            } else {
                BlurryTomato(
                    size: 15,
                    color: Palette.tomato,
                    stemAngle: 10,
                    stem: CGPoint(x: 0.04, y: -0.3),
                    stemScale: 0.44
                )
            }
        }
        .frame(width: 16, height: 18)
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
            KindTag(kind: seg.kind)

            ZStack {
                if seg.kind.isBreak {
                    SlicedTomato(size: 112).opacity(0.6)
                } else {
                    BlurryTomato(size: 112, color: seg.kind.color, stemAngle: 12, stem: CGPoint(x: 0.05, y: -0.4))
                        .opacity(0.5)
                }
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
                .help(engine.state == .running ? "Pause (Space)" : "Start (Space)")
                Button { engine.skip() } label: {
                    Image(systemName: seg.kind == .task ? "checkmark" : "forward.end.fill")
                }
                .buttonStyle(RoundPaperButtonStyle(size: 36))
                .help(seg.kind == .task ? "Done, next task" : "Skip to next")
            }

            if let next = engine.next {
                HStack(spacing: 5) {
                    Text("next")
                    Image(systemName: next.kind.symbol).foregroundStyle(next.kind.color)
                    Text(formatDuration(next.duration))
                }
                .font(.hand(14))
                .foregroundStyle(Palette.pencil)
                .help("Up next: \(next.title)")
            }
        }
    }

    private var idle: some View {
        VStack(spacing: 14) {
            BlurryTomato(size: 64, stemAngle: 15)
                .padding(.top, 4)
            HStack(spacing: 10) {
                Button { store.start(.classic) } label: { Label("classic", systemImage: "play.fill") }
                    .buttonStyle(StickerButtonStyle())
                    .help("Start a classic pomodoro session")
                Button { store.start(.tasks) } label: { Label("todo", systemImage: "play.fill") }
                    .buttonStyle(StickerButtonStyle(color: Palette.card, foreground: Palette.ink))
                    .disabled(store.taskPlan.segments().isEmpty)
                    .help("Start your todo list")
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Label(formatDuration(stats.today.focusSeconds), systemImage: "book.closed.fill")
                .font(.hand(15, bold: true))
                .help("Studied today")
            Spacer()
            footerButton("macwindow", help: "Open window") { close(); MainWindow.show() }
            footerButton("chart.bar.fill", help: "Study log") {
                close()
                store.showingStats = true
                MainWindow.show()
            }
            footerButton("power", help: "Quit") { NSApp.terminate(nil) }
        }
    }

    private func footerButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(RoundPaperButtonStyle(size: 30))
            .help(help)
    }
}
