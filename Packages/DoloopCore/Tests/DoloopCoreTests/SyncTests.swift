import Foundation
import Testing
@testable import DoloopCore

private func tempFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("doloop-sync-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

/// 메모리에서 묶음을 주고받는 가짜 전송 수단. 올리기를 일부러 실패시킬 수 있다.
private final class MemoryTransport: SyncTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var batches: [String: SyncBatch] = [:]
    var failUploads = false

    func upload(_ batch: SyncBatch) throws {
        lock.lock()
        defer { lock.unlock() }
        if failUploads { throw CocoaError(.fileWriteUnknown) }
        batches[batch.name] = batch
    }

    func contains(batchNamed name: String) throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return batches[name] != nil
    }

    func download(excluding known: Set<String>, ownDeviceID: String) throws -> SyncDownload {
        lock.lock()
        defer { lock.unlock() }
        return SyncDownload(batches: batches.values.filter { !known.contains($0.name) && $0.deviceID != ownDeviceID }.sorted { $0.name < $1.name })
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return batches.count
    }
}

/// 두 기기가 같은 폴더로 동기화한다.
private struct Pair {
    let a: DoloopStore
    let b: DoloopStore
    let clockA: TestClock
    let clockB: TestClock
    let syncA: SyncEngine
    let syncB: SyncEngine

    init(transport: (any SyncTransport)? = nil) throws {
        let folder = try tempFolder()
        let shared = transport ?? FolderTransport(root: folder.appendingPathComponent("sync"))
        clockA = TestClock("2026-11-23 10:00")
        clockB = TestClock("2026-11-23 10:00")
        a = try makeStore(device: "mac", clock: clockA, path: folder.appendingPathComponent("a.sqlite").path)
        b = try makeStore(device: "iphone", clock: clockB, path: folder.appendingPathComponent("b.sqlite").path)
        syncA = SyncEngine(store: a, transport: shared)
        syncB = SyncEngine(store: b, transport: shared)
    }

    /// 양쪽이 서로의 기록을 모두 받을 때까지 돈다.
    func syncBoth() throws {
        _ = try syncA.run()
        _ = try syncB.run()
        _ = try syncA.run()
    }
}

@Suite("동기화")
struct SyncTests {
    @Test("한쪽에서 만든 습관과 기록이 다른 쪽에 나타난다")
    func roundTrip() throws {
        let pair = try Pair()
        let routine = try pair.a.createRoutine(RoutineDraft(title: "물 마시기", repeatRule: try daily()), startDay: day("2026-11-20"))
        try pair.a.setRoutineStatus(id: routine.id, to: .done)
        let task = try pair.a.createTask(TaskDraft(title: "장보기", dueDay: day("2026-11-23")))
        let sent = try pair.syncA.run()
        #expect(sent.sentEntries > 0)
        let received = try pair.syncB.run()
        #expect(received.receivedEntries == sent.sentEntries)
        #expect(try pair.b.routines(on: day("2026-11-23")).first?.status == .done)
        #expect(try pair.b.task(id: task.id)?.title == "장보기")

        // 다시 돌려도 새로 오가는 것이 없다.
        #expect(try pair.syncA.run() == SyncReport())
        #expect(try pair.syncB.run() == SyncReport())
    }

    @Test("오프라인에서 서로 다른 필드를 고치면 합친 뒤 둘 다 남고 두 기기가 같아진다")
    func offlineDifferentFields() throws {
        let pair = try Pair()
        let task = try pair.a.createTask(TaskDraft(title: "처음", dueDay: day("2026-11-23")))
        try pair.syncBoth()
        pair.clockA.set("2026-11-23 12:00")
        pair.clockB.set("2026-11-23 12:05")
        try pair.a.updateTask(id: task.id, TaskPatch(title: "Mac이 고친 제목"))
        try pair.b.updateTask(id: task.id, TaskPatch(note: "iPhone이 쓴 메모", weight: .heavy))
        try pair.syncBoth()
        for store in [pair.a, pair.b] {
            let merged = try #require(try store.task(id: task.id))
            #expect(merged.title == "Mac이 고친 제목")
            #expect(merged.note == "iPhone이 쓴 메모")
            #expect(merged.weight == .heavy)
        }
    }

    @Test("같은 필드를 양쪽에서 고치면 나중 것이 두 기기 모두에서 이긴다")
    func sameFieldLaterWins() throws {
        let pair = try Pair()
        let routine = try pair.a.createRoutine(RoutineDraft(title: "습관", repeatRule: try daily()), startDay: day("2026-11-20"))
        try pair.syncBoth()
        pair.clockB.set("2026-11-23 18:00")
        try pair.b.setRoutineStatus(id: routine.id, to: .rest)
        pair.clockA.set("2026-11-23 19:00")
        try pair.a.setRoutineStatus(id: routine.id, to: .done)
        // B가 먼저 받고 A가 나중에 받아도 결과가 같다.
        _ = try pair.syncB.run()
        _ = try pair.syncA.run()
        _ = try pair.syncB.run()
        #expect(try pair.a.record(ofRoutine: routine.id, on: day("2026-11-23"))?.status == .done)
        #expect(try pair.b.record(ofRoutine: routine.id, on: day("2026-11-23"))?.status == .done)
    }

    @Test("한쪽에서 지우고 다른 쪽에서 나중에 고쳐도 지운 상태가 남는다")
    func deleteThenEdit() throws {
        let pair = try Pair()
        let task = try pair.a.createTask(TaskDraft(title: "지울 일", dueDay: day("2026-11-23")))
        try pair.syncBoth()
        pair.clockA.set("2026-11-23 12:00")
        try pair.a.deleteTask(id: task.id)
        pair.clockB.set("2026-11-23 13:00")
        try pair.b.updateTask(id: task.id, TaskPatch(title: "나중에 고친 제목"))
        try pair.syncBoth()
        #expect(try pair.a.task(id: task.id) == nil)
        #expect(try pair.b.task(id: task.id) == nil)
    }

    @Test("지운 뒤 되살리면 다른 기기에서도 되살아난다")
    func restoreSyncs() throws {
        let pair = try Pair()
        let task = try pair.a.createTask(TaskDraft(title: "되살릴 일", dueDay: day("2026-11-23")))
        try pair.a.deleteTask(id: task.id)
        try pair.syncBoth()
        #expect(try pair.b.task(id: task.id) == nil)
        try pair.a.restoreTask(id: task.id)
        try pair.syncBoth()
        #expect(try pair.b.task(id: task.id)?.title == "되살릴 일")
    }

    @Test("받은 뒤 이 기기에서 고친 값은 시계가 늦어도 받은 값보다 나중이다")
    func localAfterImportWins() throws {
        let pair = try Pair()
        let task = try pair.a.createTask(TaskDraft(title: "처음", dueDay: day("2026-11-23")))
        pair.clockA.set("2026-11-23 20:00")
        try pair.a.updateTask(id: task.id, TaskPatch(title: "Mac 20시"))
        try pair.syncBoth()
        // iPhone 시계가 뒤처져 있어도 받은 기록 뒤에 고친 것이 이긴다.
        pair.clockB.set("2026-11-23 11:00")
        try pair.b.updateTask(id: task.id, TaskPatch(title: "iPhone이 나중에 고침"))
        try pair.syncBoth()
        #expect(try pair.a.task(id: task.id)?.title == "iPhone이 나중에 고침")
        #expect(try pair.b.task(id: task.id)?.title == "iPhone이 나중에 고침")
    }

    @Test("합친 두 기기의 표와 변경 기록이 서로 같다")
    func converge() throws {
        let pair = try Pair()
        let routine = try pair.a.createRoutine(RoutineDraft(title: "습관", cue: "밤", repeatRule: try daily()), startDay: day("2026-11-20"))
        try pair.syncBoth()
        pair.clockA.set("2026-11-23 12:00")
        pair.clockB.set("2026-11-23 12:00")
        try pair.a.updateRoutine(id: routine.id, RoutinePatch(title: "Mac 제목"))
        try pair.b.updateRoutine(id: routine.id, RoutinePatch(cue: "iPhone 상황"))
        try pair.b.setRoutineStatus(id: routine.id, on: day("2026-11-22"), to: .skipped)
        _ = try pair.b.createTask(TaskDraft(title: "iPhone 할 일"))
        try pair.syncBoth()
        #expect(Set(try pair.a.changeLog()) == Set(try pair.b.changeLog()))
        #expect(try pair.a.routines(on: day("2026-11-25")) == (try pair.b.routines(on: day("2026-11-25"))))
        #expect(try pair.a.undatedTasks() == (try pair.b.undatedTasks()))
        let version = try #require(try pair.a.routines(on: day("2026-11-25")).first?.version)
        #expect(version.title == "Mac 제목")
        #expect(version.cue == "iPhone 상황")
    }

    @Test("올리기가 실패하면 보낸 표시를 남기지 않고 다음에 다시 보낸다")
    func retryAfterFailure() throws {
        let transport = MemoryTransport()
        let pair = try Pair(transport: transport)
        _ = try pair.a.createTask(TaskDraft(title: "할 일"))
        transport.failUploads = true
        #expect(throws: (any Error).self) { try pair.syncA.run() }
        transport.failUploads = false
        #expect(try pair.syncA.run().sentEntries > 0)
        #expect(try pair.syncB.run().receivedEntries > 0)
        #expect(try pair.b.undatedTasks().map(\.title) == ["할 일"])
    }

    @Test("동기화 폴더를 바꾸면 지난 기록을 처음부터 다시 보낸다")
    func switchFolder() throws {
        let root = try tempFolder()
        let store = try makeStore(device: "mac", path: root.appendingPathComponent("a.sqlite").path)
        _ = try store.createTask(TaskDraft(title: "예전 일"))
        let old = FolderTransport(root: root.appendingPathComponent("old"))
        #expect(try SyncEngine(store: store, transport: old).run().sentEntries > 0)

        let fresh = FolderTransport(root: root.appendingPathComponent("new"))
        #expect(try SyncEngine(store: store, transport: fresh).run().sentEntries > 0)
        let phone = try makeStore(device: "iphone")
        _ = try SyncEngine(store: phone, transport: fresh).run()
        #expect(try phone.undatedTasks().map(\.title) == ["예전 일"])
        // 이미 보낸 폴더에서는 다시 보내지 않는다.
        #expect(try SyncEngine(store: store, transport: fresh).run().sentEntries == 0)
    }

    @Test("다른 폴더로 옮겼다가 돌아오면 그 사이 기록도 원래 폴더에 보낸다")
    func switchBack() throws {
        let root = try tempFolder()
        let store = try makeStore(device: "mac", path: root.appendingPathComponent("a.sqlite").path)
        let first = FolderTransport(root: root.appendingPathComponent("first"))
        let second = FolderTransport(root: root.appendingPathComponent("second"))
        _ = try store.createTask(TaskDraft(title: "처음 일"))
        _ = try SyncEngine(store: store, transport: first).run()
        _ = try store.createTask(TaskDraft(title: "옮긴 뒤 일"))
        _ = try SyncEngine(store: store, transport: second).run()
        _ = try SyncEngine(store: store, transport: first).run()
        let phone = try makeStore(device: "iphone")
        _ = try SyncEngine(store: phone, transport: first).run()
        #expect(Set(try phone.undatedTasks().map(\.title)) == ["처음 일", "옮긴 뒤 일"])
    }

    @Test("폴더를 바꾸면 다른 기기에서 받은 기록도 새 폴더로 보낸다")
    func switchFolderResendsReceived() throws {
        let root = try tempFolder()
        let old = FolderTransport(root: root.appendingPathComponent("old"))
        let fresh = FolderTransport(root: root.appendingPathComponent("new"))
        let oldPhone = try makeStore(device: "old-iphone")
        _ = try oldPhone.createTask(TaskDraft(title: "옛 iPhone 일"))
        _ = try SyncEngine(store: oldPhone, transport: old).run()
        let mac = try makeStore(device: "mac", path: root.appendingPathComponent("mac.sqlite").path)
        _ = try mac.createTask(TaskDraft(title: "Mac 일"))
        _ = try SyncEngine(store: mac, transport: old).run()

        // iPhone을 새로 설치해(새 id) 새 폴더를 쓴다. 옛 iPhone 기록은 Mac만 가지고 있다.
        _ = try SyncEngine(store: mac, transport: fresh).run()
        let newPhone = try makeStore(device: "new-iphone")
        _ = try SyncEngine(store: newPhone, transport: fresh).run()
        #expect(Set(try newPhone.undatedTasks().map(\.title)) == ["옛 iPhone 일", "Mac 일"])
        #expect(try SyncEngine(store: mac, transport: fresh).run().sentEntries == 0)
    }

    @Test("받기만 한 기기도 폴더를 바꾸면 받은 기록을 새 폴더로 보낸다")
    func receiveOnlyDeviceResends() throws {
        let root = try tempFolder()
        let old = FolderTransport(root: root.appendingPathComponent("old"))
        let fresh = FolderTransport(root: root.appendingPathComponent("new"))
        let mac = try makeStore(device: "mac")
        _ = try mac.createTask(TaskDraft(title: "Mac 일"))
        _ = try SyncEngine(store: mac, transport: old).run()
        let phone = try makeStore(device: "iphone", path: root.appendingPathComponent("phone.sqlite").path)
        _ = try SyncEngine(store: phone, transport: old).run()
        #expect(try phone.lastSentBatchName() == nil)

        #expect(try SyncEngine(store: phone, transport: fresh).run().sentEntries > 0)
        let tablet = try makeStore(device: "tablet")
        _ = try SyncEngine(store: tablet, transport: fresh).run()
        #expect(try tablet.undatedTasks().map(\.title) == ["Mac 일"])
    }

    @Test("다시 보낼 때는 폴더에 남은 예전 묶음과 이름이 겹치지 않는다")
    func resendUsesNewNames() throws {
        let transport = MemoryTransport()
        let mac = try makeStore(device: "mac")
        _ = try mac.createTask(TaskDraft(title: "일"))
        _ = try SyncEngine(store: mac, transport: transport).run()
        let firstName = try #require(try mac.lastSentBatchName())
        try mac.resetSent()
        _ = try SyncEngine(store: mac, transport: transport).run()
        let secondName = try #require(try mac.lastSentBatchName())
        #expect(firstName != secondName)
        #expect(secondName.hasSuffix("-r1"))
    }

    @Test("새 버전 앱이 쓴 묶음은 건너뛰고 읽지 못한 수를 알린다")
    func newerFormatReported() throws {
        let root = try tempFolder()
        let transport = FolderTransport(root: root)
        try transport.upload(SyncBatch(deviceID: "iphone", name: "iphone/000000000001-000000000001", entries: []))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("tablet"), withIntermediateDirectories: true)
        let newer = #"{"format":2,"deviceID":"tablet","name":"tablet/000000000001-000000000001","changes":[]}"#
        try Data(newer.utf8).write(to: root.appendingPathComponent("tablet/000000000001-000000000001.json"))
        let unknownKey = #"{"format":1,"deviceID":"tablet","name":"tablet/000000000002-000000000002","entries":[{"id":"x"}]}"#
        try Data(unknownKey.utf8).write(to: root.appendingPathComponent("tablet/000000000002-000000000002.json"))
        // 덜 받은 파일(온전하지 않은 JSON)은 다음에 다시 보므로 읽지 못한 것으로 세지 않는다.
        try Data(#"{"format":1,"dev"#.utf8).write(to: root.appendingPathComponent("tablet/000000000003-000000000003.json"))

        let download = try transport.download(excluding: [], ownDeviceID: "mac")
        #expect(download.batches.map(\.name) == ["iphone/000000000001-000000000001"])
        #expect(download.unreadable == ["tablet/000000000001-000000000001", "tablet/000000000002-000000000002"])

        let mac = try makeStore(device: "mac")
        let report = try SyncEngine(store: mac, transport: transport).run()
        #expect(report.unreadableBatches == 2)
        #expect(report.receivedBatches == 1)
        // 받은 것으로 적지 않아 앱을 업데이트하면 받는다.
        #expect(try SyncEngine(store: mac, transport: transport).run().unreadableBatches == 2)
    }

    @Test("같은 이름의 다른 묶음은 덮어쓰지 않고, 같은 묶음은 다시 올려도 된다")
    func noOverwrite() throws {
        let transport = FolderTransport(root: try tempFolder())
        let entry = ChangeEntry(id: "1", deviceID: "mac", timestamp: 1, entity: "task", entityID: "t", field: "title", value: .text("a"))
        let batch = SyncBatch(deviceID: "mac", name: "mac/000000000001-000000000001", entries: [entry])
        try transport.upload(batch)
        try transport.upload(batch)
        let other = SyncBatch(deviceID: "mac", name: batch.name, entries: [])
        #expect(throws: SyncError.nameCollision(batch.name)) { try transport.upload(other) }
        #expect(try transport.contains(batchNamed: batch.name))
    }

    @Test("이 앱의 제약에 맞지 않는 값은 기록만 남기고 나머지는 받는다")
    func invalidValueSkipped() throws {
        let source = try makeStore(device: "mac")
        let task = try source.createTask(TaskDraft(title: "일", weight: .light))
        var entries = try source.changeLog()
        entries.append(ChangeEntry(id: "bad", deviceID: "mac", timestamp: Int64.max / 2, entity: "task", entityID: task.id, field: "weight", value: .text("medium")))
        entries.append(ChangeEntry(id: "good", deviceID: "mac", timestamp: Int64.max / 2, entity: "task", entityID: task.id, field: "title", value: .text("고친 일")))
        let target = try makeStore(device: "iphone")
        #expect(try target.importBatch(name: "mac/1", entries: entries) == entries.count)
        let received = try #require(try target.task(id: task.id))
        #expect(received.title == "고친 일")
        #expect(received.weight == .light)
    }

    @Test("이 앱이 읽지 못하는 형식의 값은 기록만 남기고 화면은 계속 읽힌다")
    func unreadableValueSkipped() throws {
        let source = try makeStore(device: "mac")
        let task = try source.createTask(TaskDraft(title: "일", schedule: .band(.morning), dueDay: day("2026-11-23")))
        let routine = try source.createRoutine(RoutineDraft(title: "습관", repeatRule: try daily()), startDay: day("2026-11-20"))
        try source.setRoutineStatus(id: routine.id, to: .done)
        let versionID = try #require(try source.versions(ofRoutine: routine.id).first?.id)
        let recordID = try #require(try source.record(ofRoutine: routine.id, on: day("2026-11-23"))?.id)
        var entries = try source.changeLog()
        let later = Int64.max / 2
        entries += [
            ChangeEntry(id: "b1", deviceID: "mac", timestamp: later, entity: "task", entityID: task.id, field: "schedule", value: .text("dawn")),
            ChangeEntry(id: "b2", deviceID: "mac", timestamp: later, entity: "task", entityID: task.id, field: "repeat_rule", value: .text("hourly")),
            ChangeEntry(id: "b3", deviceID: "mac", timestamp: later, entity: "routine_version", entityID: versionID, field: "repeat_plan", value: .text("??")),
            ChangeEntry(id: "b4", deviceID: "mac", timestamp: later, entity: "routine_record", entityID: recordID, field: "outcome", value: .text("done:1|{}")),
        ]
        let target = try makeStore(device: "iphone")
        try target.importBatch(name: "mac/1", entries: entries)
        #expect(try target.tasks(on: day("2026-11-23")).first?.task.schedule == .band(.morning))
        #expect(try target.routines(on: day("2026-11-23")).first?.status == .done)
        #expect(try target.changeLog().count == entries.count)
    }

    @Test("받지 못한 묶음이 있어도 다른 묶음은 받고, 실패한 묶음은 다음에 다시 시도한다")
    func failedBatchDoesNotBlock() throws {
        let transport = MemoryTransport()
        let mac = try makeStore(device: "mac")
        _ = try mac.createTask(TaskDraft(title: "받을 일"))
        _ = try SyncEngine(store: mac, transport: transport).run()
        // 기기 id가 빈 기록은 변경 기록 제약에 걸려 묶음째 실패한다.
        let broken = ChangeEntry(id: "broken", deviceID: "", timestamp: 1, entity: "task", entityID: "t", field: "title", value: .text("a"))
        try transport.upload(SyncBatch(deviceID: "tablet", name: "tablet/1", entries: [broken]))
        let phone = try makeStore(device: "iphone")
        let report = try SyncEngine(store: phone, transport: transport).run()
        #expect(report.failedBatches == 1)
        #expect(report.receivedBatches == 1)
        #expect(try phone.undatedTasks().map(\.title) == ["받을 일"])
        #expect(try SyncEngine(store: phone, transport: transport).run().failedBatches == 1)
    }

    @Test("같은 묶음을 다시 넣거나 순서를 바꿔 넣어도 결과가 같다")
    func idempotentImport() throws {
        let source = try makeStore(device: "mac")
        let task = try source.createTask(TaskDraft(title: "처음"))
        try source.updateTask(id: task.id, TaskPatch(title: "둘째"))
        let log = try source.changeLog()
        let first = Array(log.prefix(3)), rest = Array(log.dropFirst(3))
        let target = try makeStore(device: "iphone")
        try target.importBatch(name: "mac/2", entries: rest)
        try target.importBatch(name: "mac/1", entries: first)
        #expect(try target.importBatch(name: "mac/1", entries: first) == 0)
        #expect(try target.importBatch(name: "mac/3", entries: log) == 0)
        #expect(try target.undatedTasks().map(\.title) == ["둘째"])
    }

    @Test("이 앱이 모르는 필드는 기록만 남기고 표에는 쓰지 않는다")
    func unknownField() throws {
        let target = try makeStore(device: "iphone")
        let entry = ChangeEntry(id: "x1", deviceID: "mac", timestamp: 1, entity: "task", entityID: "t1", field: "future_column", value: .text("값"))
        let other = ChangeEntry(id: "x2", deviceID: "mac", timestamp: 1, entity: "future_table", entityID: "t1", field: "title", value: .text("값"))
        #expect(try target.importBatch(name: "mac/1", entries: [entry, other]) == 2)
        #expect(try target.changeLog().count == 2)
    }

    @Test("값을 파일로 옮겨도 정수와 실수, 빈 값이 그대로다")
    func codableRoundTrip() throws {
        let entries = [FieldValue.null, .integer(3), .real(3), .text("글")].enumerated().map { index, value in
            ChangeEntry(id: "\(index)", deviceID: "mac", timestamp: 10, entity: "task", entityID: "t", field: "f", value: value)
        }
        let batch = SyncBatch(deviceID: "mac", name: "mac/1", entries: entries)
        let decoded = try JSONDecoder().decode(SyncBatch.self, from: JSONEncoder().encode(batch))
        #expect(decoded == batch)
    }

    @Test("폴더 전송은 자기 폴더를 읽지 않고, 받지 않은 자리 파일은 건너뛴다")
    func folderLayout() throws {
        let root = try tempFolder()
        let transport = FolderTransport(root: root)
        try transport.upload(SyncBatch(deviceID: "mac", name: "mac/000000000001-000000000002", entries: []))
        try transport.upload(SyncBatch(deviceID: "iphone", name: "iphone/000000000001-000000000001", entries: []))
        let placeholder = root.appendingPathComponent("iphone/.000000000002-000000000003.json.icloud")
        try Data().write(to: placeholder)
        let fromMac = try transport.download(excluding: [], ownDeviceID: "mac").batches
        #expect(fromMac.map(\.name) == ["iphone/000000000001-000000000001"])
        #expect(try transport.download(excluding: ["iphone/000000000001-000000000001"], ownDeviceID: "mac").batches.isEmpty)
        #expect(FolderTransport.batchFileName(".000000000002-000000000003.json.icloud") == "000000000002-000000000003")
        #expect(FolderTransport.batchFileName(".DS_Store") == nil)
    }
}
