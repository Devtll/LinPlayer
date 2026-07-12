import Foundation
import CoreModels

/// Jellyfin 服务器实现。与 Emby 共享 EmbyLikeServer，仅在差异点 override。
public final class JellyfinServer: EmbyLikeServer {
    public override var kind: ServerKind { .jellyfin }
    public override var authHeaderField: String { "X-Emby-Authorization" }
}
