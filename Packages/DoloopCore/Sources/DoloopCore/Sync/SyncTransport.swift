import Foundation

/// 한 기기가 한 번에 보내는 기록 묶음. 이름은 기기 안에서 유일하고, 한 번 보낸 묶음은 바뀌지 않는다.
public struct SyncBatch: Codable, Hashable, Sendable {
    public static let format = 1

    public let format: Int
    public let deviceID: String
    /// 기기 id를 포함한 전체 이름. 받은 묶음을 기억하는 열쇠다.
    public let name: String
    public let entries: [ChangeEntry]

    public init(deviceID: String, name: String, entries: [ChangeEntry]) {
        format = Self.format
        self.deviceID = deviceID
        self.name = name
        self.entries = entries
    }
}

/// 다른 기기에서 가져온 묶음.
public struct SyncDownload: Sendable {
    public var batches: [SyncBatch]
    /// 이 앱이 읽지 못하는 묶음 이름(새 버전 앱이 쓴 형식 등). 앱을 업데이트해야 받을 수 있다.
    public var unreadable: [String]

    public init(batches: [SyncBatch], unreadable: [String] = []) {
        self.batches = batches
        self.unreadable = unreadable
    }
}

/// 기록 묶음을 기기 사이에 옮기는 수단. 폴더, 서버, 같은 Wi-Fi 같은 차이는 이 뒤에 숨긴다.
public protocol SyncTransport: Sendable {
    /// 이 기기의 묶음을 올린다. 같은 이름으로 다시 올려도 안전해야 한다.
    func upload(_ batch: SyncBatch) throws
    /// 다른 기기의 묶음 중 `known`에 없는 것을 가져온다. 아직 받을 수 없는 묶음은 다음에 다시 시도하도록 건너뛰고,
    /// 받았지만 이 앱이 읽지 못하는 묶음은 `unreadable`에 적는다.
    func download(excluding known: Set<String>, ownDeviceID: String) throws -> SyncDownload
    /// 그 이름의 묶음이 있는가. 마지막으로 보낸 묶음이 없으면(다른 폴더, 지워진 폴더) 처음부터 다시 보낸다.
    func contains(batchNamed name: String) throws -> Bool
}

public enum SyncError: Error, Equatable, Sendable {
    /// 같은 이름의 다른 묶음이 이미 있다. 덮어쓰면 다른 기기가 예전 기록을 잃는다.
    case nameCollision(String)
}

/// 한 번의 동기화 결과.
public struct SyncReport: Equatable, Sendable {
    public var sentEntries = 0
    public var receivedEntries = 0
    public var receivedBatches = 0
    /// 받지 못하고 다음에 다시 시도할 묶음 수.
    public var failedBatches = 0
    /// 이 앱이 읽지 못해 건너뛴 묶음 수. 앱을 업데이트해야 받는다.
    public var unreadableBatches = 0

    public init() {}
}

/// 보내기와 받기를 한 번 돈다. 보낸 표시는 올리기가 끝난 뒤에만 남겨서 중간에 끊겨도 다음에 다시 보낸다.
public struct SyncEngine: Sendable {
    public let store: DoloopStore
    public let transport: any SyncTransport

    public init(store: DoloopStore, transport: any SyncTransport) {
        self.store = store
        self.transport = transport
    }

    public func run() throws -> SyncReport {
        var report = SyncReport()
        // 마지막으로 보내거나 받은 묶음이 폴더에 없으면 다른 폴더(또는 비운 폴더)다. 가진 기록을 모두 다시 보낸다.
        if let anchor = try store.lastSentBatchName() ?? store.lastReceivedBatchName(),
           try !transport.contains(batchNamed: anchor) {
            try store.resetSent()
        }
        let round = try store.resendRound()
        while let outgoing = try store.unsentChanges() {
            var name = "\(store.deviceIdentifier)/\(Self.padded(outgoing.firstSeq))-\(Self.padded(outgoing.lastSeq))"
            if round > 0 { name += "-r\(round)" }
            try transport.upload(SyncBatch(deviceID: store.deviceIdentifier, name: name, entries: outgoing.entries))
            try store.markSent(through: outgoing.lastSeq, batchName: name)
            report.sentEntries += outgoing.entries.count
        }
        let known = try store.receivedBatchNames()
        let download = try transport.download(excluding: known, ownDeviceID: store.deviceIdentifier)
        report.unreadableBatches = download.unreadable.count
        for batch in download.batches where batch.deviceID != store.deviceIdentifier {
            guard batch.format <= SyncBatch.format else {
                report.unreadableBatches += 1
                continue
            }
            // 묶음 하나가 실패해도 다른 묶음은 받는다. 실패한 묶음은 받은 것으로 적지 않아 다음에 다시 시도한다.
            do {
                report.receivedEntries += try store.importBatch(name: batch.name, entries: batch.entries)
                report.receivedBatches += 1
            } catch {
                report.failedBatches += 1
            }
        }
        return report
    }

    /// 파일 이름이 번호 순서대로 늘어서도록 자릿수를 맞춘다.
    static func padded(_ seq: Int64) -> String {
        let text = String(seq)
        return String(repeating: "0", count: max(0, 12 - text.count)) + text
    }
}

extension ChangeEntry: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, deviceID = "device", timestamp = "ts", entity, entityID = "entityId", field, value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            deviceID: try container.decode(String.self, forKey: .deviceID),
            timestamp: try container.decode(Int64.self, forKey: .timestamp),
            entity: try container.decode(String.self, forKey: .entity),
            entityID: try container.decode(String.self, forKey: .entityID),
            field: try container.decode(String.self, forKey: .field),
            value: try container.decode(FieldValue.self, forKey: .value)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(deviceID, forKey: .deviceID)
        try container.encode(timestamp, forKey: .timestamp)
        try container.encode(entity, forKey: .entity)
        try container.encode(entityID, forKey: .entityID)
        try container.encode(field, forKey: .field)
        try container.encode(value, forKey: .value)
    }
}

/// `null`, `{"int": 1}`, `{"real": 1.5}`, `{"text": "…"}` 중 하나로 적는다. 정수와 실수를 구분해 되돌린다.
extension FieldValue: Codable {
    private enum CodingKeys: String, CodingKey { case int, real, text }

    public init(from decoder: Decoder) throws {
        if try decoder.singleValueContainer().decodeNil() {
            self = .null
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let number = try container.decodeIfPresent(Int64.self, forKey: .int) {
            self = .integer(number)
        } else if let number = try container.decodeIfPresent(Double.self, forKey: .real) {
            self = .real(number)
        } else if let text = try container.decodeIfPresent(String.self, forKey: .text) {
            self = .text(text)
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "알 수 없는 값"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .null:
            var container = encoder.singleValueContainer()
            try container.encodeNil()
        case .integer(let number):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(number, forKey: .int)
        case .real(let number):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(number, forKey: .real)
        case .text(let text):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(text, forKey: .text)
        }
    }
}
