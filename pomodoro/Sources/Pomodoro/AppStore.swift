import Combine
import Foundation

/// App-wide state: the user's saved settings plus the timer engine.
final class AppStore: ObservableObject {
    /// One store for the window and the menu bar item.
    static let shared = AppStore()

    @Published var mode: TimerMode { didSet { save() } }
    @Published var classic: ClassicSettings { didSet { save() } }
    @Published var taskPlan: TaskPlan { didSet { save() } }
    @Published var autoStartNext: Bool { didSet { engine.autoStartNext = autoStartNext; save() } }
    @Published var playSound: Bool { didSet { save() } }

    /// Shows the study-log sheet.
    @Published var showingStats = false

    let engine = TimerEngine()
    let stats = StatsStore()
    private let defaults = UserDefaults.standard

    init() {
        let defaults = UserDefaults.standard
        mode = defaults.string(forKey: Keys.mode).flatMap(TimerMode.init(rawValue:)) ?? .classic
        classic = Self.decode(ClassicSettings.self, key: Keys.classic) ?? ClassicSettings()
        taskPlan = Self.decode(TaskPlan.self, key: Keys.taskPlan) ?? TaskPlan()
        autoStartNext = defaults.object(forKey: Keys.autoStart) as? Bool ?? true
        playSound = defaults.object(forKey: Keys.sound) as? Bool ?? true

        engine.autoStartNext = autoStartNext
        engine.onTimeSpent = { [weak self] segment, seconds in
            if !segment.kind.isBreak { self?.stats.addStudyTime(seconds) }
        }
        engine.onSegmentCompleted = { [weak self] segment in
            if !segment.kind.isBreak { self?.stats.recordCompleted(segment) }
        }
        engine.onSegmentFinished = { [weak self] finished, next in
            self?.announce(finished: finished, next: next)
        }
    }

    /// The segments the selected mode would run right now.
    var currentPlan: [Segment] {
        mode == .classic ? classic.segments() : taskPlan.segments()
    }

    func start() {
        engine.begin(currentPlan)
    }

    func start(_ mode: TimerMode) {
        self.mode = mode
        start()
    }

    // MARK: Notifications

    private func announce(finished: Segment, next: Segment?) {
        let title: String
        let body: String
        if let next {
            title = finished.kind.isBreak ? "Break's over" : "\(finished.title) — done"
            let suffix = autoStartNext ? "" : " Press Start when you're ready."
            body = "Up next: \(next.title) (\(formatDuration(next.duration))).\(suffix)"
        } else {
            title = "All done! 🎉"
            body = mode == .classic ? "You finished every focus session." : "You worked through your whole todo list."
        }
        Notifier.post(title: title, body: body, sound: playSound)
    }

    // MARK: Persistence

    private enum Keys {
        static let mode = "mode"
        static let classic = "classicSettings"
        static let taskPlan = "taskPlan"
        static let autoStart = "autoStartNext"
        static let sound = "playSound"
    }

    private func save() {
        defaults.set(mode.rawValue, forKey: Keys.mode)
        defaults.set(try? JSONEncoder().encode(classic), forKey: Keys.classic)
        defaults.set(try? JSONEncoder().encode(taskPlan), forKey: Keys.taskPlan)
        defaults.set(autoStartNext, forKey: Keys.autoStart)
        defaults.set(playSound, forKey: Keys.sound)
    }

    private static func decode<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
