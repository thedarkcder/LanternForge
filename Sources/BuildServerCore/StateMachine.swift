import Foundation

public enum BuildQueueState: Equatable, Sendable {
    case idle
    case running(activeBuildID: String)
}

public enum BuildQueueEvent: Equatable, Sendable {
    case enqueue
    case start(buildID: String)
    case finish(buildID: String)
}

public enum BuildQueueTransitionError: Error, Equatable {
    case invalidTransition(state: BuildQueueState, event: BuildQueueEvent)
}

public struct BuildQueueStateMachine {
    public init() {}

    public func transition(from state: BuildQueueState, event: BuildQueueEvent) throws -> BuildQueueState {
        switch (state, event) {
        case (.idle, .enqueue):
            return .idle
        case (.idle, .start(let buildID)):
            return .running(activeBuildID: buildID)
        case (.running, .enqueue):
            return state
        case (.running(let activeBuildID), .finish(let buildID)) where activeBuildID == buildID:
            return .idle
        default:
            throw BuildQueueTransitionError.invalidTransition(state: state, event: event)
        }
    }
}
