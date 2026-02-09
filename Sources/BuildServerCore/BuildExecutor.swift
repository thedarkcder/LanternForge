import Foundation

public struct ListenerStatusResponse: Codable, Sendable {
    public let listener: String
    public let activeBuildID: String?
    public let queueDepth: Int

    enum CodingKeys: String, CodingKey {
        case listener
        case activeBuildID = "active_build_id"
        case queueDepth = "queue_depth"
    }
}

public struct QueueAcceptance: Codable, Sendable {
    public let buildID: String
    public let status: String

    enum CodingKeys: String, CodingKey {
        case buildID = "build_id"
        case status
    }
}

public actor BuildExecutor {
    private let config: ServerConfig
    private let storage: BuildStorage
    private let callbackClient: CallbackClient

    public init(config: ServerConfig) {
        self.config = config
        self.storage = BuildStorage(config: config)
        self.callbackClient = CallbackClient()
    }

    public func execute(_ job: BuildJob) async -> BuildRecord {
        let startedAt = Date()

        do {
            let paths = try storage.preparePaths(for: job.id)
            let buildConfig = mergedBuildConfig(job.request.build)

            var fullLog = ""
            fullLog += try runGitSteps(job: job, paths: paths)
            fullLog += try runBuild(job: job, paths: paths, buildConfig: buildConfig)

            let record = try await finalizeRecord(
                status: .success,
                exitCode: 0,
                job: job,
                startedAt: startedAt,
                fullLog: fullLog,
                paths: paths,
                buildConfig: buildConfig
            )
            return record
        } catch {
            let fallbackPaths = try? storage.preparePaths(for: job.id)
            let failLog = "Build failed: \(error.localizedDescription)\n"

            let record = (try? await finalizeRecord(
                status: .failure,
                exitCode: 1,
                job: job,
                startedAt: startedAt,
                fullLog: failLog,
                paths: fallbackPaths,
                buildConfig: mergedBuildConfig(job.request.build)
            )) ?? fallbackRecord(for: job, startedAt: startedAt, error: error)

            return record
        }
    }

    private func mergedBuildConfig(_ requestConfig: XcodeBuildConfig?) -> XcodeBuildConfig {
        var merged = config.defaultBuild
        if let requestConfig {
            merged.workspace = requestConfig.workspace ?? merged.workspace
            merged.project = requestConfig.project ?? merged.project
            merged.scheme = requestConfig.scheme ?? merged.scheme
            merged.configuration = requestConfig.configuration ?? merged.configuration
            merged.sdk = requestConfig.sdk ?? merged.sdk
            merged.destination = requestConfig.destination ?? merged.destination
            merged.cleanBeforeBuild = requestConfig.cleanBeforeBuild ?? merged.cleanBeforeBuild
            merged.testAfterBuild = requestConfig.testAfterBuild ?? merged.testAfterBuild
        }
        return merged
    }

    private func runGitSteps(job: BuildJob, paths: BuildPaths) throws -> String {
        var output = ""

        let clone = try ProcessRunner.run([
            "/usr/bin/git", "clone", "--branch", job.request.branch, "--single-branch", job.request.repoURL, paths.repoRoot.path
        ])
        output += formatCommandResult(clone)
        guard clone.exitCode == 0 else {
            throw BuildError("git clone failed")
        }

        if let commitSHA = job.request.commitSHA, !commitSHA.isEmpty {
            let checkout = try ProcessRunner.run([
                "/usr/bin/git", "checkout", commitSHA
            ], in: paths.repoRoot)
            output += formatCommandResult(checkout)
            guard checkout.exitCode == 0 else {
                throw BuildError("git checkout \(commitSHA) failed")
            }
        }

        if config.updateSubmodules {
            let submodule = try ProcessRunner.run([
                "/usr/bin/git", "submodule", "update", "--init", "--recursive"
            ], in: paths.repoRoot)
            output += formatCommandResult(submodule)
            guard submodule.exitCode == 0 else {
                throw BuildError("git submodule update failed")
            }
        }

        return output
    }

    private func runBuild(job: BuildJob, paths: BuildPaths, buildConfig: XcodeBuildConfig) throws -> String {
        guard buildConfig.workspace != nil || buildConfig.project != nil else {
            throw BuildError("Either workspace or project must be configured")
        }

        guard let scheme = buildConfig.scheme, !scheme.isEmpty else {
            throw BuildError("Build scheme is required")
        }

        var command = ["/usr/bin/xcrun", "xcodebuild"]

        if let workspace = buildConfig.workspace {
            command += ["-workspace", workspace]
        }

        if let project = buildConfig.project {
            command += ["-project", project]
        }

        command += ["-scheme", scheme]

        if let configuration = buildConfig.configuration {
            command += ["-configuration", configuration]
        }

        if let sdk = buildConfig.sdk {
            command += ["-sdk", sdk]
        }

        if let destination = buildConfig.destination {
            command += ["-destination", destination]
        }

        command += ["-derivedDataPath", paths.derivedDataPath.path]

        if buildConfig.cleanBeforeBuild == true {
            command.append("clean")
        }

        command.append(buildConfig.testAfterBuild == true ? "test" : "build")

        let result = try ProcessRunner.run(command, in: paths.repoRoot)
        guard result.exitCode == 0 else {
            throw BuildError("xcodebuild failed\n\(formatCommandResult(result))")
        }

        return formatCommandResult(result)
    }

    private func formatCommandResult(_ result: ProcessResult) -> String {
        let cmd = result.command.joined(separator: " ")
        return "\n$ \(cmd)\n\(result.output)\n[exit \(result.exitCode)]\n"
    }

    private func finalizeRecord(
        status: BuildStatus,
        exitCode: Int32,
        job: BuildJob,
        startedAt: Date,
        fullLog: String,
        paths: BuildPaths?,
        buildConfig: XcodeBuildConfig
    ) async throws -> BuildRecord {
        let finishedAt = Date()
        let durationMs = Int(finishedAt.timeIntervalSince(startedAt) * 1000)

        let maxBytes = max(1, config.maxLogSizeKB) * 1024
        let fullData = Data(fullLog.utf8)
        let logTruncated = fullData.count > maxBytes
        let callbackLog: String

        if logTruncated {
            callbackLog = String(data: fullData.prefix(maxBytes), encoding: .utf8) ?? ""
        } else {
            callbackLog = fullLog
        }

        let xcodeMetadata = xcodeMetadata(from: buildConfig)
        let record = BuildRecord(
            buildID: job.id,
            repoURL: job.request.repoURL,
            branch: job.request.branch,
            commitSHA: job.request.commitSHA,
            status: status,
            exitCode: exitCode,
            startedAt: startedAt,
            finishedAt: finishedAt,
            durationMs: durationMs,
            log: callbackLog,
            logTruncated: logTruncated,
            localLogPath: paths?.logsPath.path,
            callbackSecretEcho: job.request.callbackSecret,
            xcode: xcodeMetadata
        )

        if let paths {
            try? storage.persistLog(fullLog, at: paths.logsPath)
            try? storage.persistMetadata(record, at: paths.metadataPath)
            storage.applyRetentionPolicy()
        }

        await callbackClient.post(record, callbackURLString: job.request.callbackURL, callbackSecret: job.request.callbackSecret)
        return record
    }

    private func xcodeMetadata(from config: XcodeBuildConfig) -> XcodeMetadata {
        let xcodePath = (try? ProcessRunner.run(["/usr/bin/xcode-select", "-p"]).output.trimmingCharacters(in: .whitespacesAndNewlines)) ?? "unknown"
        let xcodeVersion = (try? ProcessRunner.run(["/usr/bin/xcodebuild", "-version"]).output.components(separatedBy: .newlines).first) ?? "unknown"

        return XcodeMetadata(
            xcodePath: xcodePath,
            xcodeVersion: xcodeVersion,
            sdk: config.sdk,
            scheme: config.scheme,
            configuration: config.configuration
        )
    }

    private func fallbackRecord(for job: BuildJob, startedAt: Date, error: Error) -> BuildRecord {
        let finishedAt = Date()
        return BuildRecord(
            buildID: job.id,
            repoURL: job.request.repoURL,
            branch: job.request.branch,
            commitSHA: job.request.commitSHA,
            status: .failure,
            exitCode: 1,
            startedAt: startedAt,
            finishedAt: finishedAt,
            durationMs: Int(finishedAt.timeIntervalSince(startedAt) * 1000),
            log: "Build failed: \(error.localizedDescription)",
            logTruncated: false,
            localLogPath: nil,
            callbackSecretEcho: job.request.callbackSecret,
            xcode: XcodeMetadata(xcodePath: "unknown", xcodeVersion: "unknown", sdk: nil, scheme: nil, configuration: nil)
        )
    }
}

public actor CallbackClient {
    public init() {}

    public func post(_ record: BuildRecord, callbackURLString: String, callbackSecret: String?) async {
        guard let url = URL(string: callbackURLString) else {
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        if let callbackSecret, !callbackSecret.isEmpty {
            request.setValue(callbackSecret, forHTTPHeaderField: "X-LanternForge-Callback-Token")
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        guard let data = try? encoder.encode(record) else {
            return
        }

        request.httpBody = data
        _ = try? await URLSession.shared.data(for: request)
    }
}
