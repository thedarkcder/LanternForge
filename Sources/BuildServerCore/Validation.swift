import Foundation

public struct RequestValidator {
    public init() {}

    public func validate(_ request: BuildRequest) throws {
        guard let repoURL = URL(string: request.repoURL), ["https", "ssh", "git"].contains(repoURL.scheme?.lowercased() ?? "") else {
            throw BuildError("repo_url must be a valid HTTPS or SSH git URL")
        }

        guard !request.branch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BuildError("branch is required")
        }

        guard let callbackURL = URL(string: request.callbackURL),
              let scheme = callbackURL.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              callbackURL.host?.isEmpty == false
        else {
            throw BuildError("callback_url must be a valid HTTP(S) URL")
        }

        if let workspace = request.build?.workspace, workspace.contains("..") {
            throw BuildError("workspace path must not contain '..'")
        }

        if let project = request.build?.project, project.contains("..") {
            throw BuildError("project path must not contain '..'")
        }

        if let scheme = request.build?.scheme, scheme.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw BuildError("scheme cannot be empty when provided")
        }
    }
}
