import Foundation

/// 이 기기의 id를 정한다. 변경 기록에 붙어 동기화 때 기기를 구분한다.
/// 데이터베이스 옆 파일에 둬서 데이터베이스와 함께 생기고 사라진다. 데이터베이스만 새로 시작했는데 예전 id를 쓰면
/// 기록 파일 이름이 겹치고 자기 예전 기록도 되찾지 못한다.
enum DeviceIdentity {
    static let fileName = "device-id"
    static let legacyKey = "deviceID"

    /// - Parameters:
    ///   - databaseExisted: 열기 전에 데이터베이스 파일이 있었는가. 없었으면 남아 있는 id를 버리고 새로 만든다.
    ///   - defaults: 앞선 버전이 id를 두던 설정. 그 데이터베이스를 이어 쓰면 id도 이어 쓴다.
    static func resolve(folder: URL, databaseExisted: Bool, defaults: UserDefaults = .standard) throws -> String {
        let file = folder.appendingPathComponent(fileName)
        if databaseExisted {
            if let saved = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !saved.isEmpty {
                return saved
            }
            if let previous = defaults.string(forKey: legacyKey), !previous.isEmpty {
                try previous.write(to: file, atomically: true, encoding: .utf8)
                return previous
            }
        }
        let made = UUID().uuidString
        try made.write(to: file, atomically: true, encoding: .utf8)
        return made
    }
}
