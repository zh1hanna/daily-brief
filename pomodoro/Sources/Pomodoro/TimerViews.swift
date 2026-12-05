import AppKit
import SwiftUI

// MARK: - Running

struct RunningView: View {
    @EnvironmentObject var engine: TimerEngine

    var body: some View {
        VStack(spacing: 18) {
            if let seg = engine.current {
                Label(seg.kind.badge, systemImage: seg.kind.symbol)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(seg.kind.color)
                    .padding(.top, 24)

                ZStack {
                    ProgressRing(progress: engine.progress, color: seg.kind.color)
                    VStack(spacing: 6) {
                        Text(formatClock(engine.remaining))
                            .font(.system(size: 58, weight: .light, design: .rounded))
                            .monospacedDigit()
                        Text(seg.title)
                            .font(.title3)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .frame(maxWidth: 190)
                    }
                }
                .frame(width: 250, height: 250)
                .opacity(engine.state == .paused ? 0.65 : 1)

                controls(color: seg.kind.color)

                Text("Plan finishes around \(formatTimeOfDay(Date().addingTimeInterval(engine.planRemaining)))")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                SegmentList()

                Button("End Session", role: .destructive) { engine.stop() }
                    .buttonStyle(.borderless)
                    .padding(.bottom, 16)
            }
        }
        .padding(.horizontal, 24)
    }

    private func controls(color: Color) -> some View {
        HStack(spacing: 28) {
            Button { engine.restartSegment() } label: {
                Image(systemName: "arrow.counterclockwise").font(.title2)
            }
            .help("Restart this block")

            Button { engine.toggle() } label: {
                Image(systemName: engine.state == .running ? "pause.fill" : "play.fill")
                    .font(.title)
                    .frame(width: 64, height: 64)
                    .background(Circle().fill(color))
                    .foregroundStyle(.white)
            }
            .keyboardShortcut(.space, modifiers: [])
            .help(engine.state == .running ? "Pause (Space)" : (engine.currentIsFresh ? "Start (Space)" : "Resume (Space)"))

            Button { engine.skip() } label: {
                Image(systemName: "forward.end.fill").font(.title2)
            }
            .help("Skip to next block")
        }
        .buttonStyle(.plain)
    }
}

struct ProgressRing: View {
    let progress: Double
    let color: Color

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.15), lineWidth: 14)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.25), value: progress)
        }
    }
}

/// The whole plan, with finished blocks checked off and the current one highlighted.
struct SegmentList: View {
    @EnvironmentObject var engine: TimerEngine

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Array(engine.segments.enumerated()), id: \.element.id) { i, seg in
                        row(seg, done: i < engine.index, current: i == engine.index)
                            .id(seg.id)
                    }
                }
                .padding(6)
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
            .onAppear { scroll(proxy) }
            .onChange(of: engine.index) { _ in scroll(proxy) }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        guard let id = engine.current?.id else { return }
        withAnimation { proxy.scrollTo(id, anchor: .center) }
    }

    private func row(_ seg: Segment, done: Bool, current: Bool) -> some View {
        HStack {
            Image(systemName: done ? "checkmark.circle.fill" : seg.kind.symbol)
                .foregroundStyle(done ? Color.secondary : seg.kind.color)
                .frame(width: 20)
            Text(seg.title)
                .strikethrough(done)
                .foregroundStyle(done ? .secondary : .primary)
            Spacer()
            Text(formatDuration(seg.duration))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .font(current ? .body.weight(.semibold) : .body)
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(current ? seg.kind.color.opacity(0.14) : Color.clear)
        )
    }
}

// MARK: - Finished

struct FinishedView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var engine: TimerEngine

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 72))
                .foregroundStyle(Color.tomato)
            Text("All done!").font(.largeTitle.weight(.semibold))
            Text(summary)
                .foregroundStyle(.secondary)
            Spacer()
            HStack {
                Button("Back to Setup") { engine.stop() }
                    .controlSize(.large)
                Button("Run Again") { store.start() }
                    .buttonStyle(.borderedProminent)
                    .tint(.tomato)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.bottom, 28)
        }
        .frame(maxWidth: .infinity)
    }

    private var summary: String {
        let focused = engine.segments.filter { !$0.kind.isBreak }
        let minutes = focused.reduce(0) { $0 + $1.duration }
        let noun = focused.count == 1 ? "block" : "blocks"
        return "\(focused.count) \(noun) · \(formatDuration(minutes)) of focus time"
    }
}

// MARK: - Menu bar

struct MenuBarLabel: View {
    @ObservedObject var engine: TimerEngine

    var body: some View {
        Text(title).monospacedDigit()
    }

    private var title: String {
        guard engine.isActive, let seg = engine.current else { return "🍅" }
        let icon = seg.kind.isBreak ? "☕️" : "🍅"
        let paused = engine.state == .paused ? " ⏸" : ""
        return "\(icon) \(formatClock(engine.remaining))\(paused)"
    }
}

struct MenuBarContent: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject var engine: TimerEngine
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if engine.isActive, let seg = engine.current {
            Text("\(seg.title) — \(formatClock(engine.remaining)) left")
            if let next = engine.next {
                Text("Next: \(next.title)")
            }
            Divider()
            Button(engine.state == .running ? "Pause" : (engine.currentIsFresh ? "Start" : "Resume")) { engine.toggle() }
            Button("Skip to Next") { engine.skip() }
            Button("End Session") { engine.stop() }
        } else {
            Button("Start Classic Pomodoro") { store.start(.classic) }
            Button("Start Task Plan") { store.start(.tasks) }
                .disabled(store.taskPlan.segments().isEmpty)
        }
        Divider()
        Button("Open Pomodoro Window") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Quit Pomodoro") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
