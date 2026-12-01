import XCTest
@testable import PulseBar

final class ReleaseNotesTests: XCTestCase {
    func testParsesGeneratedReleaseBody() {
        let body = """
        ## PulseBar 1.5.1

        Changes since `v1.5.0`:

        - Merge pull request #3 from Hevarh1/battery-green (d6bb8ed)
        - Color the Battery tile green (fe50517)
        - Show **watts** in the `Battery` tile (0123abc)

        ---

        In PulseBar: **Settings → Updates → Check Now** (or wait for the automatic check), then **Install**.
        """

        XCTAssertEqual(ReleaseNotes.parse(body), [
            "Color the Battery tile green",
            "Show watts in the Battery tile",
        ])
    }

    func testFallsBackToPlainText() {
        let body = "## PulseBar 2.0\n\nA big redesign.\n\n---\n\nIn PulseBar: **Settings → Updates**"
        XCTAssertEqual(ReleaseNotes.parse(body), ["A big redesign."])
    }

    func testEmptyBodyHasNoNotes() {
        XCTAssertEqual(ReleaseNotes.parse(""), [])
        XCTAssertEqual(ReleaseNotes.parse("- No commit messages available for this range."), [])
    }
}
