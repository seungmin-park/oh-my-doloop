import DoloopCore
import SwiftUI
import UniformTypeIdentifiers

/// Mac 사이드바: 오늘, 수집함, 폴더와 목록, 태그, 완료, 휴지통.
/// 할 일을 목록·수집함에 끌어 놓으면 옮기고, 태그에 놓으면 태그를 붙인다. 목록을 폴더에 놓으면 폴더에 넣는다.
struct MacSidebar: View {
    @Bindable var model: TodayModel
    @State private var naming: Naming?
    @State private var name = ""
    @State private var importing = false

    /// 이름을 받는 창. 새로 만들기와 이름 바꾸기에 쓴다.
    enum Naming: Identifiable {
        case newList(folderID: String?)
        case newFolder
        case renameList(String)
        case renameFolder(String)
        case renameTag(String)

        var id: String {
            switch self {
            case .newList(let folder): "newList:\(folder ?? "")"
            case .newFolder: "newFolder"
            case .renameList(let id): "list:\(id)"
            case .renameFolder(let id): "folder:\(id)"
            case .renameTag(let id): "tag:\(id)"
            }
        }

        var title: String {
            switch self {
            case .newList: "새 목록"
            case .newFolder: "새 폴더"
            case .renameList, .renameFolder, .renameTag: "이름 바꾸기"
            }
        }
    }

    var body: some View {
        List {
            row(.today, icon: "sun.max", title: "오늘", count: model.place == .today ? model.openCount : nil)
            row(.calendar, icon: "calendar", title: "캘린더", count: nil)
            row(.flight, icon: "airplane", title: "비행", count: nil, note: model.flights.active == nil ? nil : "비행 중")
            row(.run, icon: "play.circle", title: "루틴 실행", count: nil, note: model.runs.run == nil ? nil : "실행 중")
            row(.closing, icon: "moon", title: "하루 마감", count: nil, note: model.closing.isClosed ? "마침" : nil)
            row(.inbox, icon: "tray", title: "수집함", count: model.listCounts[""])
                .dropDestination(for: String.self) { items, _ in drop(items, toList: nil) }

            sectionHeader("목록") {
                Button("새 목록") { ask(.newList(folderID: nil)) }
                Button("새 폴더") { ask(.newFolder) }
                Divider()
                Button("할 일 백업(CSV) 가져오기…") { importing = true }
            }
            .dropDestination(for: String.self) { items, _ in dropLists(items, toFolder: nil) }

            ForEach(model.folders) { folder in
                DisclosureGroup {
                    ForEach(model.lists.filter { $0.folderID == folder.id }) { list in listRow(list) }
                } label: {
                    Label {
                        Text(folder.name).font(Theme.font(.body))
                    } icon: {
                        Image(systemName: "folder").foregroundStyle(Theme.Colors.textSecondary)
                    }
                        .dropDestination(for: String.self) { items, _ in dropLists(items, toFolder: folder.id) }
                        .contextMenu {
                            Button("이 폴더에 새 목록") { ask(.newList(folderID: folder.id)) }
                            Button("이름 바꾸기") { ask(.renameFolder(folder.id), current: folder.name) }
                            Button("폴더 지우기", role: .destructive) { model.deleteFolder(folder.id) }
                        }
                }
                .listRowInsets(EdgeInsets())
            }
            ForEach(model.lists.filter { $0.folderID == nil }) { list in listRow(list) }

            if !model.tags.isEmpty {
                sectionHeader("태그", menu: nil)
                ForEach(model.tags) { tag in
                    row(.tag(tag.id), icon: "number", title: tag.name, count: nil)
                        .dropDestination(for: String.self) { items, _ in drop(items, toTag: tag.id) }
                        .contextMenu {
                            Button("이름 바꾸기") { ask(.renameTag(tag.id), current: tag.name) }
                            Button("태그 지우기", role: .destructive) { model.deleteTag(tag.id) }
                        }
                }
            }

            Spacer().frame(height: Theme.Space.s3).listRowSeparator(.hidden)
            row(.completed, icon: "checkmark.circle", title: "완료", count: nil)
            row(.trash, icon: "trash", title: "휴지통", count: nil)
                .dropDestination(for: String.self) { items, _ in
                    let ids = items.compactMap(TaskDrag.taskID)
                    ids.forEach(model.deleteTask)
                    return !ids.isEmpty
                }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.bgWindow)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            if case .success(let url) = result { model.importTaskBackup(from: url) }
        }
        .alert(naming?.title ?? "", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("이름", text: $name)
            Button("취소", role: .cancel) { naming = nil }
            Button("저장") { save() }
        }
    }

    // MARK: 행

    private func row(_ place: Place, icon: String, title: String, count: Int?, note: String? = nil, tint: Color? = nil) -> some View {
        let isActive = model.place == place
        return Button { model.show(place: place) } label: {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: icon)
                    .font(.system(size: Theme.Icon.row))
                    .foregroundStyle(tint ?? (isActive ? Theme.Colors.accent : Theme.Colors.textSecondary))
                    .frame(width: Theme.Icon.sidebar)
                    .accessibilityHidden(true)
                Text(title)
                    .font(Theme.font(.body, isActive ? .semibold : .regular))
                    .lineLimit(1)
                Spacer()
                if let note {
                    Text(note)
                        .font(Theme.font(.caption, .semibold))
                        .foregroundStyle(Theme.Colors.accent)
                }
                if let count, count > 0 {
                    Text("\(count)")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .accessibilityLabel("\(count)개")
                }
            }
            .frame(height: Theme.Size.rowSidebar)
            .padding(.horizontal, Theme.Space.s2)
            .background(isActive ? Theme.Colors.accentSoft : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.Colors.textPrimary)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }

    private func listRow(_ list: TaskList) -> some View {
        row(.list(list.id), icon: "list.bullet", title: list.name, count: model.listCounts[list.id], tint: list.color.map(Theme.Colors.label))
            .draggable(TaskDrag.list(list.id))
            .dropDestination(for: String.self) { items, _ in
                drop(items, toList: list.id) || reorder(items, before: list)
            }
            .contextMenu {
                Button("이름 바꾸기") { ask(.renameList(list.id), current: list.name) }
                LabelColorMenu(color: list.color) { model.setListColor(list.id, to: $0) }
                Menu("폴더로 옮기기") {
                    Button("폴더 밖으로") { model.moveList(list.id, toFolder: nil) }
                    ForEach(model.folders) { folder in
                        Button(folder.name) { model.moveList(list.id, toFolder: folder.id) }
                    }
                }
                Divider()
                Button("목록 지우기", role: .destructive) { model.deleteList(list.id) }
            }
    }

    private func sectionHeader(_ title: String, menu: (() -> AnyView)?) -> some View {
        HStack {
            Text(title)
                .font(Theme.font(.caption, .semibold))
                .foregroundStyle(Theme.Colors.textTertiary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let menu {
                Menu { menu() } label: {
                    Image(systemName: "plus")
                        .font(.system(size: Theme.Icon.row))
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("목록이나 폴더 만들기")
            }
        }
        .padding(.top, Theme.Space.s3)
        .padding(.horizontal, Theme.Space.s2)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
    }

    private func sectionHeader<Items: View>(_ title: String, @ViewBuilder _ items: @escaping () -> Items) -> some View {
        sectionHeader(title, menu: { AnyView(items()) })
    }

    // MARK: 끌어 놓기

    private func drop(_ items: [String], toList listID: String?) -> Bool {
        let ids = items.compactMap(TaskDrag.taskID)
        for id in ids { model.moveTask(id, toList: listID) }
        return !ids.isEmpty
    }

    private func drop(_ items: [String], toTag tagID: String) -> Bool {
        let ids = items.compactMap(TaskDrag.taskID)
        for id in ids { model.setTags(Set(model.taskTags[id] ?? []).union([tagID]), for: id) }
        return !ids.isEmpty
    }

    private func dropLists(_ items: [String], toFolder folderID: String?) -> Bool {
        let ids = items.compactMap(TaskDrag.listID)
        for id in ids { model.moveList(id, toFolder: folderID) }
        return !ids.isEmpty
    }

    /// 목록을 다른 목록 위에 놓으면 그 앞으로 옮기고 같은 폴더에 넣는다.
    private func reorder(_ items: [String], before target: TaskList) -> Bool {
        let ids = items.compactMap(TaskDrag.listID).filter { $0 != target.id }
        for id in ids { model.moveList(id, toFolder: target.folderID, before: target.id) }
        return !ids.isEmpty
    }

    // MARK: 이름

    private func ask(_ request: Naming, current: String = "") {
        name = current
        naming = request
    }

    private func save() {
        let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { naming = nil }
        guard !text.isEmpty, let naming else { return }
        switch naming {
        case .newList(let folderID): model.createList(text, in: folderID)
        case .newFolder: model.createFolder(text)
        case .renameList(let id): model.renameList(id, to: text)
        case .renameFolder(let id): model.renameFolder(id, to: text)
        case .renameTag(let id): model.renameTag(id, to: text)
        }
    }
}
