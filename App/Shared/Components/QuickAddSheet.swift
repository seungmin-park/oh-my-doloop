#if os(iOS)
import SwiftUI

/// 키보드와 함께 올라오는 입력 시트. 더한 뒤에도 열려 있어 이어서 적을 수 있다.
struct QuickAddSheet: View {
    var prompt = "할 일 추가"
    var hint = "~로 시작하면 습관이 됩니다."
    let onSubmit: (String) -> Bool
    @State private var text = ""
    @FocusState private var focused: Bool

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: Theme.Space.s3) {
                TextField(prompt, text: $text)
                    .font(Theme.font(.popoverTitle))
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(submit)
                Button("추가", systemImage: "arrow.up", action: submit)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .disabled(isEmpty)
            }
            Text(hint)
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .padding(.horizontal, Theme.Space.s5)
        .frame(maxHeight: .infinity)
        .onAppear { focused = true }
        .presentationDetents([.height(Theme.Size.sheetAdd)])
        .presentationDragIndicator(.visible)
    }

    private func submit() {
        if onSubmit(text) { text = "" }
        focused = true
    }
}
#endif
