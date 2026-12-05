import SwiftUI

struct ContentView: View {
    @EnvironmentObject var engine: TimerEngine

    var body: some View {
        Group {
            switch engine.state {
            case .idle: SetupView()
            case .running, .paused: RunningView()
            case .finished: FinishedView()
            }
        }
        .frame(minWidth: 460, idealWidth: 480, minHeight: 620, idealHeight: 660)
    }
}

// MARK: - Setup

struct SetupView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(spacing: 0) {
            Picker("Mode", selection: $store.mode) {
                ForEach(TimerMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding([.horizontal, .top], 20)
            .padding(.bottom, 4)

            Group {
                switch store.mode {
                case .classic: ClassicSetupView()
                case .tasks: TaskPlanView()
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)

            Divider()

            VStack(spacing: 12) {
                HStack(spacing: 20) {
                    Toggle("Auto-start next block", isOn: $store.autoStartNext)
                    Toggle("Chime", isOn: $store.playSound)
                    Spacer()
                }
                .toggleStyle(.checkbox)

                Button {
                    store.start()
                } label: {
                    Label("Start", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.tomato)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(store.currentPlan.isEmpty)
            }
            .padding(20)
        }
    }
}

struct ClassicSetupView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        Form {
            Section("Durations") {
                MinutesRow(title: "Focus", value: $store.classic.focusMinutes, range: 1...180)
                MinutesRow(title: "Short break", value: $store.classic.shortBreakMinutes, range: 1...60)
                MinutesRow(title: "Long break", value: $store.classic.longBreakMinutes, range: 1...90)
            }
            Section("Rhythm") {
                Stepper(value: $store.classic.totalSessions, in: 1...16) {
                    LabeledContent("Focus sessions", value: "\(store.classic.totalSessions)")
                }
                Stepper(value: $store.classic.sessionsBeforeLongBreak, in: 1...8) {
                    LabeledContent(
                        "Long break every",
                        value: store.classic.sessionsBeforeLongBreak == 1
                            ? "session" : "\(store.classic.sessionsBeforeLongBreak) sessions"
                    )
                }
            }
            PlanSummarySection(plan: store.currentPlan)
        }
        .formStyle(.grouped)
    }
}

struct TaskPlanView: View {
    @EnvironmentObject var store: AppStore
    @FocusState private var focusedTask: PlannedTask.ID?

    var body: some View {
        Form {
            Section {
                ForEach($store.taskPlan.tasks) { $task in
                    TaskRow(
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
                    Label("Add task", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderless)
            } header: {
                Text("Tasks, in order")
            } footer: {
                if store.taskPlan.tasks.isEmpty {
                    Text("Add a task and give it some minutes.").foregroundStyle(.secondary)
                }
            }

            Section("Breaks") {
                Toggle("Break between tasks", isOn: $store.taskPlan.breaksBetweenTasks)
                if store.taskPlan.breaksBetweenTasks {
                    MinutesRow(title: "Break length", value: $store.taskPlan.breakMinutes, range: 1...60)
                }
            }

            PlanSummarySection(plan: store.currentPlan)
        }
        .formStyle(.grouped)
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
        store.taskPlan.tasks.swapAt(i, j)
    }
}

private struct TaskRow: View {
    @Binding var task: PlannedTask
    let canMoveUp: Bool
    let canMoveDown: Bool
    let move: (Int) -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            VStack(spacing: 2) {
                Button { move(-1) } label: { Image(systemName: "chevron.up") }
                    .disabled(!canMoveUp)
                Button { move(1) } label: { Image(systemName: "chevron.down") }
                    .disabled(!canMoveDown)
            }
            .buttonStyle(.borderless)
            .font(.caption2)

            TextField("Task name", text: $task.name)
                .textFieldStyle(.roundedBorder)

            MinutesField(value: $task.minutes, range: 1...480)

            Button(action: delete) {
                Image(systemName: "minus.circle.fill").foregroundStyle(.red)
            }
            .buttonStyle(.borderless)
            .help("Remove task")
        }
    }
}

// MARK: - Shared pieces

struct MinutesRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            MinutesField(value: $value, range: range)
        }
    }
}

/// A small number field + stepper, clamped to `range`.
struct MinutesField: View {
    @Binding var value: Int
    let range: ClosedRange<Int>

    private var clamped: Binding<Int> {
        Binding(
            get: { value },
            set: { value = min(max($0, range.lowerBound), range.upperBound) }
        )
    }

    var body: some View {
        HStack(spacing: 4) {
            TextField("", value: clamped, format: .number)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .frame(width: 52)
            Stepper("", value: clamped, in: range)
                .labelsHidden()
            Text("min").foregroundStyle(.secondary)
        }
    }
}

struct PlanSummarySection: View {
    let plan: [Segment]

    var body: some View {
        let total = plan.reduce(0) { $0 + $1.duration }
        let focused = plan.filter { !$0.kind.isBreak }.reduce(0) { $0 + $1.duration }
        Section("Summary") {
            LabeledContent("Total time", value: formatDuration(total))
            LabeledContent("Focused time", value: formatDuration(focused))
            LabeledContent("Done around", value: formatTimeOfDay(Date().addingTimeInterval(total)))
        }
    }
}

extension Color {
    static let tomato = Color(red: 0.90, green: 0.30, blue: 0.24)
    static let breakGreen = Color(red: 0.20, green: 0.66, blue: 0.45)
    static let longBreakTeal = Color(red: 0.16, green: 0.56, blue: 0.70)
}

extension SegmentKind {
    var color: Color {
        switch self {
        case .focus, .task: return .tomato
        case .shortBreak: return .breakGreen
        case .longBreak: return .longBreakTeal
        }
    }

    var symbol: String {
        switch self {
        case .focus: return "brain.head.profile"
        case .task: return "checklist"
        case .shortBreak: return "cup.and.saucer.fill"
        case .longBreak: return "figure.walk"
        }
    }
}
