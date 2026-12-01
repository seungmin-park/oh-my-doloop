import DoloopCore
import SwiftUI

/// 습관 상태 버튼. 빈칸(테두리), 달성(채운 원과 체크), 쉼(쉼 색 테두리와 가로줄), 건너뜀(점선 테두리).
struct StatusMark: View {
    let status: RoutineStatus

    var body: some View {
        ZStack {
            Circle().fill(fill)
            Circle().strokeBorder(stroke, style: StrokeStyle(lineWidth: Theme.Line.focusRing, dash: status == .skipped ? [Theme.Line.focusRing, Theme.Line.focusRing] : []))
            switch status {
            case .done:
                Image(systemName: "checkmark")
                    .font(.system(size: Theme.Size.controlMark, weight: .medium))
                    .foregroundStyle(Theme.Colors.onStatus)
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
        status == .done ? Theme.Colors.statusDone : Theme.Colors.bgPane
    }

    private var stroke: Color {
        switch status {
        case .empty: Theme.Colors.borderStrong
        case .done: Theme.Colors.statusDone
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
                .fill(isDone ? Theme.Colors.statusDone : Theme.Colors.bgPane)
            RoundedRectangle(cornerRadius: Theme.Radius.control)
                .strokeBorder(isDone ? Theme.Colors.statusDone : Theme.Colors.borderStrong, lineWidth: Theme.Line.focusRing)
            if isDone {
                Image(systemName: "checkmark")
                    .font(.system(size: Theme.Size.controlMark, weight: .medium))
                    .foregroundStyle(Theme.Colors.onStatus)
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
            case .routine(let status): StatusMark(status: status)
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

    private var accessibilityValue: String {
        switch item.kind {
        case .routine(let status): StatusText.name(status)
        case .task(let isDone, _, _): isDone ? "완료" : "남음"
        }
    }

    private var hint: String {
        switch item.kind {
        case .routine(let status): status == .empty ? "달성으로 표시합니다" : "비웁니다"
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

/// 마감 표시. 이틀 안에 다가오면 붉게 강조한다.
struct DueBadge: View {
    let dueDay: LogicalDay
    let today: LogicalDay
    let isDone: Bool

    var body: some View {
        let left = dueDay.days(since: today)
        Text(left == 0 ? "오늘" : left > 0 ? "D-\(left)" : "\(-left)일 지남")
            .font(Theme.font(.caption, left <= 2 && !isDone ? .medium : .regular))
            .foregroundStyle(left <= 2 && !isDone ? Theme.Colors.statusMissed : Theme.Colors.textSecondary)
            .padding(.horizontal, Theme.Space.s2)
            .frame(height: Theme.Size.badge)
            .background(Theme.Colors.bgWindow, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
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
                .font(Theme.font(.body, isOn ? .medium : .regular))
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
