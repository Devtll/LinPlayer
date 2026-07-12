import SwiftUI
import SwiftData
import CoreModels
import PersistenceKit

/// 资源库首页：本地文件 + 已添加的流媒体服务器卡片，支持添加与快速进入。
struct LibraryHomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\ServerConfig.lastUsedAt, order: .reverse)])
    private var servers: [ServerConfig]

    @State private var addKind: ServerKind?
    @State private var editingServer: ServerConfig?

    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 16)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                NavigationLink {
                    LocalHomeView()
                } label: {
                    LibraryCard(title: "本地文件", subtitle: "本地", systemImage: "folder.fill",
                                tint: .orange)
                }
                .buttonStyle(.plain)

                ForEach(servers) { config in
                    NavigationLink {
                        ServerBrowseView(config: config)
                    } label: {
                        ServerCardView(config: config)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button { editingServer = config } label: {
                            Label("编辑", systemImage: "pencil")
                        }
                        Button(role: .destructive) { delete(config) } label: {
                            Label("删除服务器", systemImage: "trash")
                        }
                    }
                }
            }
            .padding()
        }
        .navigationTitle("资源库")
        .toolbar {
            Menu {
                Button { addKind = .jellyfin } label: { Label("Jellyfin", systemImage: "play.square.stack") }
                Button { addKind = .emby } label: { Label("Emby", systemImage: "play.square.stack") }
            } label: {
                Label("添加服务器", systemImage: "plus")
            }
        }
        .sheet(item: $addKind) { kind in
            NavigationStack { ServerFormView(kind: kind) }
        }
        .sheet(item: $editingServer) { config in
            NavigationStack { ServerFormView(kind: config.kind, editing: config) }
        }
    }

    private func delete(_ config: ServerConfig) {
        modelContext.delete(config)
        try? modelContext.save()
    }
}

/// 通用资源卡片（本地/链接等）。
struct LibraryCard: View {
    let title: String
    let subtitle: String
    let systemImage: String
    var tint: Color = .accentColor
    var trailing: String = "未观看"

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title).font(.headline).lineLimit(1)
                Spacer()
                Image(systemName: systemImage).font(.title2).foregroundStyle(tint)
            }
            Spacer()
            HStack {
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(trailing).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(height: 120)
        .background(
            LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.06)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.08)))
    }
}

// 让 ServerKind 可用于 .sheet(item:)
extension ServerKind: Identifiable { public var id: String { rawValue } }
