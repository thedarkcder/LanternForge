import Foundation

public struct ProcessResult: Sendable {
    public let command: [String]
    public let exitCode: Int32
    public let output: String
}

public enum ProcessRunner {
    public static func run(_ command: [String], in directory: URL? = nil, environment: [String: String] = [:]) throws -> ProcessResult {
        guard let executable = command.first else {
            throw BuildError("Missing command executable")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = Array(command.dropFirst())
        process.currentDirectoryURL = directory

        var env = ProcessInfo.processInfo.environment
        for (k, v) in environment {
            env[k] = v
        }
        process.environment = env

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        try process.run()

        let stdoutData = stdout.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let output = String(data: stdoutData + stderrData, encoding: .utf8) ?? ""
        return ProcessResult(command: command, exitCode: process.terminationStatus, output: output)
    }
}
