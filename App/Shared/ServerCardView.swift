import SwiftUI
import CoreModels
import PersistenceKit

/// 已添加服务器的卡片。
struct ServerCardView: View {
    let config: ServerConfig

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(config.displayName).font(.headline).lineLimit(1)
                    Text(config.kind.displayName).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "play.square.stack.fill")
                    .font(.title2)
                    .foregroundStyle(tint)
            }
            Spacer()
            HStack {
                Image(systemName: "network").font(.caption2)
                Text(config.host).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text(config.lastUsedAt, format: .relative(presentation: .named))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(height: 120)
        .background(
            LinearGradient(colors: [tint.opacity(0.30), tint.opacity(0.08)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.08)))
    }

    private var tint: Color {
        switch config.kind {
        case .jellyfin: return .purple
        case .emby: return .green
        case .plex: return .yellow
        }
    }
}
