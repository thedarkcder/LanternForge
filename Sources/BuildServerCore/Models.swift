import Foundation

public enum ListenerState: String, Codable, Sendable {
    case running
    case stopped
}

public enum BuildStatus: String, Codable, Sendable {
    case queued
    case running
    case success
    case failure
    case rejected
}

public enum DerivedDataMode: String, Codable, Sendable {
    case perBuild = "per_build"
    case shared
}

public enum RetentionMode: String, Codable, Sendable {
    case none
    case timeBased = "time_based"
    case countBased = "count_based"
}

public struct XcodeBuildConfig: Codable, Sendable {
    public var workspace: String?
    public var project: String?
    public var scheme: String?
    public var configuration: String?
    public var sdk: String?
    public var destination: String?
    public var cleanBeforeBuild: Bool?
    public var testAfterBuild: Bool?

    public init(
        workspace: String? = nil,
        project: String? = nil,
        scheme: String? = nil,
        configuration: String? = nil,
        sdk: String? = nil,
        destination: String? = nil,
        cleanBeforeBuild: Bool? = nil,
        testAfterBuild: Bool? = nil
    ) {
        self.workspace = workspace
        self.project = project
        self.scheme = scheme
        self.configuration = configuration
        self.sdk = sdk
        self.destination = destination
        self.cleanBeforeBuild = cleanBeforeBuild
        self.testAfterBuild = testAfterBuild
    }
}

public struct BuildRequest: Codable, Sendable {
    public var repoURL: String
    public var branch: String
    public var commitSHA: String?
    public var callbackURL: String
    public var callbackSecret: String?
    public var build: XcodeBuildConfig?

    enum CodingKeys: String, CodingKey {
        case repoURL = "repo_url"
        case branch
        case commitSHA = "commit_sha"
        case callbackURL = "callback_url"
        case callbackSecret = "callback_secret"
        case build
    }

    public init(repoURL: String, branch: String, commitSHA: String? = nil, callbackURL: String, callbackSecret: String? = nil, build: XcodeBuildConfig? = nil) {
        self.repoURL = repoURL
        self.branch = branch
        self.commitSHA = commitSHA
        self.callbackURL = callbackURL
        self.callbackSecret = callbackSecret
        self.build = build
    }
}

public struct BuildJob: Sendable {
    public var id: String
    public var request: BuildRequest
    public var enqueuedAt: Date

    public init(id: String = BuildID.next(), request: BuildRequest, enqueuedAt: Date = Date()) {
        self.id = id
        self.request = request
        self.enqueuedAt = enqueuedAt
    }
}

public struct BuildRecord: Codable, Sendable {
    public var buildID: String
    public var repoURL: String
    public var branch: String
    public var commitSHA: String?
    public var status: BuildStatus
    public var exitCode: Int32
    public var startedAt: Date
    public var finishedAt: Date
    public var durationMs: Int
    public var log: String
    public var logTruncated: Bool
    public var localLogPath: String?
    public var callbackSecretEcho: String?
    public var xcode: XcodeMetadata

    enum CodingKeys: String, CodingKey {
        case buildID = "build_id"
        case repoURL = "repo_url"
        case branch
        case commitSHA = "commit_sha"
        case status
        case exitCode = "exit_code"
        case startedAt = "started_at"
        case finishedAt = "finished_at"
        case durationMs = "duration_ms"
        case log
        case logTruncated = "log_truncated"
        case localLogPath = "local_log_path"
        case callbackSecretEcho = "callback_secret_echo"
        case xcode
    }

    public init(buildID: String, repoURL: String, branch: String, commitSHA: String?, status: BuildStatus, exitCode: Int32, startedAt: Date, finishedAt: Date, durationMs: Int, log: String, logTruncated: Bool, localLogPath: String?, callbackSecretEcho: String?, xcode: XcodeMetadata) {
        self.buildID = buildID
        self.repoURL = repoURL
        self.branch = branch
        self.commitSHA = commitSHA
        self.status = status
        self.exitCode = exitCode
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.durationMs = durationMs
        self.log = log
        self.logTruncated = logTruncated
        self.localLogPath = localLogPath
        self.callbackSecretEcho = callbackSecretEcho
        self.xcode = xcode
    }
}

public struct XcodeMetadata: Codable, Sendable {
    public var xcodePath: String
    public var xcodeVersion: String
    public var sdk: String?
    public var scheme: String?
    public var configuration: String?

    enum CodingKeys: String, CodingKey {
        case xcodePath = "xcode_path"
        case xcodeVersion = "xcode_version"
        case sdk
        case scheme
        case configuration
    }
}

public struct BuildID {
    public static func next() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }
}

public struct BuildError: LocalizedError, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}
