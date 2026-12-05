import Foundation

/// The two ways to run the timer.
enum TimerMode: String, Codable, CaseIterable, Identifiable {
    case classic
    case tasks

    var id: String { rawValue }

    var label: String {
        switch self {
        case .classic: return "Classic Pomodoro"
        case .tasks: return "Task Plan"
        }
    }
}

enum SegmentKind {
    case focus, task, shortBreak, longBreak

    var isBreak: Bool { self == .shortBreak || self == .longBreak }

    var badge: String {
        switch self {
        case .focus: return "Focus"
        case .task: return "Task"
        case .shortBreak: return "Short break"
        case .longBreak: return "Long break"
        }
    }
}

/// One block of time in a running plan (a focus session, a task, or a break).
struct Segment: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let kind: SegmentKind
    let duration: TimeInterval

    init(title: String, kind: SegmentKind, minutes: Int) {
        self.title = title
        self.kind = kind
        self.duration = TimeInterval(minutes * 60)
    }
}

// MARK: - Classic mode

struct ClassicSettings: Codable, Equatable {
    var focusMinutes = 25
    var shortBreakMinutes = 5
    var longBreakMinutes = 15
    var sessionsBeforeLongBreak = 4
    var totalSessions = 4

    func segments() -> [Segment] {
        guard totalSessions > 0 else { return [] }
        var result: [Segment] = []
        for i in 1...totalSessions {
            result.append(Segment(title: "Focus \(i) of \(totalSessions)", kind: .focus, minutes: focusMinutes))
            guard i < totalSessions else { break }
            if sessionsBeforeLongBreak > 0 && i % sessionsBeforeLongBreak == 0 {
                result.append(Segment(title: "Long break", kind: .longBreak, minutes: longBreakMinutes))
            } else {
                result.append(Segment(title: "Short break", kind: .shortBreak, minutes: shortBreakMinutes))
            }
        }
        return result
    }
}

// MARK: - Task plan mode

struct PlannedTask: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var minutes: Int
}

struct TaskPlan: Codable, Equatable {
    var tasks: [PlannedTask] = [
        PlannedTask(name: "Email & admin", minutes: 15),
        PlannedTask(name: "Deep work", minutes: 50),
        PlannedTask(name: "Review notes", minutes: 20),
    ]
    var breaksBetweenTasks = true
    var breakMinutes = 5

    func segments() -> [Segment] {
        let valid = tasks.filter { $0.minutes > 0 }
        var result: [Segment] = []
        for (i, task) in valid.enumerated() {
            let name = task.name.trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(Segment(title: name.isEmpty ? "Task \(i + 1)" : name, kind: .task, minutes: task.minutes))
            if breaksBetweenTasks && breakMinutes > 0 && i < valid.count - 1 {
                result.append(Segment(title: "Break", kind: .shortBreak, minutes: breakMinutes))
            }
        }
        return result
    }
}

// MARK: - Formatting

/// "24:59" or "1:05:00".
func formatClock(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds.rounded(.up)))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
}

/// "1h 25m" or "25m".
func formatDuration(_ seconds: TimeInterval) -> String {
    let minutes = Int((seconds / 60).rounded())
    let h = minutes / 60, m = minutes % 60
    if h == 0 { return "\(m)m" }
    return m == 0 ? "\(h)h" : "\(h)h \(m)m"
}

func formatTimeOfDay(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}
