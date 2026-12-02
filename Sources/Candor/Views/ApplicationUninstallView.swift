import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ApplicationUninstallView: View {
    @EnvironmentObject private var state: AppState
    @State private var searchText = ""
    @State private var isDropTarget = false

    private var filteredApplications: [InstalledApplication] {
        guard !searchText.isEmpty else { return state.applications }
        return state.applications.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
                || ($0.bundleIdentifier?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    private var selectedItems: [CleanupItem] {
        state.relatedItems.filter { state.applicationSelection[$0.url.standardizedFileURL] != nil }
    }
    private var totalFootprint: Int64 { state.relatedItems.reduce(0) { $0 + $1.size } }
    private var relatedFootprint: Int64 {
        state.relatedItems.filter { $0.category != .application }.reduce(0) { $0 + $1.size }
    }
    private var isApplicationDataReady: Bool { state.applicationDataState.isReady }

    var body: some View {
        HSplitView {
            applicationList
                .frame(minWidth: 270, idealWidth: 300, maxWidth: 360)
            detail
                .frame(minWidth: 430, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: state.selectedApplicationID) { _ in
            state.inspectSelectedApplication()
        }
        .onChange(of: state.applications) { _ in
            selectDefaultApplicationIfNeeded()
        }
        .onAppear { selectDefaultApplicationIfNeeded() }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isDropTarget, perform: handleDrop)
        .overlay {
            if isDropTarget {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(.regularMaterial)
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.teal, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    VStack(spacing: 12) {
                        Image(systemName: "app.badge.checkmark")
                            .font(.system(size: 42))
                            .foregroundStyle(.teal)
                        Text("松开以分析这个应用")
                            .font(.title3.bold())
                        Text("会合并计算应用本体和关联资源，不会立即删除。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(18)
            }
        }
    }

    private var applicationList: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("应用卸载").font(.title2.bold())
                    Spacer()
                    Text(isApplicationDataReady ? "\(state.applications.count) 个应用" : "正在读取")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Label("按应用本体大小排列", systemImage: "arrow.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("搜索应用", text: $searchText)
                    .textFieldStyle(.roundedBorder)
            }
            .padding(18)

            Divider()

            ZStack {
                List(filteredApplications, selection: $state.selectedApplicationID) { app in
                    HStack(spacing: 11) {
                        ApplicationIcon(url: app.url, size: 36)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(app.name).font(.callout.weight(.medium)).lineLimit(1)
                            HStack(spacing: 6) {
                                Text(app.size > 0 ? "本体 \(ByteFormatting.string(app.size))" : "本体大小未知")
                                if hasDuplicateName(app) {
                                    Text("· \(applicationLocation(app))")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                    .tag(app.id)
                }
                .listStyle(.inset)

                if filteredApplications.isEmpty {
                    applicationListEmptyState
                }
            }

            Divider()
            Label("也可以把 .app 拖到窗口中分析", systemImage: "square.and.arrow.down")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(12)

        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private var applicationListEmptyState: some View {
        if !isApplicationDataReady {
            AnalysisPendingView(
                title: state.applicationDataState == .analyzing ? "正在读取应用" : "等待磁盘分析",
                message: "应用列表会在空间账本完成后自动出现。"
            )
        } else if state.applications.isEmpty {
            EmptyStateView(
                title: "没有找到第三方应用",
                message: "也可以把其他位置的 .app 拖到窗口中分析。",
                systemImage: "app.dashed"
            )
        } else {
            EmptyStateView(
                title: "没有匹配的应用",
                message: "更改搜索内容后再试。",
                systemImage: "magnifyingglass"
            )
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let application = state.selectedApplication {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 15) {
                    ApplicationIcon(url: application.url, size: 58)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(application.name).font(.title2.bold())
                        Text(application.subtitle).font(.callout).foregroundStyle(.secondary)
                        if let bundleIdentifier = application.bundleIdentifier {
                            Text(bundleIdentifier).font(.caption.monospaced()).foregroundStyle(.tertiary)
                        }
                        Text(application.url.deletingLastPathComponent().path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("在 Finder 显示") {
                        NSWorkspace.shared.activateFileViewerSelecting([application.url])
                    }
                }

                GroupBox("空间占用") {
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                        footprintRow(title: "应用本体", value: application.size, icon: "app")
                        footprintRow(title: "关联资源", value: relatedFootprint, icon: "folder.badge.gearshape")
                        Divider().gridCellColumns(3)
                        footprintRow(title: "完整占用", value: totalFootprint, icon: "sum")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                }

                HStack {
                    SelectionSummary(selected: selectedItems)
                    Spacer()
                    Button("选择推荐项") {
                        for item in state.relatedItems {
                            let recommended = item.risk <= .regenerable || item.category == .application
                            state.setApplicationItem(item, selected: recommended && canRemove(item))
                        }
                    }
                    Button("取消选择") {
                        for item in selectedItems { state.setApplicationItem(item, selected: false) }
                    }
                    Menu {
                        Button("全选（包含可能含数据）") {
                            for item in state.relatedItems {
                                state.setApplicationItem(item, selected: canRemove(item))
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                if state.isInspectingApplication {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("正在核对关联路径…").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(state.relatedItems) { item in
                        CleanupItemRow(
                            item: item,
                            selection: Binding(
                                get: { state.applicationSelection[item.url.standardizedFileURL] != nil },
                                set: { state.setApplicationItem(item, selected: $0) }
                            ))
                    }
                    .listStyle(.inset)
                }

                HStack {
                    Label("敏感数据默认不选", systemImage: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    CleanupReviewButton(title: "复核卸载项目", items: { selectedItems })
                        .buttonStyle(.borderedProminent)
                        .disabled(selectedItems.isEmpty || state.isCleaning)
                }
            }
            .padding(26)
        } else {
            if isApplicationDataReady {
                EmptyStateView(
                    title: "选择或拖入一个应用",
                    message: "Candor 会列出应用本体和能确认来源的关联文件，再合并计算完整占用。",
                    systemImage: "app.badge.checkmark"
                )
            } else {
                AnalysisPendingView(
                    title: state.applicationDataState == .analyzing ? "正在读取应用" : "等待磁盘分析",
                    message: "完成后即可查看应用本体与关联文件的完整占用。"
                )
            }
        }
    }

    private func footprintRow(title: String, value: Int64, icon: String) -> some View {
        GridRow {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 20)
            Text(title)
            Text(ByteFormatting.string(value))
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard
            let provider = providers.first(where: {
                $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
            })
        else { return false }

        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let droppedURL = item as? URL {
                url = droppedURL
            } else if let droppedURL = item as? NSURL {
                url = droppedURL as URL
            } else if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else {
                url = nil
            }

            guard let url else { return }
            Task { @MainActor in
                state.inspectApplication(at: url)
            }
        }
        return true
    }

    private func canRemove(_ item: CleanupItem) -> Bool {
        (try? DeletionService.validate(item.url)) != nil
    }

    private func selectDefaultApplicationIfNeeded() {
        guard state.selectedApplicationID == nil, let first = state.applications.first else { return }
        state.selectedApplicationID = first.id
    }

    private func hasDuplicateName(_ application: InstalledApplication) -> Bool {
        state.applications.filter {
            $0.name.compare(application.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }.count > 1
    }

    private func applicationLocation(_ application: InstalledApplication) -> String {
        let parent = application.url.deletingLastPathComponent().standardizedFileURL
        let homeApplications = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications", isDirectory: true)
            .standardizedFileURL
        if parent.path == "/Applications" { return "系统应用目录" }
        if parent == homeApplications { return "用户应用目录" }
        return parent.lastPathComponent
    }
}
