import XCTest
@testable import TVBoxCore

final class CategoryAndErrorStateTests: XCTestCase {
    func testCategoryRequestGatePreventsCrossCategoryBleed() {
        let gate = CategoryRequestGate()

        let movieToken1 = gate.beginRequest(siteKey: "site1", categoryId: "movie")
        XCTAssertTrue(gate.isValid(movieToken1))

        // Rapidly switch to anime -> movie token becomes invalid for active display
        let animeToken = gate.beginRequest(siteKey: "site1", categoryId: "anime")
        XCTAssertFalse(gate.isValid(movieToken1, requireActiveCategory: true))
        XCTAssertTrue(gate.isValid(animeToken, requireActiveCategory: true))

        // Switching back to movie increments generation -> old movieToken1 is permanently stale
        let movieToken2 = gate.beginRequest(siteKey: "site1", categoryId: "movie")
        XCTAssertFalse(gate.isValid(movieToken1, requireActiveCategory: false))
        XCTAssertTrue(gate.isValid(movieToken2, requireActiveCategory: true))

        // Switching site invalidates all previous site tokens
        let newSiteToken = gate.beginRequest(siteKey: "site2", categoryId: "movie")
        XCTAssertFalse(gate.isValid(movieToken2, requireActiveCategory: false))
        XCTAssertTrue(gate.isValid(newSiteToken, requireActiveCategory: true))
    }

    func testPlaybackErrorClassificationAndSoftwareFallbackStateMachine() {
        // Network/parse/empty errors MUST NOT offer switch engine and MUST NOT trigger software fallback
        let emptyAction = PlayerEngineRouter.decideRecovery(
            reason: .emptyURL,
            currentEngine: .avPlayer,
            currentDecodeMode: .hardware,
            hasAttemptedSoftwareFallback: false
        )
        if case .presentError(let err) = emptyAction {
            XCTAssertEqual(err.category, .networkOrParse)
            XCTAssertFalse(err.canSwitchEngine)
        } else {
            XCTFail("Empty URL must present networkOrParse error directly")
        }

        // First decoder failure under hardware mode MUST automatically fall back to VLC software decoding
        let decodeFailFirst = PlayerEngineRouter.decideRecovery(
            reason: .hardwareDecoderFailed("VTDecompressionSession error"),
            currentEngine: .avPlayer,
            currentDecodeMode: .hardware,
            hasAttemptedSoftwareFallback: false
        )
        XCTAssertEqual(decodeFailFirst, .retryWithSoftwareDecode(engine: .vlcKit))

        // After software fallback already attempted, MUST present decoderOrEngine error with canSwitchEngine = true
        let decodeFailSecond = PlayerEngineRouter.decideRecovery(
            reason: .hardwareDecoderFailed("Software decode failed"),
            currentEngine: .vlcKit,
            currentDecodeMode: .software,
            hasAttemptedSoftwareFallback: true
        )
        if case .presentError(let err) = decodeFailSecond {
            XCTAssertEqual(err.category, .decoderOrEngine)
            XCTAssertTrue(err.canSwitchEngine)
        } else {
            XCTFail("Second decode failure must present decoderOrEngine error")
        }
    }

    func testCustomLiveSourceAlwaysOverridesAndFallsBackWhenCleared() {
        let subLives = [LiveSourceDescriptor(name: "订阅直播", url: "https://sub.example.com/live.m3u")]

        // Custom URL overrides even when subscription has lives
        XCTAssertEqual(
            LiveSourceResolver.resolve(customLiveSource: "https://custom.example.com/my.m3u", subscriptionLives: subLives),
            .customURL("https://custom.example.com/my.m3u")
        )

        // Custom URL also works when subscription has NO lives
        XCTAssertEqual(
            LiveSourceResolver.resolve(customLiveSource: "https://custom.example.com/my.m3u", subscriptionLives: []),
            .customURL("https://custom.example.com/my.m3u")
        )

        // Clearing custom live source falls back to subscription lives
        XCTAssertEqual(
            LiveSourceResolver.resolve(customLiveSource: "   ", subscriptionLives: subLives),
            .subscriptionURL(subLives[0])
        )

        // Clearing custom live source with no subscription lives falls back to builtin
        XCTAssertEqual(
            LiveSourceResolver.resolve(customLiveSource: "", subscriptionLives: []),
            .builtinDefault
        )
    }

    func testAspectRatioModesAndSpeedBadgeVisibility() {
        // Strictly two non-stretching modes only
        XCTAssertEqual(AspectRatioMode.allCases, [.fit, .fill])

        // Network speed badge hidden when playing (not buffering) or speed <= 0
        let playingSnap = PlayerStatusSnapshot(isLoading: false, isBuffering: false, isPlaying: true, bytesPerSecond: 500_000)
        XCTAssertNil(playingSnap.formattedBufferingSpeed)

        let zeroSpeedBuffering = PlayerStatusSnapshot(isLoading: false, isBuffering: true, isPlaying: false, bytesPerSecond: 0)
        XCTAssertNil(zeroSpeedBuffering.formattedBufferingSpeed)

        let realBuffering = PlayerStatusSnapshot(isLoading: false, isBuffering: true, isPlaying: false, bytesPerSecond: 2_097_152)
        XCTAssertEqual(realBuffering.formattedBufferingSpeed, "2.0 MB/s")

        // Orientation check: only explicitly portrait video stays portrait
        XCTAssertTrue(PlayerStatusSnapshot(videoWidth: 1080, videoHeight: 1920).isExplicitlyPortraitVideo)
        XCTAssertFalse(PlayerStatusSnapshot(videoWidth: 1920, videoHeight: 1080).isExplicitlyPortraitVideo)
        XCTAssertFalse(PlayerStatusSnapshot(videoWidth: 0, videoHeight: 0).isExplicitlyPortraitVideo)
    }
}
