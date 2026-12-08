import DoloopCore
import Foundation
import Observation

/// iCloud Drive 폴더 동기화를 언제 돌릴지 정하고 상태를 보여 준다.
/// 앱을 켤 때, 앞으로 올 때, 고친 직후(잠깐 모아서), 켜 둔 동안 1분마다 돈다.
@MainActor @Observable
final class SyncController {
    enum Status: Equatable {
        case notSetUp
        case syncing
        case synced(Date)
        case failed(String)
    }

    private(set) var status: Status = .notSetUp
    private(set) var folderName: String?
    private let model: TodayModel
    private let defaults: UserDefaults
    private let makeTransport: @Sendable (URL) -> any SyncTransport
    private let pause: Duration
    private var folder: URL?
    private var running = false
    private var again = false
    private var pending: Task<Void, Never>?

    private static let bookmarkKey = "syncFolderBookmark"
    static let interval: Duration = .seconds(60)

    init(
        model: TodayModel,
        defaults: UserDefaults = .standard,
        makeTransport: @escaping @Sendable (URL) -> any SyncTransport = { FolderTransport(root: $0) },
        pause: Duration = .seconds(2)
    ) {
        self.model = model
        self.pause = pause
        self.defaults = defaults
        self.makeTransport = makeTransport
        restore()
        model.onLocalChange = { [weak self] in self?.syncSoon() }
    }

    var isSetUp: Bool { folder != nil }

    /// 사용자가 고른 폴더를 기억한다. iPhone은 보안 범위 북마크로 다시 켜도 같은 폴더에 들어간다.
    func choose(_ url: URL) {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try url.bookmarkData()
            defaults.set(data, forKey: Self.bookmarkKey)
            folder = url
            folderName = url.lastPathComponent
            syncNow()
        } catch {
            status = .failed("폴더를 기억하지 못했습니다: \(error.localizedDescription)")
        }
    }

    func forget() {
        defaults.removeObject(forKey: Self.bookmarkKey)
        folder = nil
        folderName = nil
        status = .notSetUp
    }

    /// 고친 직후에는 잠깐 기다렸다가 한 번에 보낸다.
    func syncSoon() {
        guard folder != nil else { return }
        pending?.cancel()
        let pause = pause
        pending = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            await self?.syncNow()?.value
        }
    }

    /// 지금 한 번 돈다. 돌고 있으면 끝난 뒤 한 번 더 돈다. 돌려준 작업을 기다리면 끝날 때까지 기다린다.
    @discardableResult
    func syncNow() -> Task<Void, Never>? {
        guard let folder else { return nil }
        if running {
            again = true
            return nil
        }
        running = true
        status = .syncing
        let store = model.store
        let makeTransport = makeTransport
        return Task {
            let result = await Task.detached(priority: .utility) {
                let granted = folder.startAccessingSecurityScopedResource()
                defer { if granted { folder.stopAccessingSecurityScopedResource() } }
                return Result { try SyncEngine(store: store, transport: makeTransport(folder)).run() }
            }.value
            running = false
            switch result {
            case .success(let report):
                status = Self.status(for: report)
                if report.receivedEntries > 0 { model.reload() }
            case .failure(let error):
                status = .failed(error.localizedDescription)
            }
            if again {
                again = false
                await syncNow()?.value
            }
        }
    }

    /// 받은 기록은 반영하되, 건너뛴 묶음이 있으면 "동기화됨" 대신 오류로 알린다.
    static func status(for report: SyncReport, at date: Date = Date()) -> Status {
        if report.unreadableBatches > 0 {
            return .failed("다른 기기의 새 버전 앱이 쓴 기록 \(report.unreadableBatches)개를 읽지 못했습니다. 이 앱을 업데이트하세요")
        }
        if report.failedBatches > 0 {
            return .failed("기록 묶음 \(report.failedBatches)개를 받지 못했습니다. 다음 동기화 때 다시 시도합니다")
        }
        return .synced(date)
    }

    /// 고친 직후 걸어 둔 동기화. 테스트에서 기다릴 때 쓴다.
    var pendingSync: Task<Void, Never>? { pending }

    /// 돌고 있는 동기화가 끝날 때까지 기다린다.
    func waitUntilIdle() async {
        while running { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// 켜 둔 동안 주기적으로 다른 기기의 기록을 받아 온다.
    func runPeriodically() async {
        syncNow()
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.interval)
            syncNow()
        }
    }

    private func restore() {
        #if DEBUG
        // 화면 확인용. 북마크 대신 지정한 폴더로 동기화한다.
        if let override = ProcessInfo.processInfo.environment["DOLOOP_SYNC_DIR"] {
            folder = URL(fileURLWithPath: override, isDirectory: true)
            folderName = folder?.lastPathComponent
            return
        }
        #endif
        guard let data = defaults.data(forKey: Self.bookmarkKey) else { return }
        do {
            var stale = false
            let url = try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale)
            folder = url
            folderName = url.lastPathComponent
            if stale { choose(url) }
        } catch {
            status = .failed("동기화 폴더를 다시 고르세요: \(error.localizedDescription)")
        }
    }

    #if os(macOS)
    /// Mac의 iCloud Drive 안 `Doloop` 폴더. 없으면 만든다.
    func useDefaultICloudFolder() {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/Doloop", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            choose(url)
        } catch {
            status = .failed("iCloud Drive에 폴더를 만들지 못했습니다: \(error.localizedDescription)")
        }
    }
    #endif
}
