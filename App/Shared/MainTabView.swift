import SwiftUI

/// 主框架：资源库 / 设置 标签页（后续可扩展首页、记录、搜索）。
struct MainTabView: View {
    @State private var serverManager = ServerManager()

    var body: some View {
        TabView {
            NavigationStack { HomeAggregateView() }
                .tabItem { Label("首页", systemImage: "house.fill") }

            NavigationStack { LibraryHomeView() }
                .tabItem { Label("资源库", systemImage: "square.stack.3d.up.fill") }

            NavigationStack { SettingsView() }
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
        }
        .environment(serverManager)
    }
}
