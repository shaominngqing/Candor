import SwiftUI

struct SafeCleanupView: View {
    private enum Scope: String, CaseIterable {
        case suggested = "建议处理"
        case review = "需核对"
        case excluded = "已排除"
    }

    // Keep rules with different consequences separate, even under the same directory.
    private struct Rule: Hashable {
        let root: URL
        let category: CleanupCategory
        let risk: CleanupRiskLevel
        let impact: String

        var title: String {
            switch (root.lastPathComponent, category) {
            case ("Logs", .log): "清理旧诊断日志"
            case ("Caches", .cache): "清理应用缓存"
            case ("DerivedData", .cache): "清理 Xcode 构建缓存"
            case ("caches", .cache) where root.deletingLastPathComponent().lastPathComponent == ".gradle":
                "清理 Gradle 构建缓存"
            case ("Downloads", .personalFile): "检查下载的安装文件"
            default: "\(root.lastPathComponent) · \(category.rawValue)"
            }
        }

        init(_ item: CleanupItem) {
            root = item.url.deletingLastPathComponent()
            category = item.category
            risk = item.risk
            impact = item.impact
        }
    }

    @EnvironmentObject private var state: AppState
    @State private var scope = Scope.suggested
    @State private var category: CleanupCategory?
    @State private var risk: CleanupRiskLevel?
    @State private var expanded: Set<Rule> = []

    private var visibleItems: [CleanupItem] {
        state.safeCleanupItems.filter { item in
            if let category, category != item.category { return false }
            if let risk, risk != item.risk { return false }
            if state.isCleanupItemExcluded(item) { return scope == .excluded }
            return scope == (item.isIncluded(in: .recommended) ? .suggested : .review)
        }
    }

    var body: some View {
        let groups = Dictionary(grouping: visibleItems, by: Rule.init)
            .map { (rule: $0.key, items: $0.value, bytes: $0.value.reduce(0) { $0 + $1.size }) }
            .sorted {
                if $0.rule.risk != $1.rule.risk { return $0.rule.risk < $1.rule.risk }
                if $0.bytes != $1.bytes { return $0.bytes > $1.bytes }
                return $0.items[0].url.path < $1.items[0].url.path
            }
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "清理建议", subtitle: "按来源查看清理影响，展开一组可核对每个文件。")
            HStack {
                Picker("建议范围", selection: $scope) {
                    ForEach(Scope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
                Spacer()
                filterMenu
                Button {
                    state.loadSafeCleanupIfNeeded(force: true)
                } label: {
                    Label("重新检查", systemImage: "arrow.clockwise")
                }
                .disabled(state.isScanning || state.isScanningSafeCleanup)
            }

            if state.isScanning || state.isScanningSafeCleanup {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(state.isScanning ? state.scanPhase : "正在核对清理建议…")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }

            if groups.isEmpty {
                VStack {
                    Spacer()
                    EmptyStateView(title: emptyTitle, message: emptyMessage, systemImage: "tray")
                    if category != nil || risk != nil {
                        Button("清除筛选") {
                            category = nil
                            risk = nil
                        }
                    } else if scope == .excluded && !state.excludedCleanupPaths.isEmpty {
                        Button("取消全部排除") { state.resetCleanupExclusions() }
                    } else if state.cleanupDataState.isReady && scope != .excluded {
                        Button("查看大文件与目录") { state.selectedSection = .largeItems }
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                List(groups, id: \.rule) { group in
                    DisclosureGroup(
                        isExpanded: Binding(
                            get: { expanded.contains(group.rule) },
                            set: { open in
                                if open { expanded.insert(group.rule) } else { expanded.remove(group.rule) }
                            }
                        )
                    ) {
                        ForEach(group.items) { item in
                            CleanupItemRow(
                                item: item,
                                selection: Binding(
                                    get: { state.isSafeCleanupItemSelected(item) },
                                    set: { state.setSafeCleanupItems([item], selected: $0) }
                                ),
                                isExcluded: scope == .excluded,
                                onToggleExclusion: { state.toggleCleanupExclusion(item) }
                            )
                        }
                    } label: {
                        let selectedCount = group.items.filter(state.isSafeCleanupItemSelected).count
                        HStack(spacing: 12) {
                            Image(systemName: group.rule.category.systemImage)
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.rule.title)
                                    .font(.headline)
                                Text(group.rule.impact).font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 4) {
                                Text(ByteFormatting.string(group.bytes)).monospacedDigit()
                                Text(
                                    selectedCount == 0
                                        ? "\(group.items.count) 项" : "已选 \(selectedCount)/\(group.items.count) 项"
                                )
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            if scope == .suggested {
                                Button(selectedCount == group.items.count ? "取消整组" : "选择整组") {
                                    state.setSafeCleanupItems(group.items, selected: selectedCount != group.items.count)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }
                .listStyle(.inset)
            }

            Divider()
            HStack {
                SelectionSummary(selected: state.selectedSafeCleanupItems)
                Spacer()
                Menu("批量选择") {
                    Text("替换整个建议页的选择")
                    ForEach(CleanupLevel.allCases) { level in
                        Button("\(level.title)（\(ByteFormatting.string(state.cleanupBytes(for: level)))）") {
                            state.applyCleanupLevel(level)
                        }
                    }
                    Divider()
                    Button("取消全部建议选择") { state.clearSafeCleanupSelection() }
                }
                .fixedSize()
                .disabled(!state.cleanupDataState.isReady)
                .help("按规则替换整个建议页的选择，包含其他标签页")
                CleanupReviewButton(title: "复核所选建议", items: { state.selectedSafeCleanupItems })
                    .buttonStyle(.borderedProminent)
                    .disabled(state.selectedSafeCleanupItems.isEmpty || state.isCleaning)
            }
        }
        .padding(28)
        .task(id: state.isScanning) {
            if !state.isScanning { state.loadSafeCleanupIfNeeded() }
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("类型", selection: $category) {
                Text("全部类型").tag(Optional<CleanupCategory>.none)
                ForEach(CleanupCategory.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }
            Picker("影响", selection: $risk) {
                Text("全部等级").tag(Optional<CleanupRiskLevel>.none)
                ForEach(CleanupRiskLevel.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
            if scope == .excluded && !state.excludedCleanupPaths.isEmpty {
                Button("取消全部排除") { state.resetCleanupExclusions() }
            }
        } label: {
            Label(category?.rawValue ?? risk?.title ?? "筛选", systemImage: "line.3.horizontal.decrease.circle")
        }
        .fixedSize()
    }

    private var emptyTitle: String {
        if !state.cleanupDataState.isReady { return "等待扫描结果" }
        if category != nil || risk != nil { return "没有符合筛选条件的项目" }
        switch scope {
        case .suggested: return "当前没有符合建议规则的项目"
        case .review: return "没有需要额外核对的项目"
        case .excluded: return "本次扫描没有已排除的项目"
        }
    }

    private var emptyMessage: String {
        if !state.cleanupDataState.isReady { return "完成磁盘分析后会自动检查缓存和日志。" }
        if category != nil || risk != nil { return "可以清除筛选查看此页的全部项目。" }
        if scope == .excluded { return "在项目菜单中选择“始终排除此项目”，即可从清理建议中排除该路径。" }
        return "你也可以在大文件与目录中查看其他空间占用。"
    }
}
