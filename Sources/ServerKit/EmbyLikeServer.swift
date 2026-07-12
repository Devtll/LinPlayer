import Foundation
import CoreModels

/// Jellyfin 与 Emby 同源（Emby fork），共享绝大部分实现。
/// 子类只需 override 少数差异点（鉴权头名称、个别端点）。
open class EmbyLikeServer: MediaServer {
    public private(set) var session: ServerSession?
    public private(set) var client: HTTPClient?

    open var kind: ServerKind { .jellyfin }
    open var authHeaderField: String { "X-Emby-Authorization" }
    open var clientName: String { "LinPlayer" }

    private let deviceID = EmbyLikeServer.persistentDeviceID()

    public init() {}

    private func authorizationHeaderValue(token: String? = nil) -> String {
        var parts = [
            "MediaBrowser Client=\"\(clientName)\"",
            "Device=\"\(deviceName)\"",
            "DeviceId=\"\(deviceID)\"",
            "Version=\"1.0\"",
        ]
        if let token { parts.append("Token=\"\(token)\"") }
        return parts.joined(separator: ", ")
    }

    // MARK: Authenticate / Restore

    public func authenticate(_ credentials: ServerCredentials) async throws -> ServerSession {
        let client = HTTPClient(
            baseURL: credentials.baseURL,
            defaultHeaders: [authHeaderField: authorizationHeaderValue()]
        )

        struct AuthBody: Encodable { let Username: String; let Pw: String }
        struct AuthResponse: Decodable {
            struct User: Decodable { let Id: String }
            let AccessToken: String
            let User: User
            let ServerId: String?
        }

        let body = try JSONEncoder().encode(
            AuthBody(Username: credentials.username ?? "", Pw: credentials.password ?? "")
        )
        let resp: AuthResponse = try await client.request(.post, path: "Users/AuthenticateByName", body: body)

        let s = ServerSession(
            kind: kind,
            baseURL: credentials.baseURL,
            accessToken: resp.AccessToken,
            userID: resp.User.Id,
            serverName: resp.ServerId
        )
        applySession(s)
        return s
    }

    public func restore(session: ServerSession) {
        applySession(session)
    }

    private func applySession(_ s: ServerSession) {
        session = s
        client = HTTPClient(
            baseURL: s.baseURL,
            defaultHeaders: [authHeaderField: authorizationHeaderValue(token: s.accessToken)]
        )
    }

    // MARK: Browsing

    open func libraries() async throws -> [Library] {
        guard let client, let session else { throw ServerError.unauthorized }
        let resp: ItemsResponse = try await client.request(path: "Users/\(session.userID)/Views")
        return resp.Items.map { item in
            Library(
                id: LibraryID(item.Id),
                name: item.Name,
                kind: collectionKind(item.CollectionType),
                imageURL: imageURL(itemID: item.Id, type: "Primary", tag: item.ImageTags?["Primary"])
            )
        }
    }

    open func items(in library: Library, startIndex: Int, limit: Int) async throws -> ItemPage {
        guard let client, let session else { throw ServerError.unauthorized }
        let resp: ItemsResponse = try await client.request(
            path: "Users/\(session.userID)/Items",
            query: [
                "ParentId": library.id.rawValue,
                "Recursive": "true",
                "IncludeItemTypes": "Movie,Series",
                "SortBy": "DateLastContentAdded,DateCreated,SortName",
                "SortOrder": "Descending",
                "Fields": "PrimaryImageAspectRatio,ProductionYear,CommunityRating",
                "ImageTypeLimit": "1",
                "StartIndex": String(startIndex),
                "Limit": String(limit),
            ]
        )
        return ItemPage(items: resp.Items.map(mediaItem(from:)), total: resp.TotalRecordCount ?? resp.Items.count)
    }

    open func resumeItems() async throws -> [MediaItem] {
        guard let client, let session else { throw ServerError.unauthorized }
        let resp: ItemsResponse = try await client.request(
            path: "Users/\(session.userID)/Items/Resume",
            query: [
                "Recursive": "true",
                "MediaTypes": "Video",
                "Limit": "20",
                // UserDataLastPlayedDate：不显式请求时 UserData 不含 LastPlayedDate（跨设备统一排序依赖它）。
                "Fields": "ProductionYear,CommunityRating,UserDataLastPlayedDate",
                "ImageTypeLimit": "1",
                "EnableImageTypes": "Primary,Backdrop,Thumb",
            ]
        )
        return resp.Items.map(mediaItem(from:))
    }

    open func seasons(of seriesID: MediaID) async throws -> [MediaItem] {
        guard let client, let session else { throw ServerError.unauthorized }
        let resp: ItemsResponse = try await client.request(
            path: "Shows/\(seriesID.rawValue)/Seasons",
            query: ["UserId": session.userID, "Fields": "PrimaryImageAspectRatio"]
        )
        return resp.Items.map(mediaItem(from:))
    }

    open func episodes(of seriesID: MediaID, seasonID: MediaID) async throws -> [MediaItem] {
        guard let client, let session else { throw ServerError.unauthorized }
        let resp: ItemsResponse = try await client.request(
            path: "Shows/\(seriesID.rawValue)/Episodes",
            query: [
                "UserId": session.userID,
                "SeasonId": seasonID.rawValue,
                "Fields": "Overview,PrimaryImageAspectRatio,DateCreated,MediaSources,MediaStreams",
            ]
        )
        return resp.Items.map(mediaItem(from:))
    }

    open func latestItems(limit: Int) async throws -> [MediaItem] {
        guard let client, let session else { throw ServerError.unauthorized }
        // Items/Latest 直接返回数组（非 ItemsResponse 包裹）。
        let items: [Item] = try await client.request(
            path: "Users/\(session.userID)/Items/Latest",
            query: [
                "Limit": String(limit),
                "IncludeItemTypes": "Movie,Series",
                "GroupItems": "true",
                "Fields": "ProductionYear,CommunityRating",
                "ImageTypeLimit": "1",
                "EnableImageTypes": "Primary,Backdrop,Thumb",
            ]
        )
        return items.map(mediaItem(from:))
    }

    open func favorites() async throws -> [MediaItem] {
        guard let client, let session else { throw ServerError.unauthorized }
        let resp: ItemsResponse = try await client.request(
            path: "Users/\(session.userID)/Items",
            query: [
                "Filters": "IsFavorite",
                "Recursive": "true",
                "IncludeItemTypes": "Movie,Series",
                "SortBy": "SortName",
                "SortOrder": "Ascending",
                "Fields": "ProductionYear,CommunityRating",
                "ImageTypeLimit": "1",
                "EnableImageTypes": "Primary,Backdrop,Thumb",
            ]
        )
        return resp.Items.map(mediaItem(from:))
    }

    open func setFavorite(_ id: MediaID, _ isFavorite: Bool) async throws {
        guard let client, let session else { throw ServerError.unauthorized }
        let path = "Users/\(session.userID)/FavoriteItems/\(id.rawValue)"
        _ = try await client.requestData(isFavorite ? .post : .delete, path: path)
    }

    open func search(_ query: String) async throws -> [MediaItem] {
        guard let client, let session else { throw ServerError.unauthorized }
        let resp: ItemsResponse = try await client.request(
            path: "Users/\(session.userID)/Items",
            query: [
                "SearchTerm": query,
                "Recursive": "true",
                "IncludeItemTypes": "Movie,Series",
                "SortBy": "SortName",
                "Limit": "60",
                "Fields": "ProductionYear,CommunityRating",
                "ImageTypeLimit": "1",
                "EnableImageTypes": "Primary",
            ]
        )
        return resp.Items.map(mediaItem(from:))
    }

    open func detail(_ id: MediaID) async throws -> MediaDetail {
        guard let client, let session else { throw ServerError.unauthorized }
        let item: Item = try await client.request(
            path: "Users/\(session.userID)/Items/\(id.rawValue)",
            query: ["Fields": "Overview,Genres,ProductionYear,CommunityRating,OfficialRating,MediaSources,MediaStreams,People,DateLastMediaAdded"]
        )
        return MediaDetail(
            id: id,
            item: mediaItem(from: item),
            sources: (item.MediaSources ?? []).map(mediaSource(from:)),
            people: (item.People ?? []).map(person(from:))
        )
    }

    open func similar(_ id: MediaID) async throws -> [MediaItem] {
        guard let client, let session else { throw ServerError.unauthorized }
        let resp: ItemsResponse = try await client.request(
            path: "Items/\(id.rawValue)/Similar",
            query: [
                "UserId": session.userID,
                "Limit": "20",
                "Fields": "ProductionYear,CommunityRating",
                "ImageTypeLimit": "1",
                "EnableImageTypes": "Primary",
            ]
        )
        return resp.Items.map(mediaItem(from:))
    }

    open func streamInfo(for id: MediaID, options: StreamOptions) async throws -> StreamInfo {
        guard let session else { throw ServerError.unauthorized }

        // 先经 PlaybackInfo 拿到真实 MediaSourceId 与容器（提高直出成功率）。
        struct PBResp: Decodable {
            struct Source: Decodable {
                let Id: String?
                let Container: String?
                let TranscodingUrl: String?
            }
            let MediaSources: [Source]?
            let PlaySessionId: String?
        }
        var mediaSourceId = options.mediaSourceID ?? id.rawValue
        var container: String?
        var playSessionID: String?
        var transcodingURL: URL?
        if let client {
            if let resp: PBResp = try? await client.request(
                .post, path: "Items/\(id.rawValue)/PlaybackInfo",
                query: ["UserId": session.userID], body: Self.playbackInfoBody()
            ) {
                // 指定版本则选对应源，否则取第一个。
                let source = options.mediaSourceID.flatMap { msid in
                    resp.MediaSources?.first { $0.Id == msid }
                } ?? resp.MediaSources?.first
                if let source {
                    mediaSourceId = source.Id ?? mediaSourceId
                    container = source.Container
                    // 服务器判定需要转码（如纯杜比视界 P5，本地渲染会色偏）时返回 TranscodingUrl。
                    if let t = source.TranscodingUrl {
                        transcodingURL = URL(string: t, relativeTo: session.baseURL)?.absoluteURL
                    }
                }
                playSessionID = resp.PlaySessionId
            }
        }

        // 记录播放上下文：进度上报必须携带 MediaSourceId/PlaySessionId（Emby 缺之返回 400）。
        playbackContext = (id.rawValue, mediaSourceId, playSessionID ?? UUID().uuidString)

        if let transcodingURL {
            return StreamInfo(url: transcodingURL, isTranscoding: true, playSessionID: playSessionID)
        }

        // Direct Play：原始文件直出，编解码交给本地引擎（KSPlayer/FFmpeg）。
        var path = "Videos/\(id.rawValue)/stream"
        if let container, !container.isEmpty { path += ".\(container)" }
        var c = URLComponents(
            url: session.baseURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        )
        var query: [URLQueryItem] = [
            .init(name: "static", value: "true"),
            .init(name: "mediaSourceId", value: mediaSourceId),
            .init(name: "api_key", value: session.accessToken),
            .init(name: "deviceId", value: deviceID),
        ]
        if let playSessionID { query.append(.init(name: "PlaySessionId", value: playSessionID)) }
        c?.queryItems = query
        guard let url = c?.url else { throw ServerError.invalidResponse }
        return StreamInfo(url: url, isTranscoding: false, playSessionID: playSessionID)
    }

    /// PlaybackInfo 的 DeviceProfile：容器/编码全部直连，唯独纯杜比视界（VideoRangeType == DOVI，
    /// 即无兼容层的 Profile 5——本地 KSPlayer 渲染会色偏）要求服务器转码为 HLS。
    /// 老版本 Emby 不识别该条件时会忽略 → 保持直连（与现状一致）。
    static func playbackInfoBody() -> Data? {
        let embedFormats = ["srt", "subrip", "ass", "ssa", "pgssub", "dvdsub", "vtt", "movtext"]
        let profile: [String: Any] = [
            "MaxStreamingBitrate": 120_000_000,
            // Container 留空 = 匹配所有容器（Emby/Jellyfin 官方语义），保持现有全部直连行为。
            "DirectPlayProfiles": [
                ["Container": "", "Type": "Video"],
                ["Container": "", "Type": "Audio"],
            ],
            "TranscodingProfiles": [
                [
                    "Container": "ts", "Type": "Video", "Protocol": "hls", "Context": "Streaming",
                    "VideoCodec": "hevc,h264", "AudioCodec": "aac,ac3,eac3,mp3",
                    "MaxAudioChannels": "6",
                ],
            ],
            "CodecProfiles": [
                [
                    "Type": "Video", "Codec": "hevc,av1",
                    "Conditions": [[
                        "Condition": "NotEquals", "Property": "VideoRangeType",
                        "Value": "DOVI", "IsRequired": false,
                    ]],
                ],
            ],
            // 必须声明字幕支持，否则服务器会为烧录字幕而转码。
            "SubtitleProfiles": embedFormats.map { ["Format": $0, "Method": "Embed"] },
        ]
        return try? JSONSerialization.data(withJSONObject: ["DeviceProfile": profile])
    }

    /// 当前播放上下文（streamInfo 时记录）。上报缺 MediaSourceId/PlaySessionId 时 Emby 返回 400。
    private var playbackContext: (itemID: String, mediaSourceID: String, playSessionID: String)?

    /// 构造 PlaybackProgressInfo 请求体；上下文不匹配时用 itemID 兜底（单版本条目两者一致）。
    private func playbackBody(_ id: MediaID, position: TimeInterval?, extra: [String: Any] = [:]) -> Data? {
        let ctx = playbackContext?.itemID == id.rawValue ? playbackContext : nil
        var dict: [String: Any] = [
            "ItemId": id.rawValue,
            "MediaSourceId": ctx?.mediaSourceID ?? id.rawValue,
            "PlaySessionId": ctx?.playSessionID ?? "lin-\(id.rawValue)",
            "PlayMethod": "DirectPlay",
            "CanSeek": true,
        ]
        if let position { dict["PositionTicks"] = Int64(position * 10_000_000) }
        for (k, v) in extra { dict[k] = v }
        return try? JSONSerialization.data(withJSONObject: dict)
    }

    private func postPlayback(_ path: String, body: Data?) async {
        guard let client else { return }
        do {
            _ = try await client.requestData(.post, path: path, body: body)
        } catch {
            print("[EmbyLikeServer] 上报失败 \(path): \(error)")
        }
    }

    open func reportPlaybackStart(_ id: MediaID) async {
        await postPlayback("Sessions/Playing", body: playbackBody(id, position: 0))
    }

    open func reportPlaybackStopped(_ id: MediaID, position: TimeInterval) async {
        await postPlayback("Sessions/Playing/Stopped", body: playbackBody(id, position: position))
    }

    open func reportProgress(_ id: MediaID, position: TimeInterval, state: PlaybackState) async throws {
        await postPlayback(
            "Sessions/Playing/Progress",
            body: playbackBody(id, position: position, extra: ["IsPaused": state == .paused])
        )
    }

    open func markWatched(_ id: MediaID) async throws {
        guard let client, let session else { return }
        _ = try? await client.requestData(.post, path: "Users/\(session.userID)/PlayedItems/\(id.rawValue)")
    }

    // MARK: DTO / 映射

    struct ItemsResponse: Decodable { let Items: [Item]; let TotalRecordCount: Int? }
    struct Item: Decodable {
        let Id: String
        let Name: String
        let itemType: String?
        let CollectionType: String?
        let RunTimeTicks: Int64?
        let ProductionYear: Int?
        let PremiereDate: String?
        let DateLastMediaAdded: String?
        let DateModified: String?
        let DateCreated: String?
        let IndexNumber: Int?
        let ParentIndexNumber: Int?
        let SeriesId: String?
        let SeasonId: String?
        let SeriesName: String?
        let ImageTags: [String: String]?
        let BackdropImageTags: [String]?
        // 分集回退到剧集图片所需的父级标签
        let SeriesPrimaryImageTag: String?
        let ParentBackdropItemId: String?
        let ParentBackdropImageTags: [String]?
        let ParentThumbItemId: String?
        let ParentThumbImageTag: String?
        let UserData: UserData?
        let Overview: String?
        let Genres: [String]?
        let CommunityRating: Double?
        let OfficialRating: String?
        let MediaSources: [MediaSourceDTO]?
        let People: [PersonDTO]?

        enum CodingKeys: String, CodingKey {
            case Id, Name, CollectionType, RunTimeTicks, ProductionYear, PremiereDate, DateLastMediaAdded, DateModified, DateCreated, IndexNumber, ParentIndexNumber, ImageTags, UserData
            case SeriesId, SeasonId, SeriesName
            case SeriesPrimaryImageTag, ParentBackdropItemId, ParentBackdropImageTags, ParentThumbItemId, ParentThumbImageTag
            case BackdropImageTags, Overview, Genres, CommunityRating, OfficialRating, MediaSources, People
            case itemType = "Type"
        }
    }
    struct PersonDTO: Decodable {
        let Id: String?
        let Name: String?
        let Role: String?
        let personType: String?
        let PrimaryImageTag: String?

        enum CodingKeys: String, CodingKey {
            case Id, Name, Role, PrimaryImageTag
            case personType = "Type"
        }
    }
    struct UserData: Decodable {
        let PlayedPercentage: Double?
        let PlaybackPositionTicks: Int64?
        let Played: Bool?
        let IsFavorite: Bool?
        let LastPlayedDate: String?
    }
    struct MediaSourceDTO: Decodable {
        let Id: String?
        let Container: String?
        let Name: String?
        let Size: Int64?
        let Bitrate: Int?
        let MediaStreams: [MediaStreamDTO]?
    }
    struct MediaStreamDTO: Decodable {
        let Index: Int?
        let streamType: String?
        let Codec: String?
        let Language: String?
        let Channels: Int?
        let Width: Int?
        let Height: Int?
        let BitRate: Int?
        let RealFrameRate: Double?
        let VideoRange: String?
        let IsDefault: Bool?
        let IsExternal: Bool?
        let DisplayTitle: String?

        enum CodingKeys: String, CodingKey {
            case Index, Codec, Language, Channels, Width, Height, BitRate, RealFrameRate, VideoRange
            case IsDefault, IsExternal, DisplayTitle
            case streamType = "Type"
        }
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private static func parseDate(_ s: String?) -> Date? {
        guard let s, s.count >= 10 else { return nil }
        return dayFormatter.date(from: String(s.prefix(10)))
    }

    private static let secondFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    /// 秒级时间（如 UserData.LastPlayedDate "2026-07-12T10:23:45.1234567Z"，取前 19 位解析）。
    private static func parseDateTime(_ s: String?) -> Date? {
        guard let s, s.count >= 19 else { return nil }
        return secondFormatter.date(from: String(s.prefix(19)))
    }

    private func mediaSource(from s: MediaSourceDTO) -> MediaSource {
        MediaSource(
            id: s.Id ?? "",
            name: s.Name,
            container: s.Container,
            sizeBytes: s.Size,
            bitrate: s.Bitrate,
            streams: (s.MediaStreams ?? []).map(mediaStream(from:))
        )
    }

    private func mediaStream(from m: MediaStreamDTO) -> MediaStreamInfo {
        let kind: MediaStreamInfo.Kind
        switch m.streamType {
        case "Video": kind = .video
        case "Audio": kind = .audio
        case "Subtitle": kind = .subtitle
        default: kind = .other
        }
        return MediaStreamInfo(
            id: m.Index ?? -1,
            kind: kind,
            title: m.DisplayTitle ?? m.Language ?? m.Codec ?? "轨道",
            codec: m.Codec,
            language: m.Language,
            channels: m.Channels,
            width: m.Width,
            height: m.Height,
            bitrate: m.BitRate,
            frameRate: m.RealFrameRate,
            videoRange: m.VideoRange,
            isDefault: m.IsDefault ?? false,
            isExternal: m.IsExternal ?? false
        )
    }

    private func person(from p: PersonDTO) -> Person {
        let role: Person.Role
        switch p.personType {
        case "Actor", "GuestStar": role = .actor
        case "Director": role = .director
        case "Writer": role = .writer
        case "Producer": role = .producer
        default: role = .other
        }
        return Person(
            id: p.Id ?? UUID().uuidString,
            name: p.Name ?? "",
            character: p.Role?.isEmpty == false ? p.Role : nil,
            role: role,
            imageURL: p.PrimaryImageTag.flatMap { tag in
                p.Id.map { imageURL(itemID: $0, type: "Primary", tag: tag) } ?? nil
            }
        )
    }

    private func mediaItem(from item: Item) -> MediaItem {
        let runtime = item.RunTimeTicks.map { Double($0) / 10_000_000 }
        var watched: Double?
        if let pct = item.UserData?.PlayedPercentage { watched = pct / 100 }
        else if item.UserData?.Played == true { watched = 1 }
        let resume = item.UserData?.PlaybackPositionTicks.map { Double($0) / 10_000_000 }.flatMap { $0 > 0 ? $0 : nil }
        // 海报：自身 Primary，分集无图时回退到剧集 Primary
        let poster = item.ImageTags?["Primary"].map { imageURL(itemID: item.Id, type: "Primary", tag: $0) }
            ?? item.SeriesPrimaryImageTag.flatMap { tag in
                item.SeriesId.map { imageURL(itemID: $0, type: "Primary", tag: tag) }
            } ?? nil
        // 背景图：自身 Backdrop，分集回退到父级 Backdrop / Thumb
        let backdrop = (item.BackdropImageTags?.first).map { imageURL(itemID: item.Id, type: "Backdrop", tag: $0) }
            ?? item.ParentBackdropImageTags?.first.flatMap { tag in
                item.ParentBackdropItemId.map { imageURL(itemID: $0, type: "Backdrop", tag: tag) }
            }
            ?? item.ParentThumbImageTag.flatMap { tag in
                item.ParentThumbItemId.map { imageURL(itemID: $0, type: "Thumb", tag: tag) }
            } ?? nil
        return MediaItem(
            id: MediaID(item.Id),
            title: item.Name,
            kind: mediaKind(item.itemType),
            overview: item.Overview,
            posterURL: poster,
            backdropURL: backdrop,
            duration: runtime,
            watchedFraction: watched,
            year: item.ProductionYear,
            premiereDate: Self.parseDate(item.PremiereDate),
            updateDate: Self.parseDate(item.DateLastMediaAdded ?? item.DateModified ?? item.DateCreated),
            genres: item.Genres ?? [],
            officialRating: item.OfficialRating,
            rating: item.CommunityRating,
            isFavorite: item.UserData?.IsFavorite ?? false,
            lastPlayedDate: Self.parseDateTime(item.UserData?.LastPlayedDate),
            resumePosition: resume,
            resolution: item.MediaSources?.first.flatMap { src in
                src.MediaStreams?.first { $0.streamType == "Video" }.map(mediaStream(from:))?.resolutionLabel
            },
            sizeBytes: item.MediaSources?.first?.Size,
            index: item.IndexNumber,
            seriesID: item.SeriesId.map(MediaID.init),
            seasonID: item.SeasonId.map(MediaID.init),
            seriesName: item.SeriesName,
            parentIndex: item.ParentIndexNumber
        )
    }

    private func imageURL(itemID: String, type: String, tag: String?) -> URL? {
        guard let session else { return nil }
        var c = URLComponents(
            url: session.baseURL.appendingPathComponent("Items/\(itemID)/Images/\(type)"),
            resolvingAgainstBaseURL: false
        )
        var q: [URLQueryItem] = [
            .init(name: "maxHeight", value: "480"),
            .init(name: "quality", value: "90"),
            .init(name: "api_key", value: session.accessToken),
        ]
        if let tag { q.append(.init(name: "tag", value: tag)) }
        c?.queryItems = q
        return c?.url
    }

    private func mediaKind(_ type: String?) -> MediaKind {
        switch type {
        case "Movie": return .movie
        case "Series": return .series
        case "Season": return .season
        case "Episode": return .episode
        case "Audio": return .audio
        default: return .video
        }
    }

    private func collectionKind(_ type: String?) -> MediaKind {
        switch type {
        case "movies": return .movie
        case "tvshows": return .episode
        case "music": return .audio
        default: return .unknown
        }
    }

    // MARK: Helpers

    private var deviceName: String {
        #if os(macOS)
        return "Mac"
        #else
        return "iOS"
        #endif
    }

    private static func persistentDeviceID() -> String {
        let key = "LinPlayer.deviceID"
        if let existing = UserDefaults.standard.string(forKey: key) { return existing }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
}
