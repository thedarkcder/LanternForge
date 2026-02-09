import Foundation

public struct ServerConfig: Sendable {
    public var bindAddress: String
    public var port: UInt16
    public var workingRoot: URL
    public var queueMaxDepth: Int
    public var allowLAN: Bool
    public var updateSubmodules: Bool
    public var retentionMode: RetentionMode
    public var retentionValue: Int
    public var maxLogSizeKB: Int
    public var derivedDataMode: DerivedDataMode
    public var defaultBuild: XcodeBuildConfig

    public init(
        bindAddress: String,
        port: UInt16,
        workingRoot: URL,
        queueMaxDepth: Int,
        allowLAN: Bool,
        updateSubmodules: Bool,
        retentionMode: RetentionMode,
        retentionValue: Int,
        maxLogSizeKB: Int,
        derivedDataMode: DerivedDataMode,
        defaultBuild: XcodeBuildConfig
    ) {
        self.bindAddress = bindAddress
        self.port = port
        self.workingRoot = workingRoot
        self.queueMaxDepth = queueMaxDepth
        self.allowLAN = allowLAN
        self.updateSubmodules = updateSubmodules
        self.retentionMode = retentionMode
        self.retentionValue = retentionValue
        self.maxLogSizeKB = maxLogSizeKB
        self.derivedDataMode = derivedDataMode
        self.defaultBuild = defaultBuild
    }

    public static func `default`() -> ServerConfig {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ServerConfig(
            bindAddress: "127.0.0.1",
            port: 8787,
            workingRoot: home.appendingPathComponent("LanternForgeBuildServer", isDirectory: true),
            queueMaxDepth: 20,
            allowLAN: false,
            updateSubmodules: false,
            retentionMode: .countBased,
            retentionValue: 50,
            maxLogSizeKB: 512,
            derivedDataMode: .perBuild,
            defaultBuild: XcodeBuildConfig(
                configuration: "Debug",
                sdk: "iphonesimulator",
                cleanBeforeBuild: false,
                testAfterBuild: false
            )
        )
    }
}

public final class ConfigStore {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> ServerConfig {
        var cfg = ServerConfig.default()

        if let bindAddress = defaults.string(forKey: "bind_address") {
            cfg.bindAddress = bindAddress
        }

        let port = defaults.integer(forKey: "port")
        if port > 0 && port <= Int(UInt16.max) {
            cfg.port = UInt16(port)
        }

        if let rootPath = defaults.string(forKey: "working_root") {
            cfg.workingRoot = URL(fileURLWithPath: rootPath, isDirectory: true)
        }

        let queueDepth = defaults.integer(forKey: "queue_max_depth")
        if queueDepth > 0 {
            cfg.queueMaxDepth = queueDepth
        }

        cfg.allowLAN = defaults.bool(forKey: "allow_lan")
        cfg.updateSubmodules = defaults.bool(forKey: "update_submodules")

        if let retention = defaults.string(forKey: "log_retention_mode"), let mode = RetentionMode(rawValue: retention) {
            cfg.retentionMode = mode
        }

        let retentionValue = defaults.integer(forKey: "log_retention_value")
        if retentionValue > 0 {
            cfg.retentionValue = retentionValue
        }

        let maxLogSize = defaults.integer(forKey: "max_log_size_kb")
        if maxLogSize > 0 {
            cfg.maxLogSizeKB = maxLogSize
        }

        if let derived = defaults.string(forKey: "derived_data_mode"), let mode = DerivedDataMode(rawValue: derived) {
            cfg.derivedDataMode = mode
        }

        cfg.defaultBuild.workspace = defaults.string(forKey: "default_workspace")
        cfg.defaultBuild.project = defaults.string(forKey: "default_project")
        cfg.defaultBuild.scheme = defaults.string(forKey: "default_scheme")
        cfg.defaultBuild.configuration = defaults.string(forKey: "default_configuration") ?? cfg.defaultBuild.configuration
        cfg.defaultBuild.sdk = defaults.string(forKey: "default_sdk") ?? cfg.defaultBuild.sdk
        cfg.defaultBuild.destination = defaults.string(forKey: "default_destination")

        if defaults.object(forKey: "clean_before_build") != nil {
            cfg.defaultBuild.cleanBeforeBuild = defaults.bool(forKey: "clean_before_build")
        }

        if defaults.object(forKey: "test_after_build") != nil {
            cfg.defaultBuild.testAfterBuild = defaults.bool(forKey: "test_after_build")
        }

        return cfg
    }

    public func save(_ cfg: ServerConfig) {
        defaults.set(cfg.bindAddress, forKey: "bind_address")
        defaults.set(Int(cfg.port), forKey: "port")
        defaults.set(cfg.workingRoot.path, forKey: "working_root")
        defaults.set(cfg.queueMaxDepth, forKey: "queue_max_depth")
        defaults.set(cfg.allowLAN, forKey: "allow_lan")
        defaults.set(cfg.updateSubmodules, forKey: "update_submodules")
        defaults.set(cfg.retentionMode.rawValue, forKey: "log_retention_mode")
        defaults.set(cfg.retentionValue, forKey: "log_retention_value")
        defaults.set(cfg.maxLogSizeKB, forKey: "max_log_size_kb")
        defaults.set(cfg.derivedDataMode.rawValue, forKey: "derived_data_mode")
        defaults.set(cfg.defaultBuild.workspace, forKey: "default_workspace")
        defaults.set(cfg.defaultBuild.project, forKey: "default_project")
        defaults.set(cfg.defaultBuild.scheme, forKey: "default_scheme")
        defaults.set(cfg.defaultBuild.configuration, forKey: "default_configuration")
        defaults.set(cfg.defaultBuild.sdk, forKey: "default_sdk")
        defaults.set(cfg.defaultBuild.destination, forKey: "default_destination")
        defaults.set(cfg.defaultBuild.cleanBeforeBuild, forKey: "clean_before_build")
        defaults.set(cfg.defaultBuild.testAfterBuild, forKey: "test_after_build")
    }
}
