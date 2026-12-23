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
        let existed = FileManager.default.fileExists(atPath: path)
        let store = try DoloopStore(path: path, deviceID: DeviceIdentity.resolve(folder: folder, databaseExisted: existed))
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
        // 다른 폴더로 넘어가면 빈 데이터로 뜨고 그동안의 기록이 안 보이므로, 권한이 빠진 빌드는 오류로 멈춘다.
        guard let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            throw AppStoreError.missingAppGroup
        }
        return group.appendingPathComponent("Data", isDirectory: true)
        #else
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return support.appendingPathComponent("oh-my-doloop", isDirectory: true)
        #endif
    }
}

/// 이 기기에만 두는 화면·소리 설정.
enum AppSettings {
    /// 시험용 데이터 폴더로 띄운 디버그 빌드는 설정도 따로 써서, 설치된 앱의 설정을 바꾸지 않는다.
    nonisolated(unsafe) static let defaults: UserDefaults = {
        #if DEBUG
        if ProcessInfo.processInfo.environment["DOLOOP_DATA_DIR"] != nil, let test = UserDefaults(suiteName: "app.ohmydoloop.debug") { return test }
        #endif
        return .standard
    }()
}

enum AppStoreError: LocalizedError {
    case missingAppGroup

    var errorDescription: String? {
        switch self {
        case .missingAppGroup: "App Group(\(AppStore.appGroup)) 폴더를 열 수 없습니다. 서명 설정에 App Group이 들어 있는지 확인하세요"
        }
    }
}
