import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var engine: TimerEngine
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ZStack {
            BlurryBackdrop().equatable()

            switch engine.state {
            case .idle: SetupView()
            case .running, .paused: RunningView()
            case .finished: FinishedView()
            }
        }
        .sheet(isPresented: $store.showingStats) {
            StatsView().environmentObject(store.stats)
        }
        .onAppear { MainWindow.openAction = { openWindow(id: "main") } }
        .frame(minWidth: 460, idealWidth: 480, minHeight: 640, idealHeight: 680)
        .foregroundStyle(Palette.ink)
        .preferredColorScheme(.light)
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
            .padding(.top, 30)
            .padding(.bottom, 14)

            ModeTabs(selection: $store.mode)
                .padding(.horizontal, 28)
                .padding(.bottom, 6)

            ScrollView {
                VStack(spacing: 22) {
                    switch store.mode {
                    case .classic: ClassicSetupView()
                    case .tasks: TaskPlanView()
                    }
                    PlanSummaryNote(plan: store.currentPlan)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 20)
            }
            .scrollIndicators(.hidden)

            HStack(spacing: 10) {
                IconToggle(isOn: $store.autoStartNext, symbol: "repeat", help: "Auto-start the next block")
                IconToggle(isOn: $store.playSound, symbol: "bell.fill", offSymbol: "bell.slash", help: "Chime when a block ends")
                Button {
                    store.start()
                } label: {
                    Label("begin", systemImage: "play.fill")
                }
                .buttonStyle(StickerButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(store.currentPlan.isEmpty)
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 16)
            .background(.ultraThinMaterial)
        }
        .background {
            // An extra soft tomato in the backdrop, behind the cards, faded like the others.
            GeometryReader { geo in
                BlurryTomato(size: geo.size.width * 0.13, stemAngle: 15)
                    .opacity(0.55)
                    .position(x: geo.size.width * 0.88, y: geo.size.height * 0.66)
            }
            .allowsHitTesting(false)
        }
    }
}

/// Two paper tabs; the selected one is solid and underlined.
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
                        .overlay(alignment: .bottom) {
                            if on {
                                Capsule()
                                    .fill(Palette.tomato.opacity(0.7))
                                    .frame(width: 36, height: 3)
                                    .offset(y: -4)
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
        VStack(alignment: .leading, spacing: 14) {
            IconRow("focus", symbol: SegmentKind.focus.symbol, color: Palette.tomato) {
                NumberStepper(value: $store.classic.focusMinutes, range: 1...180)
            }
            IconRow("short break", symbol: SegmentKind.shortBreak.symbol, color: Palette.blue) {
                NumberStepper(value: $store.classic.shortBreakMinutes, range: 1...60)
            }
            IconRow("long break", symbol: SegmentKind.longBreak.symbol, color: Palette.blue) {
                NumberStepper(value: $store.classic.longBreakMinutes, range: 1...90)
            }
            DashedUnderline()
            IconRow("sessions", symbol: "number", color: Palette.tomato) {
                NumberStepper(value: $store.classic.totalSessions, range: 1...16, unit: "×")
            }
            .help("How many focus sessions to run")
            IconRow("long break every", symbol: "arrow.triangle.2.circlepath", color: Palette.blue) {
                NumberStepper(value: $store.classic.sessionsBeforeLongBreak, range: 1...8, unit: nil)
            }
            .help("Take a long break after this many focus sessions")
        }
        .paperCard(tilt: -0.7)
    }
}

struct TaskPlanView: View {
    @EnvironmentObject var store: AppStore
    @FocusState private var focusedTask: PlannedTask.ID?

    var body: some View {
        VStack(spacing: 22) {
            VStack(alignment: .leading, spacing: 12) {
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
                    Label("add", systemImage: "plus")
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
                .help("Add a task")
            }
            .paperCard(tilt: -0.6)

            HStack(spacing: 10) {
                Image(systemName: SegmentKind.shortBreak.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.blue)
                    .frame(width: 20)
                Toggle("breaks", isOn: $store.taskPlan.breaksBetweenTasks)
                    .toggleStyle(ScrapCheckbox())
                    .help("Take a break between tasks")
                Spacer()
                if store.taskPlan.breaksBetweenTasks {
                    NumberStepper(value: $store.taskPlan.breakMinutes, range: 1...60)
                }
            }
            .paperCard(tilt: 0.8)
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

            TextField("task", text: $task.name)
                .textFieldStyle(.plain)
                .font(.hand(16))
                .overlay(alignment: .bottom) { DashedUnderline().offset(y: 3) }

            NumberStepper(value: $task.minutes, range: 1...480, step: 5)

            VStack(spacing: 0) {
                Button { move(-1) } label: { Image(systemName: "chevron.up") }
                    .disabled(!canMoveUp)
                    .help("Move up")
                Button { move(1) } label: { Image(systemName: "chevron.down") }
                    .disabled(!canMoveDown)
                    .help("Move down")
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
            .help("Remove")
        }
    }
}

// MARK: - Shared pieces

/// Icon + label on the left, a control on the right.
struct IconRow<Trailing: View>: View {
    let title: String
    let symbol: String
    let color: Color
    let trailing: Trailing

    init(_ title: String, symbol: String, color: Color, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.symbol = symbol
        self.color = color
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 20)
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
            Text(unit ?? "")
                .font(.hand(14))
                .foregroundStyle(Palette.pencil)
                .frame(width: 26, alignment: .leading)
        }
    }
}

/// Sticky note: the session as a timeline (red = focus, blue = breaks), its length and end time.
struct PlanSummaryNote: View {
    let plan: [Segment]

    var body: some View {
        let total = plan.reduce(0) { $0 + $1.duration }
        VStack(alignment: .leading, spacing: 8) {
            PlanTimeline(plan: plan)
                .frame(height: 10)
            HStack {
                Label(formatDuration(total), systemImage: "clock")
                Spacer()
                Text("ends \(formatTimeOfDay(Date().addingTimeInterval(total)).lowercased())")
                    .foregroundStyle(Palette.pencil)
            }
            .font(.hand(15))
        }
        .paperCard(tilt: 1.2, fill: Palette.stickyNote, grid: false)
        .padding(.horizontal, 30)
    }
}

/// Each block as a bar sized by its length; hover one for its name.
struct PlanTimeline: View {
    let plan: [Segment]

    var body: some View {
        GeometryReader { geo in
            let total = max(plan.reduce(0) { $0 + $1.duration }, 1)
            let gaps = CGFloat(max(plan.count - 1, 0)) * 2
            HStack(spacing: 2) {
                ForEach(plan) { seg in
                    Capsule()
                        .fill(seg.kind.color.opacity(seg.kind.isBreak ? 0.6 : 0.85))
                        .frame(width: max(3, (geo.size.width - gaps) * CGFloat(seg.duration / total)))
                        .help("\(seg.title) · \(formatDuration(seg.duration))")
                }
            }
        }
    }
}

/// A round icon button that's filled when on.
struct IconToggle: View {
    @Binding var isOn: Bool
    let symbol: String
    var offSymbol: String? = nil
    let help: String

    var body: some View {
        Button { isOn.toggle() } label: {
            Image(systemName: isOn ? symbol : (offSymbol ?? symbol))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isOn ? Color.white : Palette.pencil)
                .frame(width: 40, height: 40)
                .background(Circle().fill(isOn ? Palette.blue : Palette.card))
                .overlay(Circle().stroke(Palette.pencil.opacity(isOn ? 0 : 0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.10), radius: 4, y: 2)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("\(help): \(isOn ? "on" : "off")")
    }
}
