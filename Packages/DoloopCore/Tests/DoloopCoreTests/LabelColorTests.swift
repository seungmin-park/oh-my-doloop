import Testing
@testable import DoloopCore

@Suite("목록·묶음 색")
struct LabelColorTests {
    @Test("새 목록과 묶음은 덜 쓴 색을 받고, 고른 색은 다른 기기로 간다")
    func colors() throws {
        let a = try makeStore(device: "mac")
        let first = try a.createList(name: "집")
        let second = try a.createList(name: "회사")
        #expect([first.color, second.color] == [1, 2])
        try a.setListColor(id: second.id, to: 1)
        #expect(try a.createList(name: "여행").color == 2)
        let group = try a.createRoutineGroup(title: "아침")
        try a.setRoutineGroupColor(id: group.id, to: 5)
        #expect(throws: DoloopError.invalidCount) { try a.setListColor(id: first.id, to: 7) }

        let b = try makeStore(device: "iphone")
        try b.importBatch(name: "1", entries: try a.changeLog())
        #expect(try b.lists() == a.lists())
        #expect(try b.routineGroups().first?.color == 5)
    }
}
