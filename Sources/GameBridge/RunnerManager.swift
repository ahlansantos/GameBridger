import Foundation

final class RunnerManager {
    private let fileManager = FileManager.default

    func discoverRunners() -> [DiscoveredRunner] {
        var found: [DiscoveredRunner] = []

        if let crossover = discoverCrossOver() {
            found.append(crossover)
        }

        found.append(contentsOf: discoverHomebrewWine())
        found.append(contentsOf: discoverGPTK())
        found.append(contentsOf: discoverDownloadedWineStaging())

        return found
    }

    private func discoverCrossOver() -> DiscoveredRunner? {
        let path = URL(fileURLWithPath: "/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine")
        guard fileManager.fileExists(atPath: path.path) else { return nil }
        return DiscoveredRunner(type: .crossover, winePath: path, libPath: nil)
    }

    private func discoverHomebrewWine() -> [DiscoveredRunner] {
        let candidates = [
            "/opt/homebrew/bin/wine64",
            "/opt/homebrew/bin/wine",
            "/usr/local/bin/wine64",
            "/usr/local/bin/wine"
        ]

        return candidates.compactMap { path in
            guard fileManager.fileExists(atPath: path) else { return nil }
            return DiscoveredRunner(type: .wineStaging, winePath: URL(fileURLWithPath: path), libPath: nil)
        }
    }

    private func discoverGPTK() -> [DiscoveredRunner] {
        let base = fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/GameBridge/Runners")

        var results: [DiscoveredRunner] = []

        // The downloaded GPTK3 archive extracts with its top-level
        // "Game Porting Toolkit.app" folder intact (see DownloadManager),
        // so the real binary lives inside that bundle, not directly under
        // GPTK3/bin/wine64. Scan for any .app folder here to stay robust
        // to naming changes upstream.
        let gptk3Root = base.appendingPathComponent("GPTK3")
        if let appBundle = (try? fileManager.contentsOfDirectory(at: gptk3Root, includingPropertiesForKeys: nil))?
            .first(where: { $0.pathExtension == "app" }) {
            let gptk3 = appBundle.appendingPathComponent("Contents/Resources/wine/bin/wine64")
            if fileManager.fileExists(atPath: gptk3.path) {
                let libPath = gptk3.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("lib")
                results.append(DiscoveredRunner(type: .gptk3, winePath: gptk3, libPath: libPath))
            }
        } else {
            // Fallback in case a future build ships flat (no .app wrapper).
            let gptk3 = gptk3Root.appendingPathComponent("bin/wine64")
            if fileManager.fileExists(atPath: gptk3.path) {
                results.append(DiscoveredRunner(type: .gptk3, winePath: gptk3, libPath: gptk3.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("lib")))
            }
        }

        let gptk4 = base.appendingPathComponent("GPTK4Beta2/bin/wine64")
        if fileManager.fileExists(atPath: gptk4.path) {
            results.append(DiscoveredRunner(type: .gptk4beta2, winePath: gptk4, libPath: gptk4.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("lib")))
        }

        #if SWIFT_PACKAGE
        if let moduleResources = Bundle.module.resourceURL {
            let possiblePaths = [
                moduleResources.appendingPathComponent("Resources/GPTK3/Game Porting Toolkit.app/Contents/Resources/wine/bin/wine64"),
                moduleResources.appendingPathComponent("GPTK3/Game Porting Toolkit.app/Contents/Resources/wine/bin/wine64")
            ]
            for path in possiblePaths {
                if fileManager.fileExists(atPath: path.path) {
                    let libPath = path.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("lib")
                    results.append(DiscoveredRunner(type: .gptk3, winePath: path, libPath: libPath))
                    break
                }
            }
        }
        #endif

        return results
    }

    /// Wine Staging fetched by DownloadManager lands in
    /// ~/Library/Application Support/GameBridge/Runners/WineStaging, extracted from
    /// the upstream "Wine Staging.app" bundle with the top-level .app folder stripped,
    /// so the binary ends up at Contents/Resources/wine/bin/wine64 underneath it.
    private func discoverDownloadedWineStaging() -> [DiscoveredRunner] {
        let base = fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/GameBridge/Runners/WineStaging/Contents/Resources/wine/bin")

        let wine64Path = base.appendingPathComponent("wine64")
        let winePath = base.appendingPathComponent("wine")

        let actualPath: URL
        if fileManager.fileExists(atPath: wine64Path.path) {
            actualPath = wine64Path
        } else if fileManager.fileExists(atPath: winePath.path) {
            actualPath = winePath
        } else {
            return []
        }

        let libPath = actualPath
            .deletingLastPathComponent() // bin
            .deletingLastPathComponent() // wine
            .appendingPathComponent("lib")

        return [DiscoveredRunner(type: .wineStaging, winePath: actualPath, libPath: libPath)]
    }

    /// The directory GameBridge downloads runners into. Anything living
    /// under here was fetched by GameBridge itself and is safe to delete;
    /// system-installed runners (CrossOver, Homebrew Wine) are not.
    private var runnersRoot: URL {
        fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/GameBridge/Runners")
    }

    /// Whether this runner was downloaded by GameBridge (and thus can be
    /// removed), as opposed to being discovered from a system install.
    func isRemovable(_ runner: DiscoveredRunner) -> Bool {
        runner.winePath.path.hasPrefix(runnersRoot.path)
    }

    /// Deletes a GameBridge-downloaded runner from disk. Throws if the
    /// runner wasn't one GameBridge downloaded (see `isRemovable`).
    func remove(_ runner: DiscoveredRunner) throws {
        guard isRemovable(runner) else {
            throw RunnerManagerError.notRemovable
        }

        // Walk up from the wine binary to the top-level folder directly
        // under Runners/ (e.g. .../Runners/WineStaging/Contents/Resources/wine/bin/wine64
        // -> .../Runners/WineStaging), and delete that whole folder.
        var target = runner.winePath
        while target.deletingLastPathComponent().path != runnersRoot.path {
            let parent = target.deletingLastPathComponent()
            if parent.path == target.path { break } // reached filesystem root, bail
            target = parent
        }

        try fileManager.removeItem(at: target)
    }
}

enum RunnerManagerError: LocalizedError {
    case notRemovable

    var errorDescription: String? {
        switch self {
        case .notRemovable:
            return "This runner isn't managed by GameBridge and can't be removed here."
        }
    }
}