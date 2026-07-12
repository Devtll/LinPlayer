import SwiftUI
import PersistenceKit

/// 最近播放列表的一行：缩略图 + 续播角标 + 标题 + 状态。
struct RecentRow: View {
    let record: PlaybackProgress

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 4) {
                Text(record.title.isEmpty ? "未命名" : record.title)
                    .font(.headline)
                    .lineLimit(2)
                Text(statusText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "play.circle.fill")
                .font(.title2)
                .foregroundStyle(.tint)
        }
        .padding(.vertical, 4)
    }

    private var thumbnail: some View {
        ZStack(alignment: .bottom) {
            Group {
                if let data = record.thumbnailData, let image = ImageData.image(data) {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Color.gray.opacity(0.25)
                        Image(systemName: "film").foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 120, height: 68)
            .clipped()

            // 续播进度角标
            if record.fraction > 0, !record.isFinished {
                GeometryReader { geo in
                    Rectangle()
                        .fill(.tint)
                        .frame(width: geo.size.width * record.fraction, height: 3)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .frame(height: 3)
            }
        }
        .frame(width: 120, height: 68)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.1)))
    }

    private var statusText: String {
        if record.isFinished { return "已看完" }
        if record.position > 1, record.duration > 0 {
            return "看到 \(timeString(record.position)) · 还剩 \(timeString(record.duration - record.position))"
        }
        return "未开始"
    }

    private func timeString(_ t: TimeInterval) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        let total = Int(t)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
