import AppKit
import BuildServerCore
import Foundation

@MainActor
final class AppController: NSObject {
    private let configStore = ConfigStore()
    private var config: ServerConfig
    private var queue: BuildQueue?
    private var server: WebhookHTTPServer?

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()

    private let startStopItem = NSMenuItem(title: "Start Listener", action: #selector(toggleListener), keyEquivalent: "")
    private let portItem = NSMenuItem(title: "Port: -", action: nil, keyEquivalent: "")
    private let changePortItem = NSMenuItem(title: "Change Port...", action: #selector(changePort), keyEquivalent: "")
    private let workDirItem = NSMenuItem(title: "Working Directory: -", action: nil, keyEquivalent: "")
    private let setWorkDirItem = NSMenuItem(title: "Set Working Directory...", action: #selector(setWorkingDirectory), keyEquivalent: "")
    private let queueItem = NSMenuItem(title: "Queue: 0", action: nil, keyEquivalent: "")
    private let clearQueueItem = NSMenuItem(title: "Clear Queue", action: #selector(clearQueue), keyEquivalent: "")
    private let recentBuildsItem = NSMenuItem(title: "Recent Builds (Reveal Logs)", action: #selector(revealLogs), keyEquivalent: "")

    override init() {
        self.config = configStore.load()
        super.init()
        configureMenu()
        updateUI(listening: false)
        startQueuePolling()
    }

    private func configureMenu() {
        statusItem.button?.title = "LanternForge"
        startStopItem.target = self
        changePortItem.target = self
        setWorkDirItem.target = self
        clearQueueItem.target = self
        recentBuildsItem.target = self

        menu.addItem(startStopItem)
        menu.addItem(.separator())
        menu.addItem(portItem)
        menu.addItem(changePortItem)
        menu.addItem(workDirItem)
        menu.addItem(setWorkDirItem)
        menu.addItem(.separator())
        menu.addItem(queueItem)
        menu.addItem(clearQueueItem)
        menu.addItem(recentBuildsItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q"))

        statusItem.menu = menu
    }

    private func updateUI(listening: Bool) {
        startStopItem.title = listening ? "Stop Listener" : "Start Listener"
        portItem.title = "Port: \(config.port)"
        workDirItem.title = "Working Directory: \(config.workingRoot.path)"

        if listening {
            statusItem.button?.title = "LanternForge ●"
        } else {
            statusItem.button?.title = "LanternForge ○"
        }
    }

    @objc private func toggleListener() {
        Task {
            guard let server else {
                await startServer()
                return
            }

            let running = await server.isRunning()
            if running {
                await server.stop()
                await MainActor.run {
                    updateUI(listening: false)
                }
            } else {
                await startServer()
            }
        }
    }

    private func startServer() async {
        do {
            let executor = BuildExecutor(config: config)
            let queue = BuildQueue(maxDepth: config.queueMaxDepth, executor: executor)
            let server = WebhookHTTPServer(config: config, queue: queue)
            try await server.start()
            self.queue = queue
            self.server = server

            await MainActor.run {
                updateUI(listening: true)
            }
        } catch {
            showError("Failed to start listener: \(error.localizedDescription)")
        }
    }

    @objc private func changePort() {
        let alert = NSAlert()
        alert.messageText = "Set Listener Port"
        alert.informativeText = "Enter a port between 1 and 65535"
        let input = NSTextField(string: "\(config.port)")
        input.frame = NSRect(x: 0, y: 0, width: 220, height: 24)
        alert.accessoryView = input
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        if alert.runModal() == .alertFirstButtonReturn,
           let port = UInt16(input.stringValue),
           port > 0 {
            config.port = port
            configStore.save(config)
            updateUI(listening: false)
        }
    }

    @objc private func setWorkingDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            config.workingRoot = url
            configStore.save(config)
            updateUI(listening: false)
        }
    }

    @objc private func clearQueue() {
        Task {
            await queue?.clearQueue()
        }
    }

    @objc private func revealLogs() {
        let logsDir = config.workingRoot.appendingPathComponent("codex-logs", isDirectory: true)
        NSWorkspace.shared.activateFileViewerSelecting([logsDir])
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "LanternForge Build Server"
        alert.informativeText = message
        alert.runModal()
    }

    private func startQueuePolling() {
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task {
                let depth = await self.queue?.queueDepth() ?? 0
                await MainActor.run {
                    self.queueItem.title = "Queue: \(depth)"
                }
            }
        }
    }
}
