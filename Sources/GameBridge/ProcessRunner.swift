import Foundation

final class ProcessRunner: ObservableObject {
    @Published var isRunning: Bool = false
    @Published var activeRunner: DiscoveredRunner? = nil
    @Published var lastError: String? = nil
    @Published var logs: [String] = []
    @Published var currentGameName: String? = nil
    @Published var runningSince: Date? = nil

    private var activeProcess: Process?
    private let processQueue = DispatchQueue(label: "com.gamebridge.processrunner", qos: .userInitiated)

    init() {
        // Route Discord connection/status messages into the same Logs tab
        // instead of failing silently.
        DiscordRPC.shared.onLog = { [weak self] line in
            self?.appendLog(line)
        }
    }

    func appendLog(_ line: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let timestamp = formatter.string(from: Date())
        let formattedLine = "[\(timestamp)] \(line)"

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.logs.append(formattedLine)
            if self.logs.count > 3000 {
                self.logs.removeFirst(self.logs.count - 3000)
            }
        }
    }

    func clearLogs() {
        DispatchQueue.main.async { [weak self] in
            self?.logs.removeAll()
        }
    }

    func run(
        runner: DiscoveredRunner,
        prefixPath: URL,
        executablePath: URL,
        extraEnv: [String: String] = [:],
        displayMode: DisplayMode = .fullscreen,
        windowWidth: Int = 1280,
        windowHeight: Int = 800,
        gameName: String? = nil
    ) {
        guard !isRunning else { return }

        isRunning = true
        activeRunner = runner
        lastError = nil

        let niceName = gameName ?? executablePath.deletingPathExtension().lastPathComponent
        currentGameName = niceName
        runningSince = Date()

        appendLog("[GameBridge] Starting '\(executablePath.lastPathComponent)' with runner: \(runner.type.displayName)")
        appendLog("[GameBridge] Binary path: \(runner.winePath.path)")
        appendLog("[GameBridge] Prefix path: \(prefixPath.path)")
        appendLog("[GameBridge] Display mode: \(displayMode.title)")

        let process = Process()
        process.executableURL = runner.winePath
        process.arguments = [executablePath.path]

        DiscordRPC.shared.updatePresence(gameName: niceName)

        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = prefixPath.path
        // Allow wine debug output if wanted, or basic warnings
        env["WINEDEBUG"] = "-all,err+all,warn+all"

        if let libPath = runner.libPath {
            let existingDyld = env["DYLD_FALLBACK_LIBRARY_PATH"] ?? ""
            env["DYLD_FALLBACK_LIBRARY_PATH"] = libPath.path + (existingDyld.isEmpty ? "" : ":\(existingDyld)")
            appendLog("[GameBridge] DYLD path: \(libPath.path)")
        }

        for (key, value) in extraEnv {
            env[key] = value
            appendLog("[GameBridge] Env: \(key)=\(value)")
        }

        process.environment = env
        self.activeProcess = process

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            let lines = text.components(separatedBy: .newlines)
            for line in lines where !line.isEmpty {
                self?.appendLog(line)
            }
        }

        errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            let lines = text.components(separatedBy: .newlines)
            for line in lines where !line.isEmpty {
                self?.appendLog("[ERR] \(line)")
            }
        }

        processQueue.async { [weak self] in
            do {
                try self?.createPrefixIfNeeded(at: prefixPath)
                self?.configureDisplayMode(
                    displayMode,
                    windowWidth: windowWidth,
                    windowHeight: windowHeight,
                    runner: runner,
                    prefixPath: prefixPath,
                    baseEnv: env
                )
                try process.run()

                process.waitUntilExit()
                let exitStatus = process.terminationStatus

                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil

                self?.appendLog("[GameBridge] Process finished with exit code: \(exitStatus)")
                DiscordRPC.shared.updateIdlePresence()

                DispatchQueue.main.async {
                    self?.isRunning = false
                    self?.activeProcess = nil
                    self?.activeRunner = nil
                    self?.currentGameName = nil
                    self?.runningSince = nil
                }
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil

                self?.appendLog("[GameBridge] Failed to launch process: \(error.localizedDescription)")
                DiscordRPC.shared.updateIdlePresence()

                DispatchQueue.main.async {
                    self?.isRunning = false
                    self?.activeProcess = nil
                    self?.activeRunner = nil
                    self?.currentGameName = nil
                    self?.runningSince = nil
                    self?.lastError = error.localizedDescription
                }
            }
        }
    }

    /// Toggles Wine's virtual-desktop (windowed) mode via the registry — the
    /// same mechanism `winecfg`'s "Emulate a virtual desktop" checkbox and
    /// CrossOver use, which is far more reliable across different Wine/GPTK
    /// builds than trying to wrap the launch command with explorer.exe.
    private func configureDisplayMode(
        _ displayMode: DisplayMode,
        windowWidth: Int,
        windowHeight: Int,
        runner: DiscoveredRunner,
        prefixPath: URL,
        baseEnv: [String: String]
    ) {
        @discardableResult
        func runReg(_ args: [String]) -> Int32 {
            let p = Process()
            p.executableURL = runner.winePath
            p.arguments = args
            p.environment = baseEnv
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            do {
                try p.run()
                p.waitUntilExit()
                return p.terminationStatus
            } catch {
                return -1
            }
        }

        switch displayMode {
        case .windowed:
            appendLog("[GameBridge] Setting virtual desktop to \(windowWidth)x\(windowHeight)...")
            let r1 = runReg(["reg", "add", "HKCU\\Software\\Wine\\Explorer\\Desktops", "/v", "Default", "/d", "\(windowWidth)x\(windowHeight)", "/f"])
            let r2 = runReg(["reg", "add", "HKCU\\Software\\Wine\\Explorer", "/v", "Desktop", "/d", "Default", "/f"])
            if r1 != 0 || r2 != 0 {
                appendLog("[GameBridge] [ERR] This runner didn't accept the windowed-mode registry keys (exit \(r1)/\(r2)). Some minimal/DXVK-only builds strip the desktop manager — try a different engine if windowed mode stays fullscreen.")
            }
        case .fullscreen:
            // Clear the key so a game that was previously set to windowed
            // actually goes back to fullscreen instead of getting stuck.
            runReg(["reg", "delete", "HKCU\\Software\\Wine\\Explorer", "/v", "Desktop", "/f"])
        }
    }

    func stopAll() {
        appendLog("[GameBridge] Emergency Stop triggered. Terminating all Wine processes...")

        // 1. Terminate current process immediately if running
        if let process = activeProcess, process.isRunning {
            process.terminate()
        }
        activeProcess = nil
        DiscordRPC.shared.updateIdlePresence()

        DispatchQueue.main.async { [weak self] in
            self?.isRunning = false
            self?.activeRunner = nil
            self?.currentGameName = nil
            self?.runningSince = nil
        }

        // 2. Kill all wine processes asynchronously in the background so the UI never hangs
        processQueue.async { [weak self] in
            let targets = ["wineserver", "wine64", "wine", "wine-preloader", "wine64-preloader"]
            for target in targets {
                let killProc = Process()
                killProc.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
                killProc.arguments = ["-9", target]
                try? killProc.run()
                killProc.waitUntilExit()
            }

            let pkillProc = Process()
            pkillProc.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
            pkillProc.arguments = ["-9", "-f", "wine"]
            try? pkillProc.run()
            pkillProc.waitUntilExit()

            self?.appendLog("[GameBridge] All Wine processes stopped.")
        }
    }

    private func createPrefixIfNeeded(at path: URL) throws {
        if !FileManager.default.fileExists(atPath: path.path) {
            try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        }
    }
}