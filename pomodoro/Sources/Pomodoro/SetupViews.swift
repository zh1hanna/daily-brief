import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var engine: TimerEngine

    var body: some View {
        ZStack {
            BlurryBackdrop(mood: mood).equatable()

            switch engine.state {
            case .idle: SetupView()
            case .running, .paused: RunningView()
            case .finished: FinishedView()
            }
        }
        .overlay(alignment: .top) {
            Text("✿ pomodoro ✿")
                .font(.hand(13))
                .foregroundStyle(Palette.pencil)
                .padding(.top, 6)
                .allowsHitTesting(false)
        }
        .sheet(isPresented: $store.showingStats) {
            StatsView().environmentObject(store.stats)
        }
        .frame(minWidth: 460, idealWidth: 480, minHeight: 640, idealHeight: 680)
        .foregroundStyle(Palette.ink)
        .preferredColorScheme(.light)
    }

    private var mood: BlurryBackdrop.Mood {
        guard engine.isActive, let kind = engine.current?.kind else { return .focus }
        return kind.isBreak ? .rest : .focus
    }
}

// MARK: - Setup

struct SetupView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                TodayChip()
            }
            .padding(.horizontal, 26)
            .padding(.top, 32)
            .padding(.bottom, 14)

            ModeTabs(selection: $store.mode)
                .padding(.horizontal, 28)
                .padding(.bottom, 6)

            ScrollView {
                VStack(spacing: 28) {
                    switch store.mode {
                    case .classic: ClassicSetupView()
                    case .tasks: TaskPlanView()
                    }
                    PlanSummaryNote(plan: store.currentPlan)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 24)
            }
            .scrollIndicators(.hidden)

            VStack(spacing: 12) {
                HStack(spacing: 22) {
                    Toggle("auto-start next block", isOn: $store.autoStartNext)
                    Toggle("chime", isOn: $store.playSound)
                    Spacer()
                }
                .toggleStyle(ScrapCheckbox())

                Button {
                    store.start()
                } label: {
                    Label("let's go", systemImage: "play.fill")
                }
                .buttonStyle(StickerButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(store.currentPlan.isEmpty)
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 16)
            .background(.ultraThinMaterial)
        }
    }
}

/// Two paper tabs; the selected one is taped down.
struct ModeTabs: View {
    @Binding var selection: TimerMode

    var body: some View {
        HStack(spacing: 14) {
            ForEach(TimerMode.allCases) { mode in
                let on = mode == selection
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { selection = mode }
                } label: {
                    Text(mode.tabLabel)
                        .font(.hand(17, bold: on))
                        .foregroundStyle(Palette.ink.opacity(on ? 1 : 0.55))
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Palette.card.opacity(on ? 1 : 0.45))
                                .shadow(color: .black.opacity(on ? 0.10 : 0), radius: 6, y: 3)
                                .rotationEffect(.degrees(mode == .classic ? -1.5 : 1.2))
                        )
                        .overlay(alignment: .top) {
                            if on {
                                WashiTape(color: mode == .classic ? Palette.tapePink : Palette.tapeBlue)
                                    .frame(width: 50, height: 14)
                                    .rotationEffect(.degrees(mode == .classic ? -6 : 5))
                                    .offset(y: -8)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ClassicSetupView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(spacing: 28) {
            VStack(alignment: .leading, spacing: 12) {
                HandTitle(text: "durations")
                LabeledRow("focus") {
                    NumberStepper(value: $store.classic.focusMinutes, range: 1...180)
                }
                LabeledRow("short break") {
                    NumberStepper(value: $store.classic.shortBreakMinutes, range: 1...60)
                }
                LabeledRow("long break") {
                    NumberStepper(value: $store.classic.longBreakMinutes, range: 1...90)
                }
            }
            .paperCard(tilt: -0.8, tape: Palette.tapePink, tapeTilt: -4)

            VStack(alignment: .leading, spacing: 12) {
                HandTitle(text: "rhythm", color: Palette.mist)
                LabeledRow("focus sessions") {
                    NumberStepper(value: $store.classic.totalSessions, range: 1...16, unit: nil)
                }
                LabeledRow("long break every") {
                    NumberStepper(
                        value: $store.classic.sessionsBeforeLongBreak, range: 1...8,
                        unit: store.classic.sessionsBeforeLongBreak == 1 ? "session" : "sessions")
                }
            }
            .paperCard(tilt: 0.7, tape: Palette.tapeBlue, tapeTilt: 3)
        }
    }
}

struct TaskPlanView: View {
    @EnvironmentObject var store: AppStore
    @FocusState private var focusedTask: PlannedTask.ID?

    var body: some View {
        VStack(spacing: 28) {
            VStack(alignment: .leading, spacing: 12) {
                HandTitle(text: "today's plan")

                if store.taskPlan.tasks.isEmpty {
                    Text("nothing here yet. add a task and give it some minutes ↓")
                        .font(.hand(15))
                        .foregroundStyle(Palette.pencil)
                }

                ForEach($store.taskPlan.tasks) { $task in
                    let number = (store.taskPlan.tasks.firstIndex { $0.id == task.id } ?? 0) + 1
                    TaskRow(
                        number: number,
                        task: $task,
                        canMoveUp: task.id != store.taskPlan.tasks.first?.id,
                        canMoveDown: task.id != store.taskPlan.tasks.last?.id,
                        move: { move(task.id, by: $0) },
                        delete: { delete(task.id) }
                    )
                    .focused($focusedTask, equals: task.id)
                }

                Button {
                    addTask()
                } label: {
                    Label("add a task", systemImage: "plus")
                        .font(.hand(15))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Palette.pencil.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.ink.opacity(0.7))
            }
            .paperCard(tilt: -0.6, tape: Palette.tapeYellow, tapeTilt: -3)

            VStack(alignment: .leading, spacing: 12) {
                HandTitle(text: "breaks", color: Palette.sage)
                Toggle("take a break between tasks", isOn: $store.taskPlan.breaksBetweenTasks)
                    .toggleStyle(ScrapCheckbox())
                if store.taskPlan.breaksBetweenTasks {
                    LabeledRow("break length") {
                        NumberStepper(value: $store.taskPlan.breakMinutes, range: 1...60)
                    }
                }
            }
            .paperCard(tilt: 0.8, tape: Palette.tapeGreen, tapeTilt: 4)
        }
    }

    private func addTask() {
        let task = PlannedTask(name: "", minutes: 25)
        store.taskPlan.tasks.append(task)
        DispatchQueue.main.async { focusedTask = task.id }
    }

    private func delete(_ id: PlannedTask.ID) {
        store.taskPlan.tasks.removeAll { $0.id == id }
    }

    private func move(_ id: PlannedTask.ID, by offset: Int) {
        guard let i = store.taskPlan.tasks.firstIndex(where: { $0.id == id }) else { return }
        let j = i + offset
        guard store.taskPlan.tasks.indices.contains(j) else { return }
        withAnimation(.easeInOut(duration: 0.2)) { store.taskPlan.tasks.swapAt(i, j) }
    }
}

private struct TaskRow: View {
    let number: Int
    @Binding var task: PlannedTask
    let canMoveUp: Bool
    let canMoveDown: Bool
    let move: (Int) -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("\(number).")
                .font(.hand(16, bold: true))
                .foregroundStyle(Palette.tomato)
                .frame(width: 22, alignment: .trailing)

            TextField("what are you working on?", text: $task.name)
                .textFieldStyle(.plain)
                .font(.hand(16))
                .overlay(alignment: .bottom) { DashedUnderline().offset(y: 3) }

            NumberStepper(value: $task.minutes, range: 1...480, step: 5)

            VStack(spacing: 0) {
                Button { move(-1) } label: { Image(systemName: "chevron.up") }
                    .disabled(!canMoveUp)
                Button { move(1) } label: { Image(systemName: "chevron.down") }
                    .disabled(!canMoveDown)
            }
            .buttonStyle(.borderless)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(Palette.pencil)

            Button(action: delete) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Palette.pencil)
            }
            .buttonStyle(.borderless)
            .help("Remove task")
        }
    }
}

// MARK: - Shared pieces

struct LabeledRow<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack {
            Text(title).font(.hand(16))
            Spacer()
            trailing
        }
    }
}

/// [–] 25 [+] min, with a typed-in number clamped to `range`.
struct NumberStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var unit: String? = "min"
    var step = 1

    private func set(_ newValue: Int) {
        value = min(max(newValue, range.lowerBound), range.upperBound)
    }

    var body: some View {
        HStack(spacing: 6) {
            TinyButton(symbol: "minus") { set(value - step) }
                .disabled(value <= range.lowerBound)
            TextField("", value: Binding(get: { value }, set: { set($0) }), format: .number)
                .textFieldStyle(.plain)
                .font(.hand(17, bold: true))
                .multilineTextAlignment(.center)
                .frame(width: 38)
                .overlay(alignment: .bottom) { DashedUnderline().offset(y: 2) }
            TinyButton(symbol: "plus") { set(value + step) }
                .disabled(value >= range.upperBound)
            if let unit {
                Text(unit)
                    .font(.hand(14))
                    .foregroundStyle(Palette.pencil)
            }
        }
    }
}

/// A sticky note with the plan's totals.
struct PlanSummaryNote: View {
    let plan: [Segment]

    var body: some View {
        let total = plan.reduce(0) { $0 + $1.duration }
        let focused = plan.filter { !$0.kind.isBreak }.reduce(0) { $0 + $1.duration }
        VStack(alignment: .leading, spacing: 4) {
            Text("✎ the math").font(.hand(17, bold: true))
            Text("\(formatDuration(total)) total · \(formatDuration(focused)) focused")
                .font(.hand(15))
            Text("done around \(formatTimeOfDay(Date().addingTimeInterval(total)).lowercased())")
                .font(.hand(15))
                .foregroundStyle(Palette.pencil)
        }
        .paperCard(tilt: 1.6, tape: nil, fill: Palette.stickyNote, grid: false)
        .overlay(alignment: .topTrailing) {
            BlurryTomato(size: 38, stemAngle: 15)
                .offset(x: 12, y: -14)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 44)
    }
}
