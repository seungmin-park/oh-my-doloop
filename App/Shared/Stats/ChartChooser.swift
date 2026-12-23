import SwiftUI

/// 비행 차트를 켜고 끄고, 끌어서 순서를 바꾼다.
struct ChartChooser: View {
    let model: StatsModel
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.charts) { chart in row(chart) }
                        .onMove { model.moveCharts(from: $0, to: $1) }
                } footer: {
                    Text("끌어서 순서를 바꿉니다. 이 기기에만 저장합니다.")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .navigationTitle("차트 고르기")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("완료", action: onClose) }
            }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
        #if os(macOS)
        .frame(width: Theme.Size.widthPass, height: Theme.Size.heightFlightMap)
        #else
        .presentationDetents([.medium, .large])
        #endif
    }

    private func row(_ chart: StatsModel.Chart) -> some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(Theme.Colors.textTertiary)
                .accessibilityHidden(true)
            Text(chart.title)
            Spacer()
            Toggle(chart.title, isOn: Binding(get: { !model.hidden.contains(chart) }, set: { model.setChart(chart, isShown: $0) }))
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .frame(minHeight: FlightMetrics.target)
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            Button("위로 옮기기") { model.nudge(chart, by: -1) }
            Button("아래로 옮기기") { model.nudge(chart, by: 1) }
        }
    }
}
