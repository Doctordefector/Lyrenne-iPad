import XCTest
@testable import LyrenneCore

final class CoverCropTests: XCTestCase {
    private let picture = CGSize(width: 400, height: 200)

    func testStartsOnTheCentreSquare() {
        XCTAssertEqual(CoverCrop().square(picture), CGRect(x: 100, y: 0, width: 200, height: 200))
    }

    func testThePictureFollowsTheFingerAndStopsAtItsEdges() {
        XCTAssertEqual(CoverCrop().panned(10, 0, view: 100, picture).square(picture).minX, 80, accuracy: 0.01)
        XCTAssertEqual(CoverCrop().panned(9999, 9999, view: 100, picture).square(picture).minX, 0, accuracy: 0.01)
        XCTAssertEqual(CoverCrop().panned(-9999, 0, view: 100, picture).square(picture).minX, 200, accuracy: 0.01)
    }

    func testZoomingOutInACornerComesBackInside() {
        let out = CoverCrop().zoomed(to: 4, picture).panned(9999, 9999, view: 100, picture).zoomed(to: 0.1, picture)
        XCTAssertEqual(out.zoom, 1)
        XCTAssertEqual(out.square(picture).origin.x, 0, accuracy: 0.01)
        XCTAssertEqual(out.square(picture).origin.y, 0, accuracy: 0.01)
    }
}

final class PlaylistEditTests: XCTestCase {
    func testOnlyARefusedAccountFieldIsSentAgainWithoutIt() {
        XCTAssertTrue(InnerTube.refusesOnBehalf(["error": ["code": 400, "status": "INVALID_ARGUMENT"]]))
        XCTAssertFalse(InnerTube.refusesOnBehalf(["error": ["code": 401, "status": "UNAUTHENTICATED"]]))
        XCTAssertFalse(InnerTube.refusesOnBehalf(["error": ["code": 400, "status": "FAILED_PRECONDITION"]]))
        XCTAssertFalse(InnerTube.refusesOnBehalf(["status": "STATUS_SUCCEEDED"]))
    }

    func testAnotherAccountIsAskedAgain() {
        defer { InnerTube.dataSyncId = nil; InnerTube.onBehalfRejected = false }
        InnerTube.dataSyncId = "one"
        InnerTube.onBehalfRejected = true
        InnerTube.dataSyncId = "one"
        XCTAssertTrue(InnerTube.onBehalfRejected)
        InnerTube.dataSyncId = "two"
        XCTAssertFalse(InnerTube.onBehalfRejected)
    }

    func testTheCoverRequestNamesTheImageYouTubeAsksFor() throws {
        let body = InnerTube.coverBody("VLPLx", blob: "b")
        XCTAssertEqual(body["playlistId"] as? String, "PLx")
        let action = try XCTUnwrap((body["actions"] as? [[String: Any]])?.first)
        let added = try XCTUnwrap(action["addedCustomThumbnail"] as? [String: Any])
        XCTAssertEqual(added["playlistScottyEncryptedBlobId"] as? String, "b")
        XCTAssertEqual(added["imageKey"] as? [String: String],
                       ["name": "studio_square_thumbnail", "type": "PLAYLIST_IMAGE_TYPE_CUSTOM_THUMBNAIL"])
    }

    func testTheNewCoverIsReadFromTheAnswer() {
        let url = "https://i.ytimg.com/pl_c/PLx/studio_square_thumbnail.jpg?sqp=a&rs=b"
        let answer: [String: Any] = ["newHeader": ["musicEditablePlaylistDetailHeaderRenderer": ["header": ["musicResponsiveHeaderRenderer":
            ["thumbnail": ["musicThumbnailRenderer": ["thumbnail": ["thumbnails": [["url": url]]]]]]]]]]
        XCTAssertEqual(InnerTube.newCover(answer)?.absoluteString, url)
        XCTAssertTrue(InnerTube.isCustomCover(InnerTube.newCover(answer)))
        XCTAssertEqual(sized(InnerTube.newCover(answer), 600)?.absoluteString, url, "a signed link is never rewritten")
        XCTAssertNil(InnerTube.newCover([:]))
    }

    func testSuggestionsUnderAPlaylistAreNotItsSongs() {
        func row(_ id: String) -> [String: Any] { ["musicResponsiveListItemRenderer": ["playlistItemData": ["videoId": id]]] }
        let page: [String: Any] = ["contents": [
            ["musicPlaylistShelfRenderer": ["contents": [row("mine")]]],
            ["musicShelfRenderer": ["contents": [row("suggested")], "continuations": [["nextContinuationData": ["continuation": "more suggestions"]]]]],
        ]]
        XCTAssertEqual(InnerTube.find("musicResponsiveListItemRenderer", in: InnerTube.songList(page)).compactMap(InnerTube.song(fromListItem:)).map(\.id), ["mine"])
        XCTAssertNil(InnerTube.continuationToken(in: InnerTube.songList(page)))
        let album: [String: Any] = ["contents": [["musicShelfRenderer": ["contents": [row("a"), row("b")]]]]]
        XCTAssertEqual(InnerTube.find("musicResponsiveListItemRenderer", in: InnerTube.songList(album)).count, 2)
    }
}
