/// 고치는 중인 글. 사용자가 실제로 바꿨을 때만 저장해서, 커서만 두었던 칸이 다른 기기에서 고친 값을 덮어쓰지 않게 한다.
struct TextDraft: Equatable {
    private(set) var saved: String
    var text: String

    init(_ saved: String) {
        self.saved = saved
        text = saved
    }

    /// 저장된 값이 밖에서 바뀌었다. 고치지 않은 칸만 새 값을 따른다.
    mutating func update(saved new: String) {
        if text == saved { text = new }
        saved = new
    }

    /// 저장할 글. 바꾸지 않았으면 `nil`이다.
    mutating func commit() -> String? {
        guard text != saved else { return nil }
        saved = text
        return text
    }
}
