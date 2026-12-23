import SwiftUI
import UniformTypeIdentifiers

/// 동기화 상태 한 줄. 누르면 설정을 연다.
struct SyncStatusLabel: View {
    let sync: SyncController

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            Image(systemName: Self.icon(sync.status))
                .font(.system(size: Theme.Icon.row))
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(Self.text(sync.status))
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.Colors.textTertiary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("동기화: \(Self.text(sync.status))")
    }

    static func icon(_ status: SyncController.Status) -> String {
        switch status {
        case .notSetUp: "icloud.slash"
        case .syncing: "arrow.triangle.2.circlepath.icloud"
        case .synced: "checkmark.icloud"
        case .failed: "exclamationmark.icloud"
        }
    }

    private var color: Color {
        switch sync.status {
        case .failed: Theme.Colors.statusMissed
        case .notSetUp: Theme.Colors.textTertiary
        case .syncing, .synced: Theme.Colors.accent
        }
    }

    static func text(_ status: SyncController.Status) -> String {
        switch status {
        case .notSetUp: "동기화 꺼짐"
        case .syncing: "동기화 중"
        case .synced(let date): "\(date.formatted(date: .omitted, time: .shortened)) 동기화"
        case .failed: "동기화 오류"
        }
    }
}

/// 동기화 폴더를 고르고 지금 동기화한다.
struct SyncSettingsView: View {
    let sync: SyncController
    let onClose: () -> Void
    @State private var picking = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack {
                Text("동기화").font(Theme.font(.popoverTitle, .semibold))
                Spacer()
                Button("닫기", action: onClose)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.Colors.accent)
                    .keyboardShortcut(.cancelAction)
            }
            Text("Mac과 iPhone에서 iCloud Drive의 같은 폴더를 고르면, 두 기기가 그 폴더로 기록을 주고받습니다.")
                .foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            FormRow("폴더") {
                Text(sync.folderName.map { "iCloud Drive/\($0)" } ?? "고르지 않음")
            }
            FormRow("상태") {
                VStack(alignment: .leading, spacing: Theme.Space.s1) {
                    SyncStatusLabel(sync: sync)
                    if case .failed(let message) = sync.status {
                        Text(message)
                            .font(Theme.font(.caption))
                            .foregroundStyle(Theme.Colors.statusMissed)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            HStack(spacing: Theme.Space.s4) {
                #if os(macOS)
                if !sync.isSetUp {
                    Button("iCloud Drive/Doloop 쓰기") { sync.useDefaultICloudFolder() }
                }
                #endif
                Button(sync.isSetUp ? "다른 폴더 고르기" : "폴더 고르기") { picking = true }
                if sync.isSetUp {
                    Button("지금 동기화") { sync.syncNow() }
                    Button("끄기", role: .destructive) { sync.forget() }
                        .foregroundStyle(Theme.Colors.statusMissed)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.Colors.accent)
            .font(Theme.font(.body, .semibold))
            .padding(.top, Theme.Space.s2)
        }
        .padding(Theme.Space.s5)
        .background(Theme.Colors.bgRaised)
        .font(Theme.font(.body))
        .foregroundStyle(Theme.Colors.textPrimary)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { sync.choose(url) }
        }
    }
}
