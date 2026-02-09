import Foundation

public actor BuildQueue {
    private let maxDepth: Int
    private let stateMachine = BuildQueueStateMachine()
    private var state: BuildQueueState = .idle
    private var queue: [BuildJob] = []
    private var recent: [BuildRecord] = []
    private let executor: BuildExecutor

    public init(maxDepth: Int, executor: BuildExecutor) {
        self.maxDepth = maxDepth
        self.executor = executor
    }

    public func enqueue(_ request: BuildRequest) throws -> String {
        let validator = RequestValidator()
        try validator.validate(request)

        guard queue.count < maxDepth else {
            throw BuildError("Queue is full")
        }

        let job = BuildJob(request: request)
        queue.append(job)
        state = try stateMachine.transition(from: state, event: .enqueue)

        if case .idle = state {
            Task {
                await self.processNextIfNeeded()
            }
        }

        return job.id
    }

    public func clearQueue() {
        queue.removeAll()
    }

    public func queueDepth() -> Int {
        queue.count
    }

    public func activeBuildID() -> String? {
        if case .running(let id) = state {
            return id
        }
        return nil
    }

    public func recentBuilds(limit: Int = 20) -> [BuildRecord] {
        Array(recent.prefix(limit))
    }

    private func processNextIfNeeded() async {
        guard case .idle = state else {
            return
        }

        guard !queue.isEmpty else {
            return
        }

        let next = queue.removeFirst()

        do {
            state = try stateMachine.transition(from: state, event: .start(buildID: next.id))
        } catch {
            return
        }

        let result = await executor.execute(next)
        recent.insert(result, at: 0)

        do {
            state = try stateMachine.transition(from: state, event: .finish(buildID: next.id))
        } catch {
            state = .idle
        }

        await processNextIfNeeded()
    }
}
