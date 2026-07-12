import XCTest
@testable import CoreModels
@testable import ServerKit

final class CoreModelsTests: XCTestCase {

    func testStreamInfoProducesPlayableItem() {
        let url = URL(string: "https://example.com/stream.m3u8")!
        let info = StreamInfo(url: url, httpHeaders: ["X-Token": "abc"], isTranscoding: true)
        let item = info.playableItem(id: MediaID("42"), title: "Movie", startPosition: 30)

        XCTAssertEqual(item.url, url)
        XCTAssertEqual(item.httpHeaders["X-Token"], "abc")
        XCTAssertTrue(item.isTranscoding)
        XCTAssertEqual(item.startPosition, 30)
        XCTAssertEqual(item.title, "Movie")
    }

    func testServerFactoryReturnsMatchingKind() {
        XCTAssertEqual(MediaServerFactory.make(for: .jellyfin).kind, .jellyfin)
        XCTAssertEqual(MediaServerFactory.make(for: .emby).kind, .emby)
        XCTAssertEqual(MediaServerFactory.make(for: .plex).kind, .plex)
    }

    func testServerKindDisplayNames() {
        XCTAssertEqual(ServerKind.jellyfin.displayName, "Jellyfin")
        XCTAssertEqual(ServerKind.allCases.count, 3)
    }
}
