import DoloopCore
import SwiftUI

/// 주간 띠. 오늘을 가운데 두고 앞뒤 사흘을 보여 준다. 오지 않은 날은 고를 수 없다. 날짜 아래 점은 그날의 신호등이다.
struct WeekStrip: View {
    let selected: LogicalDay
    let today: LogicalDay
    var lights: [LogicalDay: TrafficLight] = [:]
    let onSelect: (LogicalDay) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(-3...3, id: \.self) { offset in
                let day = today.adding(days: offset)
                Button { onSelect(day) } label: { cell(day) }
                    .buttonStyle(.plain)
                    .disabled(day > today)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(LightText.label(DayText.long(day), lights[day]))
                    .accessibilityAddTraits(day == selected ? .isSelected : [])
            }
        }
    }

    private func cell(_ day: LogicalDay) -> some View {
        let isToday = day == today
        let isSelected = day == selected
        return VStack(spacing: Theme.Space.s1) {
            Text(DayText.weekday(day))
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textTertiary)
            Text("\(day.day)")
                .font(Theme.font(.body, isToday || isSelected ? .medium : .regular))
                .foregroundStyle(isToday ? Theme.Colors.onAccent : day > today ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
                .frame(width: Theme.Size.day, height: Theme.Size.day)
                .background(
                    Circle().fill(isToday ? Theme.Colors.accent : isSelected ? Theme.Colors.accentSoft : .clear)
                )
            LightDot(light: lights[day] ?? .empty)
        }
        .padding(.vertical, Theme.Space.s1)
        .contentShape(Rectangle())
    }
}

enum DayText {
    private static let weekdays = ["월", "화", "수", "목", "금", "토", "일"]

    static func weekday(_ day: LogicalDay) -> String {
        weekdays[day.weekday.rawValue - 1]
    }

    /// 11월 23일 월요일
    static func long(_ day: LogicalDay) -> String {
        "\(day.month)월 \(day.day)일 \(weekday(day))요일"
    }

    static func short(_ day: LogicalDay) -> String {
        "\(day.month)월 \(day.day)일"
    }
}

/// 입력창. Enter로 더하고, `~`로 시작하면 습관이 된다.
struct QuickAddField: View {
    var prompt = "할 일 추가, 습관은 ~로 시작"
    let onSubmit: (String) -> Bool
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: "plus")
                .font(.system(size: Theme.Icon.row, weight: .medium))
                .foregroundStyle(Theme.Colors.accent)
                .accessibilityHidden(true)
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.Colors.textTertiary))
                .textFieldStyle(.plain)
                .font(Theme.font(.rowTitle))
                .foregroundStyle(Theme.Colors.textPrimary)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit {
                    if onSubmit(text) { text = "" }
                    focused = true
                }
                .accessibilityLabel(prompt)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Theme.Size.rowList)
        .overlay(alignment: .top) {
            Rectangle().fill(focused ? Theme.Colors.accent : Theme.Colors.border).frame(height: Theme.Line.border)
        }
        .background(Theme.Colors.bgPane)
    }
}

/// 알림 띠. 실행 취소가 있으면 버튼을 함께 보이고, 잠시 뒤 사라진다.
struct ToastView: View {
    let toast: Toast
    let onUndo: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s4) {
            Text(toast.message)
                .font(Theme.font(.body))
                .lineLimit(2)
            if toast.undo != nil {
                Button("실행 취소", action: onUndo)
                    .buttonStyle(.plain)
                    .font(Theme.font(.body, .medium))
                    .underline()
            }
        }
        .foregroundStyle(Theme.Colors.bgPane)
        .padding(.horizontal, Theme.Space.s4)
        .frame(minHeight: Theme.Size.rowCommand)
        .background(Theme.Colors.textPrimary, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .shadow(color: Theme.Colors.shadow, radius: Theme.Shadow.raisedRadius, y: Theme.Shadow.raisedY)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
        .task(id: toast.id) {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { onDismiss() }
        }
    }
}
