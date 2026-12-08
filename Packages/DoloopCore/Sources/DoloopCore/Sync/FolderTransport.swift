import Foundation

/// 공유 폴더(iCloud Drive 등)로 기록 묶음을 주고받는다.
/// 기기마다 자기 하위 폴더에만 새 파일을 쓰고, 한 번 쓴 파일은 고치지 않는다. 그래서 두 기기가 같은 파일을 두고 다투지 않는다.
///
///     <폴더>/<기기 id>/<첫 번호>-<끝 번호>.json
public struct FolderTransport: SyncTransport {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public func upload(_ batch: SyncBatch) throws {
        let target = fileURL(for: batch.name)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        // 한 번 쓴 파일은 고치지 않는다. 같은 내용이면(보낸 표시 전에 끊긴 경우) 그대로 두고, 다르면 멈춘다.
        if FileManager.default.fileExists(atPath: target.path) {
            let existing = try JSONDecoder().decode(SyncBatch.self, from: coordinate(reading: target))
            guard existing == batch else { throw SyncError.nameCollision(batch.name) }
            return
        }
        let data = try JSONEncoder().encode(batch)
        try coordinate(writing: target) { url in
            try data.write(to: url, options: .atomic)
        }
    }

    public func download(excluding known: Set<String>, ownDeviceID: String) throws -> SyncDownload {
        let manager = FileManager.default
        guard manager.fileExists(atPath: root.path) else { return SyncDownload(batches: []) }
        var batches: [SyncBatch] = []
        var unreadable: [String] = []
        for device in try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey]) {
            let deviceID = device.lastPathComponent
            guard deviceID != ownDeviceID, !deviceID.hasPrefix("."),
                  (try? device.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            else { continue }
            for file in try manager.contentsOfDirectory(at: device, includingPropertiesForKeys: nil) {
                guard let base = Self.batchFileName(file.lastPathComponent) else { continue }
                let name = "\(deviceID)/\(base)"
                guard !known.contains(name) else { continue }
                let real = device.appendingPathComponent(base + ".json")
                // 아직 내려받지 않았거나 덜 받은 파일은 받기를 요청하고 다음 차례에 다시 본다.
                try? manager.startDownloadingUbiquitousItem(at: real)
                guard let data = try? coordinate(reading: real),
                      (try? JSONSerialization.jsonObject(with: data)) != nil
                else { continue }
                // 온전한 JSON인데 읽지 못하면 새 버전 앱이 쓴 형식이다. 기다려도 읽히지 않으므로 따로 알린다.
                guard let probe = try? JSONDecoder().decode(FormatProbe.self, from: data), probe.format <= SyncBatch.format,
                      let batch = try? JSONDecoder().decode(SyncBatch.self, from: data),
                      batch.name == name, batch.deviceID == deviceID
                else {
                    unreadable.append(name)
                    continue
                }
                batches.append(batch)
            }
        }
        return SyncDownload(batches: batches.sorted { $0.name < $1.name }, unreadable: unreadable.sorted())
    }

    public func contains(batchNamed name: String) throws -> Bool {
        let file = fileURL(for: name)
        let placeholder = file.deletingLastPathComponent().appendingPathComponent(".\(file.lastPathComponent).icloud")
        return FileManager.default.fileExists(atPath: file.path) || FileManager.default.fileExists(atPath: placeholder.path)
    }

    private struct FormatProbe: Decodable {
        let format: Int
    }

    func fileURL(for name: String) -> URL {
        root.appendingPathComponent(name + ".json")
    }

    /// `0001-0002.json`이나 아직 받지 않은 자리 파일 `.0001-0002.json.icloud`에서 묶음 이름을 꺼낸다.
    static func batchFileName(_ file: String) -> String? {
        var name = file
        if name.hasPrefix("."), name.hasSuffix(".icloud") {
            name = String(name.dropFirst().dropLast(".icloud".count))
        }
        guard name.hasSuffix(".json"), !name.hasPrefix(".") else { return nil }
        return String(name.dropLast(".json".count))
    }

    private func coordinate(writing url: URL, _ body: (URL) throws -> Void) throws {
        var coordinationError: NSError?
        var bodyError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { url in
            do { try body(url) } catch { bodyError = error }
        }
        if let error = coordinationError ?? bodyError { throw error }
    }

    private func coordinate(reading url: URL) throws -> Data {
        var coordinationError: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
            result = Result { try Data(contentsOf: url) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }
}
