import BuildServerCore
import XCTest

final class ValidationTests: XCTestCase {
    private let validator = RequestValidator()

    func testValidRequestPasses() throws {
        let request = BuildRequest(
            repoURL: "https://example.com/org/repo.git",
            branch: "main",
            callbackURL: "http://localhost:9000/callback"
        )

        XCTAssertNoThrow(try validator.validate(request))
    }

    func testInvalidRepoFails() {
        let request = BuildRequest(
            repoURL: "ftp://example.com/repo",
            branch: "main",
            callbackURL: "http://localhost:9000/callback"
        )

        XCTAssertThrowsError(try validator.validate(request))
    }

    func testEmptyBranchFails() {
        let request = BuildRequest(
            repoURL: "https://example.com/repo.git",
            branch: "   ",
            callbackURL: "http://localhost:9000/callback"
        )

        XCTAssertThrowsError(try validator.validate(request))
    }

    func testInvalidCallbackFails() {
        let request = BuildRequest(
            repoURL: "https://example.com/repo.git",
            branch: "main",
            callbackURL: "not-a-url"
        )

        XCTAssertThrowsError(try validator.validate(request))
    }
}
