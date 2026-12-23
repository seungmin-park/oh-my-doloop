import DoloopCore
import SwiftUI

/// 습관 상태 버튼. 빈칸(테두리), 달성(채운 원과 체크), 쉼(쉼 색 테두리와 가로줄), 건너뜀(점선 테두리).
/// 하루 여러 번 하는 습관은 빈칸 테두리 위에 한 만큼 강조색 호를 그린다.
struct StatusMark: View {
    let status: RoutineStatus
    /// 0~1. 하루 횟수 중 한 비율.
    var progress: Double = 0

    var body: some View {
        ZStack {
            Circle().fill(fill)
            Circle().strokeBorder(stroke, style: StrokeStyle(lineWidth: Theme.Line.focusRing, dash: status == .skipped ? [Theme.Line.focusRing, Theme.Line.focusRing] : []))
            if status == .empty, progress > 0 {
                Circle()
                    .inset(by: Theme.Line.focusRing / 2)
                    .trim(from: 0, to: progress)
                    .stroke(Theme.Colors.accent, lineWidth: Theme.Line.focusRing)
                    .rotationEffect(.degrees(-90))
            }
            switch status {
            case .done:
                Image(systemName: "checkmark")
                    .font(.system(size: Theme.Size.controlMark, weight: .semibold))
                    .foregroundStyle(Theme.Colors.onAccent)
                    .accessibilityHidden(true)
            case .rest:
                Capsule()
                    .fill(Theme.Colors.statusRest)
                    .frame(width: Theme.Size.widthRestMark, height: Theme.Line.focusRing)
            case .empty, .skipped:
                EmptyView()
            }
        }
        .frame(width: Theme.Size.control, height: Theme.Size.control)
    }

    private var fill: Color {
        status == .done ? Theme.Colors.accent : Theme.Colors.bgPane
    }

    private var stroke: Color {
        switch status {
        case .empty: Theme.Colors.borderStrong
        case .done: Theme.Colors.accent
        case .rest: Theme.Colors.statusRest
        case .skipped: Theme.Colors.statusSkipped
        }
    }
}

/// 할 일 체크박스.
struct CheckMark: View {
    let isDone: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.Radius.control)
                .fill(isDone ? Theme.Colors.accent : Theme.Colors.bgPane)
            RoundedRectangle(cornerRadius: Theme.Radius.control)
                .strokeBorder(isDone ? Theme.Colors.accent : Theme.Colors.borderStrong, lineWidth: Theme.Line.focusRing)
            if isDone {
                Image(systemName: "checkmark")
                    .font(.system(size: Theme.Size.controlMark, weight: .semibold))
                    .foregroundStyle(Theme.Colors.onAccent)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: Theme.Size.control, height: Theme.Size.control)
    }
}

/// 줄의 왼쪽 조작부. 누르면 상태를 바꾼다. iPhone에서는 누르는 곳을 손가락 크기로 넓힌다.
struct ItemControl: View {
    let item: TodayItem
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            switch item.kind {
            case .routine(let status): StatusMark(status: status, progress: progress)
            case .task(let isDone, _, _): CheckMark(isDone: isDone)
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle().inset(by: -Self.touchSlop))
        .accessibilityLabel(item.title)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(hint)
    }

    private static var touchSlop: CGFloat {
        #if os(iOS)
        (Theme.Size.touch - Theme.Size.control) / 2
        #else
        0
        #endif
    }

    private var progress: Double {
        guard let habit = item.habit, habit.maxCount > 1 else { return 0 }
        return Double(habit.count) / Double(habit.maxCount)
    }

    private var isCounting: Bool {
        guard case .routine(.empty) = item.kind, let habit = item.habit else { return false }
        return habit.maxCount > 1
    }

    private var accessibilityValue: String {
        if isCounting, let habit = item.habit { return "\(habit.maxCount)번 중 \(habit.count)번" }
        switch item.kind {
        case .routine(let status): return StatusText.name(status)
        case .task(let isDone, _, _): return isDone ? "완료" : "남음"
        }
    }

    private var hint: String {
        switch item.kind {
        case .routine(let status): isCounting ? "한 번 더 한 것으로 셉니다" : status == .empty ? "달성으로 표시합니다" : "비웁니다"
        case .task(let isDone, _, _): isDone ? "남음으로 되돌립니다" : "완료합니다"
        }
    }
}

enum StatusText {
    static func name(_ status: RoutineStatus) -> String {
        switch status {
        case .empty: "안 함"
        case .done: "달성"
        case .rest: "쉼"
        case .skipped: "건너뜀"
        }
    }

    /// 행 오른쪽에 쓰는 짧은 말. 달성과 빈칸은 조작부 모양으로 충분해서 비운다.
    static func meta(_ status: RoutineStatus) -> String? {
        switch status {
        case .rest: "쉬는 날"
        case .skipped: "건너뜀"
        case .empty, .done: nil
        }
    }

    /// 하루 여러 번 하는 습관의 횟수와 연속 기록. 예: `1/3 · 5일 연속`
    static func habitMeta(_ status: RoutineStatus, _ habit: TodayItem.Habit?) -> String? {
        guard let habit else { return nil }
        var parts: [String] = []
        if habit.maxCount > 1, status == .empty { parts.append("\(habit.count)/\(habit.maxCount)") }
        if habit.streak > 0 { parts.append("\(habit.streak)일 연속") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// 무게 점: 무거움은 채우고 가벼움은 비운다.
struct WeightDot: View {
    let weight: TaskWeight

    var body: some View {
        Circle()
            .strokeBorder(Theme.Colors.textTertiary, lineWidth: Theme.Line.border)
            .background(Circle().fill(weight == .heavy ? Theme.Colors.textTertiary : .clear))
            .frame(width: Theme.Size.dot, height: Theme.Size.dot)
            .accessibilityLabel(weight == .heavy ? "무거움" : "가벼움")
    }
}

/// 마감 표시. 이틀 안에 다가오면 굵게, 지나면 붉게 보인다.
struct DueBadge: View {
    let dueDay: LogicalDay
    let today: LogicalDay
    let isDone: Bool

    var body: some View {
        let left = dueDay.days(since: today)
        Text(left == 0 ? "오늘" : left > 0 ? "D-\(left)" : "\(-left)일 지남")
            .font(Theme.font(.caption, left <= 2 && !isDone ? .semibold : .regular))
            .foregroundStyle(isDone || left > 2 ? Theme.Colors.textSecondary : left < 0 ? Theme.Colors.statusMissed : Theme.Colors.textPrimary)
            .padding(.horizontal, Theme.Space.s2)
            .lineLimit(1)
            .fixedSize()
            .frame(minHeight: Theme.Size.badge)
            .background(Theme.Colors.bgWindow, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
    }
}

/// 목록·루틴 묶음의 색을 이름으로 고르는 메뉴.
struct LabelColorMenu: View {
    static let names = ["물빛", "초록", "호박", "자주", "보라", "주황"]
    let color: Int?
    let onPick: (Int?) -> Void

    var body: some View {
        Menu("색") {
            Picker("색", selection: Binding(get: { color }, set: onPick)) {
                Text("기본").tag(Int?.none)
                ForEach(1...LabelColor.count, id: \.self) { number in
                    Text(Self.names[number - 1]).tag(Optional(number))
                }
            }
            .pickerStyle(.inline)
        }
    }
}

/// 고르는 칩. 고르면 강조색으로 채운다.
struct Chip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.font(.body, isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? Theme.Colors.onAccent : Theme.Colors.textSecondary)
                .padding(.horizontal, Theme.Space.s3)
                .frame(minHeight: Theme.Size.chip)
                .background(isOn ? Theme.Colors.accent : .clear, in: Capsule())
                .overlay(Capsule().strokeBorder(isOn ? Theme.Colors.accent : Theme.Colors.border, lineWidth: Theme.Line.border))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
