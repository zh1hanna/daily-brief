import AppKit
import Combine
import SwiftUI

// MARK: - Data

struct DayStats: Codable, Equatable {
    /// Seconds spent in focus sessions and tasks (breaks don't count).
    var focusSeconds: TimeInterval = 0
    /// Classic focus sessions that ran to the end.
    var pomodorosDone = 0
    /// Names of tasks finished (ran out, or marked done early).
    var tasksDone: [String] = []

    var blocksDone: Int { pomodorosDone + tasksDone.count }
}

/// Per-day study log, saved in UserDefaults keyed by "yyyy-MM-dd" (local time).
final class StatsStore: ObservableObject {
    @Published private(set) var days: [String: DayStats]

    private static let storageKey = "dailyStats"
    private var lastSave = Date.distantPast
    private var terminateObserver: NSObjectProtocol?

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([String: DayStats].self, from: data) {
            days = saved
        } else {
            days = [:]
        }
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.save() }
    }

    // MARK: Reading

    var today: DayStats { stats(for: Date()) }

    func stats(for date: Date) -> DayStats {
        days[Self.key(for: date)] ?? DayStats()
    }

    /// The last seven days, oldest first, ending today.
    var lastSevenDays: [DayEntry] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        return (0..<7).reversed().compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: start) else { return nil }
            return DayEntry(date: date, stats: stats(for: date))
        }
    }

    /// Consecutive days with at least a minute studied. Today counts once you start;
    /// until then the streak runs through yesterday.
    var streak: Int {
        let cal = Calendar.current
        var day = Date()
        if stats(for: day).focusSeconds < 60 {
            guard let yesterday = cal.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while stats(for: day).focusSeconds >= 60 {
            count += 1
            guard let previous = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    // MARK: Writing

    func addStudyTime(_ seconds: TimeInterval) {
        days[Self.key(for: Date()), default: DayStats()].focusSeconds += seconds
        // Ticks arrive several times a second; write to disk at most every 15s.
        if Date().timeIntervalSince(lastSave) > 15 { save() }
    }

    func recordCompleted(_ segment: Segment) {
        let key = Self.key(for: Date())
        if segment.kind == .task {
            days[key, default: DayStats()].tasksDone.append(segment.title)
        } else {
            days[key, default: DayStats()].pomodorosDone += 1
        }
        save()
    }

    func resetToday() {
        days[Self.key(for: Date())] = nil
        save()
    }

    func save() {
        lastSave = Date()
        if let data = try? JSONEncoder().encode(days) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func key(for date: Date) -> String {
        formatter.timeZone = .current
        return formatter.string(from: date)
    }
}

struct DayEntry: Identifiable {
    let date: Date
    let stats: DayStats
    var id: Date { date }
}

// MARK: - Views

/// Small sticky note with today's study time; opens the study log.
struct TodayChip: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var stats: StatsStore

    var body: some View {
        Button { store.showingStats = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "book.closed.fill")
                    .foregroundStyle(Palette.tomato)
                Text(formatDuration(stats.today.focusSeconds))
            }
            .font(.hand(15, bold: true))
            .foregroundStyle(Palette.ink.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 3)
                    .fill(Palette.stickyNote)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Palette.noteEdge, lineWidth: 1))
                    .shadow(color: .black.opacity(0.10), radius: 4, y: 2)
                    .rotationEffect(.degrees(1.5))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Studied today · open study log (⌘L)")
    }
}

struct StatsView: View {
    @EnvironmentObject var stats: StatsStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingReset = false

    var body: some View {
        let today = stats.today
        let weekTotal = stats.lastSevenDays.reduce(0) { $0 + $1.stats.focusSeconds }
        ZStack {
            BlurryBackdrop().equatable()

            ScrollView {
                VStack(spacing: 26) {
                    HStack {
                        Text("study log").font(.hand(28, bold: true))
                        Spacer()
                        Button { confirmingReset = true } label: { Image(systemName: "trash") }
                            .buttonStyle(RoundPaperButtonStyle(size: 32))
                            .help("Clear today")
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .buttonStyle(RoundPaperButtonStyle(size: 32))
                            .keyboardShortcut(.cancelAction)
                            .help("Close")
                    }

                    // Today
                    VStack(alignment: .leading, spacing: 14) {
                        HandTitle(text: "today")
                        Text(formatDuration(today.focusSeconds))
                            .font(.hand(46, bold: true))
                            .help("Time studied today")
                        HStack(spacing: 12) {
                            MiniStat(value: today.pomodorosDone, help: "Pomodoros finished", tilt: -2) {
                                BlurryTomato(size: 20, stemAngle: 10)
                            }
                            MiniStat(value: today.tasksDone.count, help: "Tasks finished", tilt: 1.5) {
                                Image(systemName: "checkmark").font(.system(size: 15, weight: .heavy)).foregroundStyle(Palette.tomato)
                            }
                            MiniStat(value: stats.streak, help: "Days in a row you've studied", tilt: -1) {
                                Image(systemName: "flame.fill").font(.system(size: 16)).foregroundStyle(Palette.tomato)
                            }
                        }
                    }
                    .paperCard(tilt: -0.7)

                    // Tasks finished today
                    if !today.tasksDone.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(today.tasksDone.enumerated()), id: \.offset) { _, name in
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 12, weight: .heavy))
                                        .foregroundStyle(Palette.tomato)
                                    Text(name)
                                        .strikethrough(true, color: Palette.pencil)
                                }
                                .font(.hand(16))
                            }
                        }
                        .paperCard(tilt: 0.8)
                    }

                    // Week
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            HandTitle(text: "this week", color: Palette.blue)
                            Spacer()
                            Text(formatDuration(weekTotal))
                                .font(.hand(17, bold: true))
                                .help("Studied in the last 7 days")
                        }
                        WeekChart(days: stats.lastSevenDays)
                    }
                    .paperCard(tilt: -0.5)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 26)
            }
            .scrollIndicators(.hidden)
        }
        .frame(width: 460, height: 640)
        .foregroundStyle(Palette.ink)
        .preferredColorScheme(.light)
        .confirmationDialog("Clear today's study time, pomodoros and tasks?", isPresented: $confirmingReset) {
            Button("Reset Today", role: .destructive) { stats.resetToday() }
        }
    }
}

/// A number with an icon on a small sticky note; hover for what it counts.
private struct MiniStat<Icon: View>: View {
    let value: Int
    let help: String
    let tilt: Double
    let icon: Icon

    init(value: Int, help: String, tilt: Double, @ViewBuilder icon: () -> Icon) {
        self.value = value
        self.help = help
        self.tilt = tilt
        self.icon = icon()
    }

    var body: some View {
        HStack(spacing: 8) {
            icon.frame(width: 22, height: 22)
            Text("\(value)").font(.hand(24, bold: true))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 3)
                .fill(Palette.stickyNote)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Palette.noteEdge, lineWidth: 1))
                .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
                .rotationEffect(.degrees(tilt))
        )
        .help(help)
    }
}

/// Seven bars of study time, today emphasised and labelled; hover a bar for details.
struct WeekChart: View {
    let days: [DayEntry]
    private let plotHeight: CGFloat = 120

    var body: some View {
        // Scale to at least an hour so a short day doesn't fill the whole chart.
        let maxSeconds = max(days.map(\.stats.focusSeconds).max() ?? 0, 3600)
        VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(days) { day in
                    bar(day, maxSeconds: maxSeconds)
                }
            }
            .frame(height: plotHeight + 22, alignment: .bottom)
            .overlay(alignment: .topLeading) {
                Text(formatDuration(maxSeconds))
                    .font(.hand(11))
                    .foregroundStyle(Palette.pencil)
                    .offset(y: 4)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(Palette.pencil.opacity(0.5)).frame(height: 1)
            }

            HStack(spacing: 10) {
                ForEach(days) { day in
                    Text(day.date.formatted(.dateTime.weekday(.abbreviated)).lowercased())
                        .font(.hand(13, bold: Calendar.current.isDateInToday(day.date)))
                        .foregroundStyle(Calendar.current.isDateInToday(day.date) ? Palette.ink : Palette.pencil)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func bar(_ day: DayEntry, maxSeconds: TimeInterval) -> some View {
        let isToday = Calendar.current.isDateInToday(day.date)
        let seconds = day.stats.focusSeconds
        let height = seconds > 0 ? max(3, plotHeight * CGFloat(seconds / maxSeconds)) : 0
        let dayName = day.date.formatted(.dateTime.weekday(.wide).month().day())
        let detail = "\(dayName): \(formatDuration(seconds)) studied · \(day.stats.pomodorosDone) pomodoros · \(day.stats.tasksDone.count) tasks"

        return VStack(spacing: 3) {
            if isToday && seconds > 0 {
                Text(formatDuration(seconds))
                    .font(.hand(12, bold: true))
                    .foregroundStyle(Palette.ink)
                    .fixedSize()
            }
            TopRoundedRectangle(radius: 4)
                .fill(Palette.tomato.opacity(isToday ? 0.9 : 0.5))
                .frame(height: height)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .contentShape(Rectangle())  // hover target is the whole column, not just the bar
        .help(detail)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail)
    }
}

/// Rounded on the data end, square on the baseline.
struct TopRoundedRectangle: Shape {
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.width / 2, rect.height)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
