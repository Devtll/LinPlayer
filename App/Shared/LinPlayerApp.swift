import SwiftUI
import SwiftData
import PersistenceKit

@main
struct LinPlayerApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    let container: ModelContainer = LinPlayerApp.makeContainer()

    var body: some Scene {
        WindowGroup {
            MainTabView()
        }
        .modelContainer(container)
        #if os(macOS)
        .windowStyle(.titleBar)
        #endif
    }

    /// 建 SwiftData 容器；若旧存储与新 schema 不兼容（开发期常见），删库重建。
    private static func makeContainer() -> ModelContainer {
        let schema = Schema(PersistenceSchema.models)
        let config = ModelConfiguration(schema: schema)
        do {
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            print("[LinPlayer] ModelContainer 创建失败，删库重建：\(error)")
            if let url = config.url as URL? {
                try? FileManager.default.removeItem(at: url)
                // 同时清理 -wal / -shm 旁文件
                try? FileManager.default.removeItem(at: url.deletingPathExtension().appendingPathExtension("store-wal"))
                try? FileManager.default.removeItem(at: url.deletingPathExtension().appendingPathExtension("store-shm"))
            }
            return try! ModelContainer(for: schema, configurations: config)
        }
    }
}
