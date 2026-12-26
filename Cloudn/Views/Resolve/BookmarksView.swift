// Cloudn · SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import UIKit

struct BookmarksView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let onOpen: (Bookmark) -> Void
    @State private var renaming: Bookmark?
    @State private var newTitle = ""

    var body: some View {
        NavigationStack {
            List {
                if app.bookmarks.bookmarks.isEmpty {
                    EmptyStateCard(icon: .star, title: l10n("还没有收藏"), detail: l10n("在分享页点右上角的星标收藏")).inList()
                }
                Group {
                    ForEach(app.bookmarks.bookmarks) { b in
                        Button { onOpen(b) } label: {
                            HStack(spacing: 12) {
                                // 与解析页「最近」一致：前面是平台图标
                                if let mark = ResolveView.mark(for: b.text) {
                                    PlatformTile(mark: mark, size: 32)
                                } else {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.fillMuted).frame(width: 32, height: 32)
                                        .overlay { IconView(.link, size: 16).foregroundStyle(Color.ink) }
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(b.title).foregroundStyle(Color.ink).lineLimit(2)
                                    Text("\(l10n(b.source)) · \(b.createdAt.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: appLocale)))")
                                        .font(.caption).foregroundStyle(Color.ink3)
                                }
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) { app.bookmarks.remove([b.id]) } label: { Label(l10n("删除"), glyph: .trash) }
                                .tint(Color.swipeDestructive)
                            Button { newTitle = b.title; renaming = b } label: { Label(l10n("重命名"), glyph: .pencil) }
                                .tint(Color.swipeNeutral)
                        }
                        .contextMenu {
                            Button { Clipboard.copy(b.text); app.show(l10n("已复制链接")) } label: { Label(l10n("复制链接"), glyph: .link) }
                            Button { newTitle = b.title; renaming = b } label: { Label(l10n("重命名"), glyph: .pencil) }
                            Button(role: .destructive) { app.bookmarks.remove([b.id]) } label: { Label(l10n("删除"), glyph: .trash) }
                        }
                    }
                }
                .paperRow()
            }
            .paperList()
            .navigationTitle(l10n("收藏"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(l10n("完成")) { dismiss() } }
            }
            .alert(l10n("重命名"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField(l10n("名称"), text: $newTitle)
                Button(l10n("取消"), role: .cancel) {}
                Button(l10n("保存")) {
                    let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let r = renaming, !title.isEmpty { app.bookmarks.rename(r.id, title: title) }
                }
                .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
