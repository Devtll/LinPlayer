import Foundation
import CoreModels

/// Emby 服务器实现。复用 EmbyLikeServer 的全部逻辑。
public final class EmbyServer: EmbyLikeServer {
    public override var kind: ServerKind { .emby }
    public override var authHeaderField: String { "X-Emby-Authorization" }
}
