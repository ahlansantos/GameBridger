import SwiftUI
import AppKit

private enum Tab: String, CaseIterable, Identifiable {
    case home = "Home"
    case runners = "Runners"
    case download = "Download"
    case play = "Play"
    case compatibility = "Compatibility"
    case logs = "Logs"
    case advanced = "Advanced"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "house"
        case .runners: return "square.stack.3d.up"
        case .download: return "arrow.down.circle"
        case .play: return "play.circle"
        case .compatibility: return "checkmark.shield"
        case .logs: return "terminal"
        case .advanced: return "slider.horizontal.3"
        }
    }
}

struct ContentView: View {
    @StateObject private var downloadManager = DownloadManager()
    @StateObject private var processRunner = ProcessRunner()
    @StateObject private var gameLibrary = GameLibrary()
    @State private var runners: [DiscoveredRunner] = []
    @State private var selectedTab: Tab = .home
    @State private var selectedRunnerID: String? = nil
    @State private var selectedGameID: String? = nil
    @State private var selectedBuild: DownloadableBuild = .wineStaging
    @State private var bottleConfig = ContentView.loadBottleConfig()
    @State private var runnerError: String? = nil
    @State private var bottleActionMessage: String? = nil
    @State private var showResetBottleConfirm = false

    @AppStorage("gb.appearance") private var appearanceRaw: String = AppAppearance.system.rawValue
    @AppStorage("gb.accent") private var accentRaw: String = AccentTheme.blue.rawValue

    private let libraryColumns = [GridItem(.adaptive(minimum: 108, maximum: 130), spacing: 14)]

    private let runnerManager = RunnerManager()

    private var appearance: AppAppearance { AppAppearance(rawValue: appearanceRaw) ?? .system }
    private var accent: AccentTheme { AccentTheme(rawValue: accentRaw) ?? .blue }

    private static let bottleConfigDefaultsKey = "gb.bottleConfig"

    private static func loadBottleConfig() -> BottleConfig {
        guard let data = UserDefaults.standard.data(forKey: bottleConfigDefaultsKey),
              let decoded = try? JSONDecoder().decode(BottleConfig.self, from: data) else {
            return BottleConfig()
        }
        return decoded
    }

    private func saveBottleConfig() {
        guard let data = try? JSONEncoder().encode(bottleConfig) else { return }
        UserDefaults.standard.set(data, forKey: Self.bottleConfigDefaultsKey)
    }

    /// Same path used at launch time in `launch(_:)` — kept as a single
    /// source of truth so reset always targets the bottle that's actually used.
    private var defaultPrefixPath: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/GameBridge/Prefixes/default")
    }

    private func resetDefaultBottle() {
        do {
            if FileManager.default.fileExists(atPath: defaultPrefixPath.path) {
                try FileManager.default.removeItem(at: defaultPrefixPath)
            }
            bottleActionMessage = "Bottle deleted. It will be recreated fresh next time you launch a game."
        } catch {
            bottleActionMessage = "Couldn't reset bottle: \(error.localizedDescription)"
        }
    }

    var body: some View {
        NavigationSplitView {
            List(Tab.allCases, selection: $selectedTab) { tab in
                Label(tab.rawValue, systemImage: tab.icon)
                    .tag(tab)
            }
            .navigationTitle("GameBridge")
            .listStyle(.sidebar)
        } detail: {
            Group {
                switch selectedTab {
                case .home: homeTab
                case .runners: runnersTab
                case .download: downloadTab
                case .play: playTab
                case .compatibility: compatibilityTab
                case .logs: logsTab
                case .advanced: advancedTab
                }
            }
            .padding(28)
            .frame(minWidth: 560, minHeight: 460, alignment: .top)
        }
        .tint(accent.color)
        .preferredColorScheme(appearance.colorScheme)
        .onAppear { 
            runners = runnerManager.discoverRunners()
            if selectedRunnerID == nil {
                selectedRunnerID = runners.first?.id
            }
            DiscordRPC.shared.updateIdlePresence()
            NotificationCenter.default.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { _ in
                DiscordRPC.shared.clearPresence()
                DiscordRPC.shared.disconnect()
            }
        }
        .onChange(of: bottleConfig) {
            saveBottleConfig()
        }
    }

    // MARK: - Home

    private var homeTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            header("Welcome to GameBridge 1.0.1", subtitle: "Patch Notes & Updates")
            
            VStack(alignment: .leading, spacing: 12) {
                Text("• NEW: Large Address Aware toggle in Advanced - disable it if a game crashes right after loading.")
                Text("• NEW: Game library - add multiple games with icons.")
                Text("• NEW: Discord Rich Presence support.")
                Text("• FIXED: Windowed mode now uses the winecfg/CrossOver registry method. (May not work..)")
                Text("• NEW: Appearance settings - accent color and Light/Dark/System theme.")
                Text("• NEW: GPTK3 downloads on demand instead of being bundled.")
                Text("• NEW: Remove installed engines from the Runners tab.")
                Text("• FIXED: App no longer freezes while a game is running.")
                Text("• Added Live Logs tab and an emergency 'Stop all Wine' button.")
                Text("• Known Issue: DXVK Performance HUD does not work yet.")
            }
            .font(.body)
            
            Spacer()
        }
    }

    // MARK: - Runners

    private var runnersTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            header("Installed Runners", subtitle: "Wine, GPTK and CrossOver builds GameBridge can see")

            if let runnerError = runnerError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Text(runnerError).font(.callout).foregroundStyle(.red)
                }
                .padding(10)
                .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            if runners.isEmpty {
                emptyState(icon: "square.stack.3d.up.slash", text: "No runners found yet.\nDownload one from the Download tab.")
            } else {
                VStack(spacing: 10) {
                    ForEach(runners) { r in
                        HStack(spacing: 12) {
                            Image(systemName: r.type.icon)
                                .font(.title3)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.type.displayName).fontWeight(.medium)
                                Text(r.winePath.path)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            if runnerManager.isRemovable(r) {
                                Button(role: .destructive) {
                                    removeRunner(r)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .help("Remove this engine")
                            }
                        }
                        .padding(12)
                        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }

            Button {
                runners = runnerManager.discoverRunners()
            } label: {
                Label("Rescan", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)

            Spacer()
        }
    }

    private func removeRunner(_ runner: DiscoveredRunner) {
        do {
            try runnerManager.remove(runner)
            runnerError = nil
            runners = runnerManager.discoverRunners()
            if selectedRunnerID == runner.id { selectedRunnerID = runners.first?.id }
        } catch {
            runnerError = error.localizedDescription
        }
    }

    // MARK: - Download

    private var downloadTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            header("Download an Engine", subtitle: "Pick a build, GameBridge handles the rest")

            Picker("Build", selection: $selectedBuild) {
                ForEach(DownloadableBuild.allCases) { build in
                    Text(build.title).tag(build)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()

            Text(selectedBuild.subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)

            Button {
                downloadManager.start(selectedBuild) { _ in
                    DispatchQueue.main.async {
                        runners = runnerManager.discoverRunners()
                    }
                }
            } label: {
                Label("Download & Install", systemImage: "arrow.down.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(downloadManager.isDownloading)

            if downloadManager.isDownloading {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: downloadManager.progress)
                    Text(downloadManager.statusText).font(.caption).foregroundStyle(.secondary)
                }
            } else if !downloadManager.statusText.isEmpty {
                Text(downloadManager.statusText).font(.callout).foregroundStyle(.secondary)
            }

            if selectedBuild == .gptk3 {
                Button {
                    downloadManager.openGPTKReleasesPage()
                } label: {
                    Label("Open GitHub releases page manually", systemImage: "safari")
                }
                .buttonStyle(.bordered)
            }

            Divider().padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 6) {
                Label("About GPTK3", systemImage: "info.circle")
                    .font(.subheadline).fontWeight(.medium)
                Text("GPTK3 is downloaded on demand from Gcenx's GitHub mirror instead of bundled with the app, so GameBridge stays small. If auto-detection ever fails (asset names change upstream), use the manual link above. GPTK4 support is planned for future updates.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))

            Spacer()
        }
    }

    // MARK: - Play (Library)

    private var selectedGame: LibraryGame? {
        guard let id = selectedGameID else { return nil }
        return gameLibrary.games.first { $0.id == id }
    }

    private var playTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                header("Your Games", subtitle: "\(gameLibrary.games.count) game(s) in your library")
                Spacer()
                Button {
                    addGameFromPanel()
                } label: {
                    Label("Add Game", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }

            if processRunner.isRunning, let name = processRunner.currentGameName {
                nowPlayingBar(name: name)
            }

            if gameLibrary.games.isEmpty {
                emptyState(icon: "gamecontroller", text: "No games added yet.\nClick 'Add Game' to pick an .exe — no more running one at a time from a text field.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: libraryColumns, spacing: 16) {
                        ForEach(gameLibrary.games) { game in
                            gameTile(game)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 260)
            }

            Divider()

            if let game = selectedGame {
                gameDetailPanel(game)
            } else {
                emptyState(icon: "hand.tap", text: "Select a game above to configure and launch it.")
            }

            Spacer()
        }
        .onAppear {
            if selectedGameID == nil { selectedGameID = gameLibrary.games.first?.id }
        }
    }

    private func nowPlayingBar(name: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "gamecontroller.fill")
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                if let since = processRunner.runningSince {
                    TimelineView(.periodic(from: since, by: 1)) { context in
                        Text("Running for \(elapsed(since: since, now: context.date))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            Button(role: .destructive) {
                processRunner.stopAll()
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
            .buttonStyle(.bordered)
        }
        .padding(14)
        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor.opacity(0.3), lineWidth: 1))
    }

    private func elapsed(since: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(since)))
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    private func gameTile(_ game: LibraryGame) -> some View {
        Button {
            selectedGameID = game.id
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    Image(nsImage: gameLibrary.icon(for: game))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                    if processRunner.isRunning && processRunner.currentGameName == game.name {
                        Circle()
                            .fill(.green)
                            .frame(width: 12, height: 12)
                            .overlay(Circle().stroke(.background, lineWidth: 2))
                    }
                }

                Text(game.name)
                    .font(.caption)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(height: 30)

                Label(game.displayMode.title, systemImage: game.displayMode.icon)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(width: 108)
            .background(
                selectedGameID == game.id ? Color.accentColor.opacity(0.15) : Color(nsColor: .quaternaryLabelColor).opacity(0.15),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selectedGameID == game.id ? Color.accentColor : .clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Choose custom icon…") { gameLibrary.chooseCustomIcon(for: game) }
            Button("Remove", role: .destructive) {
                gameLibrary.removeGame(game)
                if selectedGameID == game.id { selectedGameID = gameLibrary.games.first?.id }
            }
        }
    }

    private func gameDetailPanel(_ game: LibraryGame) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(nsImage: gameLibrary.icon(for: game))
                    .resizable().frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.name).font(.headline)
                    Text(game.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
            }

            Picker("Engine (Runner)", selection: runnerBinding(for: game)) {
                Text("Select an Engine").tag(String?.none)
                ForEach(runners) { r in
                    Text(r.type.displayName).tag(String?.some(r.id))
                }
            }
            .pickerStyle(.menu)

            Picker("Display", selection: displayModeBinding(for: game)) {
                ForEach(DisplayMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.icon).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Text("Some engines/builds may not honor this setting.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if game.displayMode == .windowed {
                HStack(spacing: 10) {
                    Text("Window size")
                    TextField("W", value: windowWidthBinding(for: game), format: .number)
                        .frame(width: 70)
                        .textFieldStyle(.roundedBorder)
                    Text("×")
                    TextField("H", value: windowHeightBinding(for: game), format: .number)
                        .frame(width: 70)
                        .textFieldStyle(.roundedBorder)
                }
            }

            if let error = processRunner.lastError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Text(error).font(.callout).foregroundStyle(.red)
                }
                .padding(10)
                .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            HStack(spacing: 12) {
                Button {
                    launch(game)
                } label: {
                    if processRunner.isRunning {
                        HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Running...") }
                            .frame(maxWidth: .infinity)
                    } else {
                        Label("Run", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(runnerBinding(for: game).wrappedValue == nil || processRunner.isRunning)

                Button(role: .destructive) {
                    processRunner.stopAll()
                } label: {
                    Label("Stop all Wine", systemImage: "stop.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }

            if let entry = CompatibilityDatabase.entry(for: game.name) {
                Divider().padding(.vertical, 4)
                Button {
                    selectedTab = .compatibility
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.shield")
                        Text("Known compatibility notes for \(entry.displayName) — \(entry.warnings.isEmpty ? "view engine results" : "\(entry.warnings.count) warning(s)")")
                            .font(.callout)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .padding(12)
                .background(entry.warnings.isEmpty ? Color.blue.opacity(0.08) : Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    // MARK: - Compatibility

    private var compatibilityTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header("Compatibility", subtitle: "Known engine results and warnings — reference only, from community/tester reports")

                // Always show the full known database, regardless of whether
                // these games are in the user's library.
                ForEach(CompatibilityDatabase.entries, id: \.displayName) { entry in
                    compatibilityDetail(entry)
                }

                Spacer()
            }
            .padding(.bottom, 12)
        }
    }

    private func compatibilityDetail(_ entry: GameCompatibilityEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(entry.displayName, systemImage: "gamecontroller.fill")
                .font(.title3).fontWeight(.semibold)
            Text("Version: \(entry.versionTested) | \(entry.hardwareTested) | \(entry.resolutionTested)")
                .font(.caption)
                .foregroundStyle(.secondary)

            if !entry.engineResults.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], spacing: 10) {
                    ForEach(entry.engineResults, id: \.engineLabel) { result in
                        compatibilityBadge(result.engineLabel, status: result.status, notes: result.notes)
                    }
                }
            }

            ForEach(entry.warnings, id: \.message) { warning in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Text(warning.message).font(.callout)
                }
                .padding(10)
                .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(14)
        .background(.blue.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }

    private func addGameFromPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = []
        panel.canChooseFiles = true
        panel.title = "Choose a .exe"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let game = gameLibrary.addGame(path: url.path, runnerID: selectedRunnerID)
        selectedGameID = game.id
    }

    private func launch(_ game: LibraryGame) {
        guard let runnerID = runnerBinding(for: game).wrappedValue,
              let runner = runners.first(where: { $0.id == runnerID }) else { return }
        let prefixPath = defaultPrefixPath
        processRunner.run(
            runner: runner,
            prefixPath: prefixPath,
            executablePath: URL(fileURLWithPath: game.path),
            extraEnv: bottleConfig.environment,
            displayMode: game.displayMode,
            windowWidth: game.windowWidth,
            windowHeight: game.windowHeight,
            gameName: game.name
        )
    }

    // Small helper bindings so each game keeps its own runner/display settings.
    private func runnerBinding(for game: LibraryGame) -> Binding<String?> {
        Binding(
            get: { game.runnerID },
            set: { newValue in
                var updated = game
                updated.runnerID = newValue
                gameLibrary.update(updated)
            }
        )
    }

    private func displayModeBinding(for game: LibraryGame) -> Binding<DisplayMode> {
        Binding(
            get: { game.displayMode },
            set: { newValue in
                var updated = game
                updated.displayMode = newValue
                gameLibrary.update(updated)
            }
        )
    }

    private func windowWidthBinding(for game: LibraryGame) -> Binding<Int> {
        Binding(
            get: { game.windowWidth },
            set: { newValue in
                var updated = game
                updated.windowWidth = newValue
                gameLibrary.update(updated)
            }
        )
    }

    private func windowHeightBinding(for game: LibraryGame) -> Binding<Int> {
        Binding(
            get: { game.windowHeight },
            set: { newValue in
                var updated = game
                updated.windowHeight = newValue
                gameLibrary.update(updated)
            }
        )
    }

    private func compatibilityBadge(_ title: String, status: CompatStatus, notes: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: status == .success ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(status == .success ? Color.green : Color.red)
                Text(title).font(.caption).fontWeight(.bold)
            }
            Text(notes).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - Logs

    private var logsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                header("Execution Logs", subtitle: "Real-time output from Wine, Wineserver, and launched games")
                Spacer()
                HStack(spacing: 8) {
                    Circle()
                        .fill(processRunner.isRunning ? Color.green : Color.secondary.opacity(0.5))
                        .frame(width: 8, height: 8)
                    Text(processRunner.isRunning ? "Running" : "Idle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.quaternary.opacity(0.5), in: Capsule())
            }

            HStack(spacing: 10) {
                Button {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(processRunner.logs.joined(separator: "\n"), forType: .string)
                } label: {
                    Label("Copy Logs", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .disabled(processRunner.logs.isEmpty)

                Button {
                    processRunner.clearLogs()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .disabled(processRunner.logs.isEmpty)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if processRunner.logs.isEmpty {
                            Text("No logs recorded yet. Launch a game or run an engine to see output here.")
                                .font(.system(.callout, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding()
                        } else {
                            ForEach(Array(processRunner.logs.enumerated()), id: \.offset) { index, line in
                                Text(line)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(line.contains("[ERR]") ? .red : .primary)
                                    .textSelection(.enabled)
                                    .id(index)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
                .onChange(of: processRunner.logs.count) {
                    if let lastIndex = processRunner.logs.indices.last {
                        proxy.scrollTo(lastIndex, anchor: .bottom)
                    }
                }
            }

            Spacer()
        }
    }

    // MARK: - Advanced

    private var advancedTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            header("Advanced Bottle Settings", subtitle: "Full control over DXVK, D3DMetal, DXMT, sync and compatibility settings")

            Form {
                Section("Graphics") {
                    Picker("DirectX translation", selection: $bottleConfig.dxWrapper) {
                        ForEach(DXVersion.allCases) { v in
                            Text(v.rawValue).tag(v.rawValue)
                        }
                    }
                    Toggle("Show performance HUD (MetalHUD for D3DMetal/DXMT - Note: DXVK HUD currently does not work)", isOn: $bottleConfig.enableHUD)
                }

                Section("Compatibility") {
                    Picker("Windows version", selection: $bottleConfig.windowsVersion) {
                        Text("Windows 11").tag("win11")
                        Text("Windows 10").tag("win10")
                        Text("Windows 7").tag("win7")
                        Text("Windows XP").tag("winxp")
                    }
                    Toggle("Esync", isOn: $bottleConfig.enableEsync)
                    Toggle("Msync", isOn: $bottleConfig.enableMsync)
                    Toggle("Command Stream Multithreading (CSMT)", isOn: $bottleConfig.enableCSMT)
                    Toggle("Large Address Aware", isOn: $bottleConfig.enableLargeAddressAware)
                    Text("Some GPTK builds crash on launch (alloc_pages_vprot assertion) with this enabled. Disable it if a game crashes right after loading.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Winetricks") {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                        Text("Not implemented yet. Winetricks support is planned for a future release.")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Bottle") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("GameBridge currently uses a single shared bottle for all games. Resetting deletes it entirely — it's recreated fresh (fresh Wine prefix, no installed dependencies) the next time you launch a game.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Button(role: .destructive) {
                            showResetBottleConfirm = true
                        } label: {
                            Label("Reset Bottle (Delete & Recreate)", systemImage: "arrow.counterclockwise")
                        }
                        .buttonStyle(.bordered)

                        if let bottleActionMessage {
                            Text(bottleActionMessage)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Appearance") {
                    Picker("Theme", selection: $appearanceRaw) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.title).tag(mode.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 10) {
                        Text("Accent color")
                        Spacer()
                        ForEach(AccentTheme.allCases) { theme in
                            Circle()
                                .fill(theme.color)
                                .frame(width: 22, height: 22)
                                .overlay(
                                    Circle().stroke(Color.primary, lineWidth: accentRaw == theme.rawValue ? 2 : 0)
                                )
                                .onTapGesture { accentRaw = theme.rawValue }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .confirmationDialog(
            "Delete the bottle? This removes all installed dependencies and settings inside it. This can't be undone.",
            isPresented: $showResetBottleConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Bottle", role: .destructive) {
                resetDefaultBottle()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: - Shared pieces

    private func header(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title2).fontWeight(.semibold)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func emptyState(icon: String, text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 34)).foregroundStyle(.tertiary)
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(30)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
    }
}