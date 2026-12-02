import AppKit
import SwiftUI

struct CleanupReviewButton: View {
    let title: String
    var symbol = "checklist"
    var isBasket = false
    let items: () -> [CleanupItem]

    private struct Review: Identifiable {
        let id = UUID()
        let items: [CleanupItem]
    }

    @State private var review: Review?

    var body: some View {
        Button {
            review = Review(items: AppState.compactCleanupItems(items()))
        } label: {
            Label(title, systemImage: symbol)
        }
        .sheet(item: $review) { snapshot in
            CleanupBasketView(title: title, items: snapshot.items, isBasket: isBasket)
        }
    }
}

struct CleanupBasketView: View {
    let title: String
    let items: [CleanupItem]
    let isBasket: Bool
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var skipped: Set<URL> = []

    var body: some View {
        let selected = items.filter { !skipped.contains($0.id) }
        let stagedBytes = selected.reduce(0) { $0 + $1.size }
        let higherImpactCount = selected.filter { $0.risk >= .reacquirable }.count
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title)
                        .font(.title2.bold())
                    Text("核对路径和影响。取消勾选可跳过本次移动，项目会保留在清理篮中。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("返回") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack {
                Label(
                    "本次已选 \(selected.count) 项 · 估算占用 \(ByteFormatting.string(stagedBytes))",
                    systemImage: "basket.fill"
                )
                .font(.headline)
                Spacer()
                if isBasket && !items.isEmpty {
                    Button("清空选择") {
                        state.clearStagedSelection()
                        dismiss()
                    }
                }
            }

            if items.isEmpty {
                EmptyStateView(
                    title: "待清理篮是空的",
                    message: "在应用卸载、清理建议或大文件与目录中勾选内容，它们会统一出现在这里。",
                    systemImage: "basket"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            HStack(spacing: 12) {
                                Toggle(
                                    "本次移动\(item.displayName)",
                                    isOn: Binding(
                                        get: { !skipped.contains(item.id) },
                                        set: { include in
                                            if include { skipped.remove(item.id) } else { skipped.insert(item.id) }
                                        }
                                    )
                                )
                                .labelsHidden()
                                Image(systemName: item.category.systemImage)
                                    .foregroundStyle(item.risk <= .regenerable ? Color.teal : Color.orange)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.displayName)
                                        .font(.callout.weight(.medium))
                                        .lineLimit(1)
                                    Text(item.url.path)
                                        .help(item.url.path)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                    Text(item.impact)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(ByteFormatting.string(item.size))
                                    .font(.callout.monospacedDigit())
                                CleanupRiskBadge(level: item.risk)
                                Button {
                                    QuickLookPreviewer.shared.preview(item.url)
                                } label: {
                                    Image(systemName: "eye")
                                }
                                .buttonStyle(.borderless)
                                .help("快速预览")
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                } label: {
                                    Image(systemName: "magnifyingglass")
                                }
                                .buttonStyle(.borderless)
                                .help("在 Finder 中显示")
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            Divider().padding(.leading, 50)
                        }
                    }
                }
                .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.separator.opacity(0.35))
                }
            }

            HStack {
                if higherImpactCount > 0 {
                    Label("包含 \(higherImpactCount) 个需要重新获取或可能含数据的项目", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    Label("移到废纸篓后仍占用磁盘空间", systemImage: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    state.moveReviewedItems(selected)
                    dismiss()
                } label: {
                    Label("移到废纸篓（\(ByteFormatting.string(stagedBytes))）", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(selected.isEmpty || state.isCleaning)
            }
        }
        .padding(24)
        .frame(minWidth: 720, minHeight: 520)
    }
}
