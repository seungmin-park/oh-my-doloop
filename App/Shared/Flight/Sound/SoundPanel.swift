import AVKit
import DoloopCore
import SwiftUI

/// 비행 중 소리 고르기. 소음과 집중 음악을 통틀어 하나만 켠다.
struct SoundPanel: View {
    let flight: Flight
    let progress: FlightProgress
    @Bindable var sound = FlightSound.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.s4) {
                HStack {
                    Text("기내 소리")
                        .font(Theme.font(.popoverTitle, .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    #if os(iOS)
                    RoutePicker()
                        .frame(width: Theme.Size.touch, height: Theme.Size.touch)
                        .accessibilityLabel("소리 낼 기기 고르기")
                    #endif
                }
                HStack(spacing: Theme.Space.s3) {
                    Image(systemName: "speaker.wave.2").accessibilityHidden(true)
                    Slider(value: $sound.volume, in: 0...1) { Text("음량") }
                        .labelsHidden()
                }
                HStack {
                    Text("이륙·착륙 효과음")
                    Spacer()
                    Toggle("이륙·착륙 효과음", isOn: $sound.effects).labelsHidden().toggleStyle(.switch)
                }
                section("소음", CabinSound.allCases.filter { !$0.isMusic })
                section("집중 음악", CabinSound.allCases.filter(\.isMusic))
                if progress.phase == .paused {
                    Text("일시 정지하는 동안은 소리도 멈춥니다.")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textSecondary)
                } else if sound.choice.flightID != flight.id {
                    Text("다른 기기에서 이륙한 비행입니다. 소리를 고르면 이 기기에서도 납니다.")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textSecondary)
                } else if sound.choice.isHeld {
                    Text("듣던 소리를 끊지 않으려고 쉬고 있습니다. 소리를 고르면 바로 납니다.")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .padding(Theme.Space.s4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
        .frame(minWidth: Theme.Size.widthPass)
        #if os(macOS)
        .frame(height: Theme.Size.heightWindowMin - Theme.Size.touch)
        #endif
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func section(_ title: String, _ sounds: [CabinSound]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            Text(title)
                .font(Theme.font(.caption, .semibold))
                .foregroundStyle(Theme.Colors.textTertiary)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.s2), count: 3), spacing: Theme.Space.s2) {
                ForEach(sounds) { tile($0) }
            }
        }
    }

    private func tile(_ item: CabinSound) -> some View {
        let isOn = sound.choice.isOn(item, flight: flight.id)
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
        return Button { sound.toggle(item, flight: flight, progress: progress) } label: {
            HStack(spacing: Theme.Space.s1) {
                if isOn { Image(systemName: "checkmark").font(.system(size: Theme.Size.controlMark, weight: .semibold)).accessibilityHidden(true) }
                Text(item.title)
                    .font(Theme.font(.body, isOn ? .semibold : .regular))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: Theme.Size.touch)
            .background(isOn ? Theme.Colors.accentSoft : .clear, in: shape)
            .overlay(shape.strokeBorder(isOn ? Theme.Colors.accent : Theme.Colors.border, lineWidth: Theme.Line.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

#if os(iOS)
/// 시스템의 출력 기기 고르기 버튼.
private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor(Theme.Colors.textSecondary)
        view.activeTintColor = UIColor(Theme.Colors.accent)
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
#endif
