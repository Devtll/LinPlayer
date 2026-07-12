import SwiftUI
import SwiftData
import PersistenceKit

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\ServerConfig.createdAt)])
    private var servers: [ServerConfig]

    var body: some View {
        Form {
            Section("流媒体服务器") {
                if servers.isEmpty {
                    Text("尚未添加").foregroundStyle(.secondary)
                } else {
                    ForEach(servers) { config in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(config.displayName)
                                Text("\(config.kind.displayName) · \(config.host)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                    .onDelete(perform: delete)
                }
            }

            Section("关于") {
                LabeledContent("应用", value: "LinPlayer")
                LabeledContent("版本", value: "0.1.0")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("设置")
    }

    private func delete(_ offsets: IndexSet) {
        for i in offsets { modelContext.delete(servers[i]) }
        try? modelContext.save()
    }
}
