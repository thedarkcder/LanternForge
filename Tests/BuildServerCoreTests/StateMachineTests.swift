import BuildServerCore
import XCTest

final class StateMachineTests: XCTestCase {
    func testIdleStartAndFinish() throws {
        let machine = BuildQueueStateMachine()
        let running = try machine.transition(from: .idle, event: .start(buildID: "build-1"))

        XCTAssertEqual(running, .running(activeBuildID: "build-1"))

        let idle = try machine.transition(from: running, event: .finish(buildID: "build-1"))
        XCTAssertEqual(idle, .idle)
    }

    func testInvalidFinishWhenIdle() {
        let machine = BuildQueueStateMachine()

        XCTAssertThrowsError(try machine.transition(from: .idle, event: .finish(buildID: "x")))
    }

    func testInvalidFinishWrongBuildID() {
        let machine = BuildQueueStateMachine()

        XCTAssertThrowsError(try machine.transition(from: .running(activeBuildID: "a"), event: .finish(buildID: "b")))
    }
}
