import DoloopCore
import SwiftUI

/// 통계: 습관별 달력 카드와 비행 차트. Mac의 본문과 iPhone의 오늘 탭이 같이 쓴다.
struct StatsView: View {
    @Bindable var model: StatsModel
    @State private var choosing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.s5) {
                Picker("통계 종류", selection: $model.tab) {
                    ForEach(StatsModel.Tab.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: Theme.Size.widthPass)
                .frame(maxWidth: .infinity)
                switch model.tab {
                case .routines: RoutineStatsView(model: model)
                case .flights: FlightStatsView(model: model)
                }
            }
            .padding(Theme.Space.s4)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.Colors.bgPane)
        .navigationTitle("통계")
        .toolbar {
            if model.tab == .flights, model.flights?.first != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button("차트 고르기", systemImage: "slider.horizontal.3") { choosing = true }
                        .tint(Theme.Colors.textPrimary)
                }
            }
        }
        .sheet(isPresented: $choosing) { ChartChooser(model: model) { choosing = false } }
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
    }
}

/// 보고 있는 기간의 이름과 앞뒤로 넘기는 버튼.
struct PeriodBar: View {
    let title: String
    let canGoBack: Bool
    let canGoForward: Bool
    var showsArrows = true
    let onBack: () -> Void
    let onForward: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            Text(title)
                .font(Theme.font(.screenTitle, .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Space.s2)
            if showsArrows {
                arrow("이전 기간", "chevron.left", isEnabled: canGoBack, action: onBack)
                arrow("다음 기간", "chevron.right", isEnabled: canGoForward, action: onForward)
            }
        }
        .frame(minHeight: FlightMetrics.target)
    }

    private func arrow(_ title: String, _ icon: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .labelStyle(.iconOnly)
                .foregroundStyle(isEnabled ? Theme.Colors.textSecondary : Theme.Colors.border)
                .frame(minWidth: FlightMetrics.target, minHeight: FlightMetrics.target)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}

extension View {
    /// 통계 카드의 테두리.
    func statCard() -> some View {
        padding(Theme.Space.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.raised).strokeBorder(Theme.Colors.border, lineWidth: Theme.Line.border))
    }
}
