import Combine
import Foundation

/// Runs a list of segments one after another.
///
/// Time is tracked against a wall-clock end date rather than by counting ticks,
/// so the timer stays accurate if the app is backgrounded or the Mac sleeps.
final class TimerEngine: ObservableObject {
    enum State { case idle, running, paused, finished }

    @Published private(set) var segments: [Segment] = []
    @Published private(set) var index = 0
    @Published private(set) var state: State = .idle
    @Published private(set) var remaining: TimeInterval = 0

    /// When a segment ends on its own, start the next one immediately.
    var autoStartNext = true
    /// Called when a segment runs out (not when it is skipped).
    var onSegmentFinished: ((_ finished: Segment, _ next: Segment?) -> Void)?
    /// Called as time passes on a running segment, with the seconds just spent in it.
    var onTimeSpent: ((_ segment: Segment, _ seconds: TimeInterval) -> Void)?
    /// Called when a segment is completed: it ran out, or a task was marked done early.
    var onSegmentCompleted: ((_ segment: Segment) -> Void)?

    private var endDate: Date?
    private var ticker: Timer?

    var current: Segment? { segments.indices.contains(index) ? segments[index] : nil }
    var next: Segment? { segments.indices.contains(index + 1) ? segments[index + 1] : nil }
    var isActive: Bool { state == .running || state == .paused }

    var progress: Double {
        guard let c = current, c.duration > 0 else { return 0 }
        return min(1, max(0, 1 - remaining / c.duration))
    }

    /// True if the current segment hasn't been started yet (so the button should say "Start").
    var currentIsFresh: Bool {
        guard let c = current else { return false }
        return remaining >= c.duration
    }

    /// Time left in the whole plan, including the rest of the current segment.
    var planRemaining: TimeInterval {
        guard current != nil else { return 0 }
        return remaining + segments.dropFirst(index + 1).reduce(0) { $0 + $1.duration }
    }

    // MARK: Controls

    func begin(_ plan: [Segment]) {
        stopTicker()
        endDate = nil
        segments = plan
        index = 0
        guard let first = plan.first else { state = .idle; return }
        remaining = first.duration
        state = .paused
        resume()
    }

    func resume() {
        guard current != nil, state != .running else { return }
        endDate = Date().addingTimeInterval(remaining)
        state = .running
        startTicker()
    }

    func pause() {
        guard state == .running else { return }
        updateRemaining()
        stopTicker()
        endDate = nil
        state = .paused
    }

    func toggle() {
        state == .running ? pause() : resume()
    }

    func restartSegment() {
        guard let c = current else { return }
        remaining = c.duration
        if state == .running { endDate = Date().addingTimeInterval(remaining) }
    }

    func skip() {
        guard isActive else { return }
        if state == .running { updateRemaining() }
        advance(naturally: false)
    }

    func stop() {
        if state == .running { updateRemaining() }  // log the partial block
        stopTicker()
        endDate = nil
        segments = []
        index = 0
        remaining = 0
        state = .idle
    }

    // MARK: Internals

    private func tick() {
        guard state == .running else { return }
        updateRemaining()
        if remaining <= 0 { advance(naturally: true) }
    }

    private func updateRemaining() {
        guard let endDate else { return }
        let newRemaining = max(0, endDate.timeIntervalSinceNow)
        let spent = remaining - newRemaining
        remaining = newRemaining
        if spent > 0, let c = current { onTimeSpent?(c, spent) }
    }

    private func advance(naturally: Bool) {
        guard let finished = current else { return }
        let wasRunning = state == .running
        let upcoming = next

        // Running out the clock completes a block; skipping a task means "done early".
        if naturally || finished.kind == .task { onSegmentCompleted?(finished) }
        if naturally { onSegmentFinished?(finished, upcoming) }

        guard let upcoming else {
            stopTicker()
            endDate = nil
            remaining = 0
            index = segments.count
            state = .finished
            return
        }

        index += 1
        remaining = upcoming.duration
        let keepGoing = naturally ? autoStartNext : wasRunning
        if keepGoing {
            endDate = Date().addingTimeInterval(remaining)
            state = .running
            startTicker()
        } else {
            stopTicker()
            endDate = nil
            state = .paused
        }
    }

    private func startTicker() {
        stopTicker()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        // .common keeps it ticking while menus are open.
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }
}
