import DoloopCore
import SwiftUI

/// 루틴 실행: 모음 고르기, 습관 하나씩 실행하기, 결과.
struct RunView: View {
    let model: RunModel

    var body: some View {
        Group {
            if let run = model.run {
                if run.isFinished { RunResultView(model: model, run: run) } else { RunningView(model: model, run: run) }
            } else {
                RunPicker(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.bgPane)
        .navigationTitle("")
        #if os(macOS)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
    }
}

enum RunText {
    /// `05:00`. 한 시간이 넘으면 `1:05:00`.
    static func clock(_ seconds: Double) -> String {
        let total = Int(seconds)
        let tail = String(format: "%02d:%02d", total / 60 % 60, total % 60)
        return total >= 3_600 ? "\(total / 3_600):\(tail)" : tail
    }
}

private struct RunPicker: View {
    let model: RunModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("루틴 실행")
                        .font(Theme.font(.largeTitle, .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text("남은 습관을 하나씩 차례로 합니다. 습관마다 걸리는 시간은 습관 고치기에서 정합니다.")
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                if model.sources.isEmpty {
                    Text("시간대나 묶음을 정한 오늘 습관이 없습니다. 습관 고치기에서 시간대를 정하면 여기에 나옵니다.")
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                VStack(spacing: 0) {
                    ForEach(model.sources) { source in
                        row(source)
                        if source != model.sources.last { Rectangle().fill(Theme.Colors.border).frame(height: Theme.Line.border) }
                    }
                }
            }
            .padding(Theme.Space.s5)
            .frame(maxWidth: Theme.Size.widthReading, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private func row(_ source: RunModel.Source) -> some View {
        HStack(spacing: Theme.Space.s3) {
            VStack(alignment: .leading, spacing: 0) {
                Text(source.title).font(Theme.font(.rowTitle, .semibold))
                Text(source.steps.isEmpty ? "모두 마쳤습니다" : "\(source.steps.map(\.title).joined(separator: ", "))")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Space.s2)
            Text(source.steps.isEmpty ? "\(source.settled)/\(source.total)" : "\(source.settled)/\(source.total) · \(DurationText.text(source.minutes))")
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textTertiary)
            Button {
                ReminderScheduler.shared.requestPermission(then: model.store, runs: model)
                model.start(source)
            } label: {
                Text("시작")
                    .font(Theme.font(.body, .semibold))
                    .padding(.horizontal, Theme.Space.s3)
                    .frame(minHeight: FlightMetrics.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(source.steps.isEmpty ? Theme.Colors.textTertiary : Theme.Colors.accent)
            .disabled(source.steps.isEmpty)
            .accessibilityLabel("\(source.title) 시작")
        }
        .frame(minHeight: Theme.Size.rowListTwoLine)
    }
}

private struct RunningView: View {
    let model: RunModel
    let run: RoutineRun
    @AppStorage("flight.awake") private var awake = AwakeMode.auto

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            GeometryReader { box in
                let isWide = box.size.width >= Theme.Size.widthForm + Theme.Size.widthPopover
                HStack(spacing: 0) {
                    ScrollView {
                        main(now: context.date, showsStrip: !isWide)
                            .padding(Theme.Space.s5)
                            .frame(maxWidth: .infinity, minHeight: box.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    if isWide {
                        Rectangle().fill(Theme.Colors.border).frame(width: Theme.Line.border)
                        ScrollView { StepList(run: run).padding(Theme.Space.s4) }
                            .frame(width: Theme.Size.widthDetail)
                    }
                }
            }
        }
        .modifier(KeepAwake(mode: awake, isFlying: run.isRunning))
    }

    @ViewBuilder private func main(now: Date, showsStrip: Bool) -> some View {
        if let step = run.current {
            let left = run.remaining(at: now)
            VStack(spacing: Theme.Space.s3) {
                HStack {
                    Text("\(run.title) · \(run.index + 1)/\(run.steps.count)").foregroundStyle(Theme.Colors.textSecondary)
                    Spacer()
                    Button("그만두기") { model.close() }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .frame(minHeight: FlightMetrics.target)
                        .accessibilityHint("끝낸 습관의 기록은 남고, 다음에 남은 습관부터 합니다")
                }
                if showsStrip { strip }
                Spacer(minLength: 0)
                Text(step.title)
                    .font(Theme.font(.largeTitle, .semibold))
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if !step.cue.isEmpty { Text(step.cue).foregroundStyle(Theme.Colors.textSecondary) }
                ring(step, left: left)
                Text(run.isRunning ? "\(DurationText.text(step.minutes)) 계획" : "일시 정지했습니다").foregroundStyle(Theme.Colors.textSecondary)
                VStack(spacing: Theme.Space.s1) {
                    PrimaryButton(title: "달성") { model.finishStep() }
                    HStack(spacing: Theme.Space.s2) {
                        SecondaryButton(title: run.isRunning ? "일시 정지" : "다시 시작") { model.togglePause() }
                        SecondaryButton(title: "넘기기") { model.passStep() }
                            .accessibilityHint("기록하지 않고 다음 습관으로 갑니다")
                    }
                }
                .frame(maxWidth: Theme.Size.widthDetail)
                Spacer(minLength: 0)
                Text([run.next.map { "다음: \($0.title)" }, "계획대로면 \(run.plannedEnd.formatted(date: .omitted, time: .shortened))에 끝남"].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
    }

    /// 남은 시간. 다 되면 빨간 `+`로 초과한 시간을 센다.
    private func ring(_ step: RoutineRun.Step, left: Double) -> some View {
        let isOver = left < 0
        // 남은 시간은 올리고 초과한 시간은 내려서 `00:00`과 `+00:00`이 한 번씩만 나온다.
        let text = isOver ? "+" + RunText.clock(-left) : RunText.clock(left.rounded(.up))
        return ZStack {
            Circle().stroke(Theme.Colors.border, lineWidth: Theme.Space.s1)
            Circle()
                .trim(from: 0, to: isOver ? 1 : max(0, left / step.planned))
                .stroke(isOver ? Theme.Colors.statusMissed : Theme.Colors.accent, style: StrokeStyle(lineWidth: Theme.Space.s1, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(text)
                .font(Theme.font(.timer, .semibold))
                .monospacedDigit()
                .foregroundStyle(isOver ? Theme.Colors.statusMissed : Theme.Colors.textPrimary)
        }
        .frame(width: Theme.Size.focusRing, height: Theme.Size.focusRing)
        .padding(.vertical, Theme.Space.s2)
        .accessibilityElement()
        .accessibilityLabel(isOver ? "초과한 시간" : "남은 시간")
        .accessibilityValue(RunText.clock(abs(left)))
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var strip: some View {
        HStack(spacing: Theme.Space.s1) {
            ForEach(Array(run.steps.enumerated()), id: \.offset) { index, step in
                Capsule()
                    .fill(index == run.index ? Theme.Colors.accent : step.result == nil ? Theme.Colors.border : step.result == .passed ? Theme.Colors.borderStrong : Theme.Colors.statusDone)
                    .frame(height: Theme.Space.s1)
            }
        }
        .accessibilityHidden(true)
    }
}

/// 습관마다 계획한 시간과 걸린 시간.
private struct StepList: View {
    let run: RoutineRun

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(run.title)
                .font(Theme.font(.popoverTitle, .semibold))
                .accessibilityAddTraits(.isHeader)
            Text("\(run.doneCount)/\(run.steps.count) 달성")
                .foregroundStyle(Theme.Colors.textSecondary)
                .padding(.bottom, Theme.Space.s2)
            ForEach(Array(run.steps.enumerated()), id: \.offset) { index, step in
                HStack(spacing: Theme.Space.s3) {
                    StatusMark(status: isDone(step) ? .done : .empty, progress: part(step))
                    Text(step.title)
                        .font(Theme.font(.rowTitle, index == run.index ? .semibold : .regular))
                        .lineLimit(2)
                    Spacer(minLength: Theme.Space.s2)
                    time(step)
                }
                .padding(.horizontal, Theme.Space.s2)
                .frame(minHeight: Theme.Size.rowList)
                .background(index == run.index ? Theme.Colors.accentSoft : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                .accessibilityElement(children: .combine)
                .accessibilityValue(state(step, isCurrent: index == run.index))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func state(_ step: RoutineRun.Step, isCurrent: Bool) -> String {
        switch step.result {
        case .done: "달성"
        case .counted(_, let count, let total): "\(total)번 중 \(count)번 함"
        case .passed: "넘김"
        case nil: isCurrent ? "지금" : "남음"
        }
    }

    private func isDone(_ step: RoutineRun.Step) -> Bool {
        if case .done? = step.result { true } else { false }
    }

    private func part(_ step: RoutineRun.Step) -> Double {
        if case .counted(_, let count, let total)? = step.result { Double(count) / Double(total) } else { 0 }
    }

    @ViewBuilder private func time(_ step: RoutineRun.Step) -> some View {
        Group {
            switch step.result {
            case .done(let seconds), .counted(let seconds, _, _):
                let over = seconds - step.planned
                HStack(spacing: Theme.Space.s1) {
                    if case .counted(_, let count, let total)? = step.result { Text("\(count)/\(total)회") }
                    Text(RunText.clock(seconds))
                    if over >= 1 { Text("(+\(RunText.clock(over)))").foregroundStyle(Theme.Colors.statusMissed) }
                }
                .monospacedDigit()
            case .passed: Text("넘김")
            case nil: Text("\(step.minutes)분")
            }
        }
        .font(Theme.font(.caption))
        .foregroundStyle(Theme.Colors.textSecondary)
    }
}

private struct RunResultView: View {
    let model: RunModel
    let run: RoutineRun

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.s4) {
                VStack(spacing: Theme.Space.s1) {
                    Text(run.totalSeconds == 0 ? "모두 넘겼습니다" : "\(Josa.eulReul(run.title)) 마쳤습니다")
                        .font(Theme.font(.largeTitle, .semibold))
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(run.steps.count)개 중 \(run.doneCount)개 달성, \(RunText.clock(run.totalSeconds)) 걸림")
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                StepList(run: run)
                PrimaryButton(title: "닫기") { model.close() }
            }
            .frame(maxWidth: Theme.Size.widthPass)
            .padding(Theme.Space.s5)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center)
    }
}
