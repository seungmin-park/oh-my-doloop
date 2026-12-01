import DoloopCore
import Foundation

/// 데이터베이스 위치와 기기 id를 정해 저장소를 연다.
enum AppStore {
    /// iPhone은 위젯과 나눠 쓰도록 App Group 폴더에, Mac은 Application Support에 둔다.
    static let appGroup = "group.app.ohmydoloop"

    static func open() throws -> DoloopStore {
        let folder = try dataFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent("doloop.sqlite").path
        let store = try DoloopStore(path: path, deviceID: deviceID())
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--sample") { try Sample.fill(store) }
        #endif
        return store
    }

    private static func dataFolder() throws -> URL {
        #if DEBUG
        // 화면 확인용. 실제 데이터 대신 지정한 폴더를 쓴다.
        if let override = ProcessInfo.processInfo.environment["DOLOOP_DATA_DIR"] {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        #endif
        #if os(iOS)
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return group.appendingPathComponent("Data", isDirectory: true)
        }
        #endif
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return support.appendingPathComponent("oh-my-doloop", isDirectory: true)
    }

    /// 기기마다 한 번 만들어 두는 id. 변경 기록에 붙어 동기화 때 기기를 구분한다.
    private static func deviceID() -> String {
        let key = "deviceID"
        if let saved = UserDefaults.standard.string(forKey: key) { return saved }
        let made = UUID().uuidString
        UserDefaults.standard.set(made, forKey: key)
        return made
    }
}
