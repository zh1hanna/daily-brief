import AppKit
import SwiftUI

// MARK: - Running

struct RunningView: View {
    @EnvironmentObject var engine: TimerEngine

    var body: some View {
        VStack(spacing: 14) {
            if let seg = engine.current {
                HStack {
                    KindTag(kind: seg.kind)
                    Spacer()
                    TodayChip()
                }
                .padding(.top, 34)

                TimerFace(segment: seg)

                controls(for: seg)

                Text("wrapping up around \(formatTimeOfDay(Date().addingTimeInterval(engine.planRemaining)).lowercased())")
                    .font(.hand(15))
                    .foregroundStyle(Palette.pencil)

                VStack(alignment: .leading, spacing: 8) {
                    HandTitle(text: "todo", color: Palette.blue)
                    SegmentList()
                }
                .paperCard(tilt: 0.6)
                .frame(maxHeight: .infinity)

                Button { engine.stop() } label: {
                    Text("end session").underline()
                }
                .buttonStyle(.plain)
                .font(.hand(14))
                .foregroundStyle(Palette.pencil)
                .padding(.bottom, 14)
            }
        }
        .padding(.horizontal, 26)
    }

    private func controls(for seg: Segment) -> some View {
        HStack(spacing: 26) {
            Button { engine.restartSegment() } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(RoundPaperButtonStyle(size: 44))
            .help("Restart this block")

            Button { engine.toggle() } label: {
                Image(systemName: engine.state == .running ? "pause.fill" : "play.fill")
                    .font(.system(size: 24, weight: .bold))
            }
            .buttonStyle(RoundPaperButtonStyle(size: 70, fill: seg.kind.color, foreground: .white))
            .keyboardShortcut(.space, modifiers: [])
            .help(engine.state == .running ? "Pause (Space)" : (engine.currentIsFresh ? "Start (Space)" : "Resume (Space)"))

            Button { engine.skip() } label: {
                Image(systemName: seg.kind == .task ? "checkmark" : "forward.end.fill")
            }
            .buttonStyle(RoundPaperButtonStyle(size: 44))
            .help(seg.kind == .task ? "Mark done and move on" : "Skip to next block")
        }
    }
}

struct KindTag: View {
    let kind: SegmentKind

    var body: some View {
        Label(kind.badge.lowercased(), systemImage: kind.symbol)
            .font(.hand(15, bold: true))
            .foregroundStyle(kind.color)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Capsule().fill(Palette.card.opacity(0.85)))
            .overlay(Capsule().stroke(kind.color.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .rotationEffect(.degrees(-2))
    }
}

private struct TimerFace: View {
    @EnvironmentObject var engine: TimerEngine
    let segment: Segment

    var body: some View {
        ZStack {
            BlurryTomato(
                size: 190,
                color: segment.kind.color,
                showsStem: !segment.kind.isBreak,
                stemAngle: 12,
                stem: CGPoint(x: 0.05, y: -0.4)
            )
            .opacity(0.5)

            ProgressRing(progress: engine.progress, color: segment.kind.color)
                .frame(width: 250, height: 250)

            VStack(spacing: 2) {
                FixedDigits(text: formatClock(engine.remaining), font: .timerLight, size: 56)
                    .foregroundStyle(Palette.ink)
                Text(segment.title)
                    .font(.hand(18))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(maxWidth: 170)
            }
        }
        .frame(width: 260, height: 260)
        .opacity(engine.state == .paused ? 0.7 : 1)
    }
}

/// A stitched track with a soft progress stroke.
struct ProgressRing: View {
    let progress: Double
    let color: Color
    var lineWidth: CGFloat = 10

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [4, 5]))
            Circle()
                .trim(from: 0, to: progress)
                .stroke(color.opacity(0.85), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.25), value: progress)
        }
    }
}

/// The whole plan, finished blocks crossed off and the current one highlighted.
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
            }
            .scrollIndicators(.hidden)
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
            Image(systemName: done ? "checkmark" : seg.kind.symbol)
                .font(.system(size: 12, weight: done ? .heavy : .regular))
                .foregroundStyle(done ? Palette.tomato : seg.kind.color)
                .frame(width: 20)
            Text(seg.title)
                .strikethrough(done, color: Palette.pencil)
                .foregroundStyle(done ? Palette.pencil : Palette.ink)
            Spacer()
            Text(formatDuration(seg.duration))
                .foregroundStyle(Palette.pencil)
        }
        .font(.hand(15, bold: current))
        .padding(.vertical, 3)
        .padding(.horizontal, 8)
        .background(
            Capsule()
                .fill(current ? seg.kind.color.opacity(0.22) : Color.clear)
        )
    }
}

// MARK: - Finished

struct FinishedView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var engine: TimerEngine

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                BlurryTomato(size: 120, stemAngle: 10).offset(x: -40, y: 10)
                BlurryTomato(size: 78, stemAngle: -30).offset(x: 58, y: -28).opacity(0.85)
                BlurryTomato(size: 48, stemAngle: 50).offset(x: 46, y: 52).opacity(0.75)
            }
            .frame(height: 180)

            VStack(spacing: 6) {
                Text("all done!").font(.hand(40, bold: true))
                Text(summary)
                    .font(.hand(16))
                    .foregroundStyle(Palette.pencil)
                    .multilineTextAlignment(.center)
            }
            .paperCard(tilt: -1.2, alignment: .center)
            .padding(.horizontal, 56)

            Spacer()

            HStack(spacing: 14) {
                Button("back to setup") { engine.stop() }
                    .buttonStyle(StickerButtonStyle(color: Palette.card, foreground: Palette.ink))
                Button("run it again") { store.start() }
                    .buttonStyle(StickerButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 28)
        }
        .frame(maxWidth: .infinity)
    }

    private var summary: String {
        let today = store.stats.today
        return "you've studied \(formatDuration(today.focusSeconds)) today\nand finished \(today.blocksDone) \(today.blocksDone == 1 ? "block" : "blocks")"
    }
}
