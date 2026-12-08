import DoloopCore
import Foundation
import Testing

private func tempFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("doloop-app-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

/// 메모리에서 묶음을 주고받는 가짜 전송 수단.
private final class FakeTransport: SyncTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var batches: [String: SyncBatch] = [:]
    private var failing = false

    func setFailing(_ value: Bool) {
        lock.lock()
        failing = value
        lock.unlock()
    }

    func upload(_ batch: SyncBatch) throws {
        lock.lock()
        defer { lock.unlock() }
        if failing { throw CocoaError(.fileWriteUnknown) }
        batches[batch.name] = batch
    }

    func download(excluding known: Set<String>, ownDeviceID: String) throws -> SyncDownload {
        lock.lock()
        defer { lock.unlock() }
        if failing { throw CocoaError(.fileReadUnknown) }
        return SyncDownload(batches: batches.values.filter { !known.contains($0.name) && $0.deviceID != ownDeviceID }.sorted { $0.name < $1.name })
    }

    func contains(batchNamed name: String) throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return batches[name] != nil
    }

    var uploaded: Int {
        lock.lock()
        defer { lock.unlock() }
        return batches.count
    }
}

@MainActor
private func makeController(device: String, transport: FakeTransport) throws -> (TodayModel, SyncController) {
    let store = try DoloopStore(path: nil, deviceID: device)
    let model = TodayModel(store: store)
    let defaults = UserDefaults(suiteName: "doloop-test-\(UUID().uuidString)")!
    let sync = SyncController(model: model, defaults: defaults, makeTransport: { _ in transport }, pause: .milliseconds(20))
    return (model, sync)
}

@Suite("기기 id")
struct DeviceIdentityTests {
    @Test("데이터베이스가 없으면 남아 있는 id 파일을 버리고 새로 만든다")
    func newDatabaseNewID() throws {
        let folder = try tempFolder()
        try "예전-id".write(to: folder.appendingPathComponent(DeviceIdentity.fileName), atomically: true, encoding: .utf8)
        let id = try DeviceIdentity.resolve(folder: folder, databaseExisted: false)
        #expect(id != "예전-id")
        #expect(try DeviceIdentity.resolve(folder: folder, databaseExisted: true) == id)
    }

    @Test("데이터베이스가 있으면 파일의 id를 이어 쓴다")
    func keepsFileID() throws {
        let folder = try tempFolder()
        try "파일-id".write(to: folder.appendingPathComponent(DeviceIdentity.fileName), atomically: true, encoding: .utf8)
        let defaults = UserDefaults(suiteName: "doloop-test-\(UUID().uuidString)")!
        defaults.set("설정-id", forKey: DeviceIdentity.legacyKey)
        #expect(try DeviceIdentity.resolve(folder: folder, databaseExisted: true, defaults: defaults) == "파일-id")
    }

    @Test("앞선 버전이 설정에 둔 id는 그 데이터베이스와 함께 이어 쓴다")
    func migratesLegacyID() throws {
        let folder = try tempFolder()
        let defaults = UserDefaults(suiteName: "doloop-test-\(UUID().uuidString)")!
        defaults.set("설정-id", forKey: DeviceIdentity.legacyKey)
        #expect(try DeviceIdentity.resolve(folder: folder, databaseExisted: true, defaults: defaults) == "설정-id")
        let saved = try String(contentsOf: folder.appendingPathComponent(DeviceIdentity.fileName), encoding: .utf8)
        #expect(saved == "설정-id")
    }

    @Test("id를 파일에 쓰지 못하면 열기를 실패로 처리한다")
    func writeFailureThrows() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("없는-폴더-\(UUID().uuidString)")
        #expect(throws: (any Error).self) { try DeviceIdentity.resolve(folder: missing, databaseExisted: false) }
    }
}

@MainActor
@Suite("동기화 상태")
struct SyncControllerTests {
    @Test("폴더를 고르면 바로 동기화하고, 고친 직후 잠깐 뒤 다시 보낸다")
    func chooseAndSyncSoon() async throws {
        let transport = FakeTransport()
        let (model, sync) = try makeController(device: "mac", transport: transport)
        #expect(sync.status == .notSetUp)
        sync.choose(try tempFolder())
        await sync.waitUntilIdle()
        guard case .synced = sync.status else { Issue.record("동기화되지 않음: \(sync.status)"); return }

        #expect(model.add("빨래 개기"))
        await sync.pendingSync?.value
        await sync.waitUntilIdle()
        #expect(transport.uploaded == 1)
    }

    @Test("다른 기기의 기록을 받으면 화면을 다시 읽는다")
    func reloadAfterReceive() async throws {
        let transport = FakeTransport()
        let (phoneModel, phone) = try makeController(device: "iphone", transport: transport)
        let (macModel, mac) = try makeController(device: "mac", transport: transport)
        mac.choose(try tempFolder())
        phone.choose(try tempFolder())
        await mac.waitUntilIdle()
        await phone.waitUntilIdle()
        macModel.add("Mac에서 적은 일")
        await mac.pendingSync?.value
        await mac.waitUntilIdle()
        await phone.syncNow()?.value
        #expect(phoneModel.items.map(\.title) == ["Mac에서 적은 일"])
    }

    @Test("올리기나 받기가 실패하면 오류로 표시하고 다음에 다시 시도한다")
    func failureShown() async throws {
        let transport = FakeTransport()
        let (model, sync) = try makeController(device: "mac", transport: transport)
        transport.setFailing(true)
        model.add("일")
        sync.choose(try tempFolder())
        await sync.waitUntilIdle()
        guard case .failed = sync.status else { Issue.record("오류가 표시되지 않음: \(sync.status)"); return }
        transport.setFailing(false)
        await sync.syncNow()?.value
        guard case .synced = sync.status else { Issue.record("다시 시도하지 않음: \(sync.status)"); return }
        #expect(transport.uploaded == 1)
    }

    @Test("읽지 못한 묶음이 있으면 동기화됨 대신 앱 업데이트를 알린다")
    func unreadableShown() {
        var report = SyncReport()
        report.receivedBatches = 2
        report.unreadableBatches = 1
        report.failedBatches = 1
        guard case .failed(let message) = SyncController.status(for: report) else {
            Issue.record("오류가 표시되지 않음")
            return
        }
        #expect(message.contains("업데이트"))
        report.unreadableBatches = 0
        guard case .failed(let retry) = SyncController.status(for: report) else {
            Issue.record("실패한 묶음이 표시되지 않음")
            return
        }
        #expect(retry.contains("다시 시도"))
        report.failedBatches = 0
        guard case .synced = SyncController.status(for: report) else {
            Issue.record("동기화됨이 표시되지 않음")
            return
        }
    }

    @Test("끄면 고쳐도 보내지 않는다")
    func forget() async throws {
        let transport = FakeTransport()
        let (model, sync) = try makeController(device: "mac", transport: transport)
        sync.choose(try tempFolder())
        await sync.waitUntilIdle()
        sync.forget()
        model.add("일")
        #expect(sync.pendingSync == nil || sync.status == .notSetUp)
        try await Task.sleep(for: .milliseconds(80))
        #expect(transport.uploaded == 0)
        #expect(sync.status == .notSetUp)
    }
}
