import Foundation
import AppKit

private struct GitHubAsset: Decodable {
    let name: String
    let browser_download_url: String
}

private struct GitHubRelease: Decodable {
    let tag_name: String
    let assets: [GitHubAsset]
}

enum DownloadManagerError: LocalizedError {
    case noMatchingAsset
    case badHTTPStatus(Int)
    case notAnArchive
    case extractionFailed(String)

    var errorDescription: String? {
        switch self {
        case .noMatchingAsset:
            return "Could not find a matching build in the latest GitHub release."
        case .badHTTPStatus(let code):
            return "Download failed (HTTP \(code))."
        case .notAnArchive:
            return "The downloaded file isn't a valid archive (likely a GitHub error page, not the build)."
        case .extractionFailed(let msg):
            return "Extraction failed: \(msg)"
        }
    }
}

/// Handles fetching engines (Wine Staging, GPTK3) straight from their
/// GitHub releases, with real progress reporting instead of a spinner.
final class DownloadManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    @Published var isDownloading = false
    @Published var statusText = ""
    @Published var progress: Double = 0 // 0...1

    private lazy var session: URLSession = {
        URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    }()

    // Maps an in-flight download task back to the info needed to extract it,
    // since URLSessionDownloadDelegate callbacks only give us the task/tempURL.
    private struct PendingDownload {
        let destBase: URL
        let archiveName: String
        let extractInto: String
        let stripComponents: Int
        let completion: (Result<URL, Error>) -> Void
    }
    private var pending: [Int: PendingDownload] = [:]

    private let wineReleasesAPIURL = URL(string: "https://api.github.com/repos/Gcenx/macOS_Wine_builds/releases/latest")!
    private let gptkReleasesAPIURL = URL(string: "https://api.github.com/repos/Gcenx/game-porting-toolkit/releases/latest")!
    private let gptkReleasesPageURL = URL(string: "https://github.com/Gcenx/game-porting-toolkit/releases")!

    /// Single entry point for the "Download engine" dropdown in the UI.
    func start(_ build: DownloadableBuild, completion: @escaping (Result<URL, Error>) -> Void) {
        switch build {
        case .wineStaging:
            downloadWineStaging(completion: completion)
        case .gptk3:
            downloadGPTK3(completion: completion)
        }
    }

    private func downloadWineStaging(completion: @escaping (Result<URL, Error>) -> Void) {
        isDownloading = true
        progress = 0
        statusText = "Looking up latest Wine Staging build..."

        resolveAssetURL(from: wineReleasesAPIURL, matching: { name in
            name.contains("staging") && name.hasSuffix(".tar.xz") && !name.contains("debug")
        }) { [weak self] result in
            switch result {
            case .failure(let error):
                self?.fail(error, completion: completion)
            case .success(let assetURL):
                self?.beginDownload(
                    from: assetURL,
                    archiveName: "wine-staging.tar.xz",
                    extractInto: "WineStaging",
                    stripComponents: 1,
                    completion: completion
                )
            }
        }
    }

    /// GPTK3's redistributable builds ship as a "Game Porting Toolkit.app"
    /// bundle inside the archive, so unlike Wine Staging we don't strip the
    /// top-level folder — RunnerManager knows to look inside it.
    private func downloadGPTK3(completion: @escaping (Result<URL, Error>) -> Void) {
        isDownloading = true
        progress = 0
        statusText = "Looking up latest GPTK3 build..."

        resolveAssetURL(from: gptkReleasesAPIURL, matching: { name in
            (name.contains("gptk") || name.contains("game-porting-toolkit"))
                && (name.hasSuffix(".tar.xz") || name.hasSuffix(".tar.gz"))
                && !name.contains("debug")
        }) { [weak self] result in
            switch result {
            case .failure:
                // Auto-detection can break if they rename assets — fall back
                // to just opening the releases page so the user isn't stuck.
                DispatchQueue.main.async {
                    self?.isDownloading = false
                    self?.statusText = "Couldn't auto-detect the asset — opening the GitHub releases page instead."
                }
                NSWorkspace.shared.open(self?.gptkReleasesPageURL ?? URL(string: "https://github.com")!)
                completion(.failure(DownloadManagerError.noMatchingAsset))
            case .success(let assetURL):
                self?.beginDownload(
                    from: assetURL,
                    archiveName: "gptk3.tar.xz",
                    extractInto: "GPTK3",
                    stripComponents: 0,
                    completion: completion
                )
            }
        }
    }

    /// Manual fallback button in the UI in case auto-download ever fails.
    func openGPTKReleasesPage() {
        NSWorkspace.shared.open(gptkReleasesPageURL)
    }

    private func resolveAssetURL(from apiURL: URL, matching: @escaping (String) -> Bool, completion: @escaping (Result<URL, Error>) -> Void) {
        var request = URLRequest(url: apiURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error { completion(.failure(error)); return }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                completion(.failure(DownloadManagerError.badHTTPStatus(http.statusCode)))
                return
            }
            guard let data = data else { completion(.failure(DownloadManagerError.noMatchingAsset)); return }
            do {
                let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
                let match = release.assets.first { matching($0.name.lowercased()) }
                guard let match = match, let url = URL(string: match.browser_download_url) else {
                    completion(.failure(DownloadManagerError.noMatchingAsset))
                    return
                }
                completion(.success(url))
            } catch {
                completion(.failure(error))
            }
        }
        task.resume()
    }

    private func beginDownload(from assetURL: URL, archiveName: String, extractInto: String, stripComponents: Int, completion: @escaping (Result<URL, Error>) -> Void) {
        DispatchQueue.main.async { self.statusText = "Downloading \(assetURL.lastPathComponent)..." }

        let destBase = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/GameBridge/Runners")
        try? FileManager.default.createDirectory(at: destBase, withIntermediateDirectories: true)

        let task = session.downloadTask(with: assetURL)
        pending[task.taskIdentifier] = PendingDownload(
            destBase: destBase,
            archiveName: archiveName,
            extractInto: extractInto,
            stripComponents: stripComponents,
            completion: completion
        )
        task.resume()
    }

    private func fail(_ error: Error, completion: @escaping (Result<URL, Error>) -> Void) {
        DispatchQueue.main.async {
            self.isDownloading = false
            self.statusText = "Error: \(error.localizedDescription)"
        }
        completion(.failure(error))
    }

    // MARK: - URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let pct = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        DispatchQueue.main.async {
            self.progress = pct
            self.statusText = "Downloading… \(Int(pct * 100))%"
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let info = pending.removeValue(forKey: downloadTask.taskIdentifier) else { return }
        let response = downloadTask.response

        do {
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw DownloadManagerError.badHTTPStatus(http.statusCode)
            }

            let archivePath = info.destBase.appendingPathComponent(info.archiveName)
            if FileManager.default.fileExists(atPath: archivePath.path) {
                try FileManager.default.removeItem(at: archivePath)
            }
            try FileManager.default.moveItem(at: location, to: archivePath)
            try verifyIsArchive(at: archivePath)

            DispatchQueue.main.async { self.statusText = "Extracting..." }

            let destination = info.destBase.appendingPathComponent(info.extractInto)
            try extract(archivePath: archivePath, to: destination, stripComponents: info.stripComponents)
            try? FileManager.default.removeItem(at: archivePath)

            DispatchQueue.main.async {
                self.isDownloading = false
                self.progress = 1
                self.statusText = "\(info.extractInto) installed."
            }
            info.completion(.success(destination))
        } catch {
            DispatchQueue.main.async {
                self.isDownloading = false
                self.statusText = "Error: \(error.localizedDescription)"
            }
            info.completion(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error, let info = pending.removeValue(forKey: task.taskIdentifier) else { return }
        DispatchQueue.main.async {
            self.isDownloading = false
            self.statusText = "Error: \(error.localizedDescription)"
        }
        info.completion(.failure(error))
    }

    /// Sanity-checks the magic bytes before we ever call `tar`. A GitHub 404/HTML
    /// page saved with a .tar.xz extension will otherwise fail deep inside tar with
    /// an opaque "Unrecognized archive format" and no indication of the real cause.
    private func verifyIsArchive(at path: URL) throws {
        guard let handle = FileHandle(forReadingAtPath: path.path) else {
            throw DownloadManagerError.notAnArchive
        }
        defer { handle.closeFile() }
        let header = handle.readData(ofLength: 6)
        let xzMagic: [UInt8] = [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]
        let gzMagic: [UInt8] = [0x1F, 0x8B]
        let bytes = Array(header)
        if bytes != xzMagic && !bytes.starts(with: gzMagic) {
            throw DownloadManagerError.notAnArchive
        }
    }

    private func extract(archivePath: URL, to destination: URL, stripComponents: Int) throws {
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        var args = ["-xf", archivePath.path, "-C", destination.path]
        if stripComponents > 0 {
            args.append("--strip-components=\(stripComponents)")
        }
        process.arguments = args

        let stderrPipe = Pipe()
        process.standardError = stderrPipe

        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let msg = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown tar error"
            throw DownloadManagerError.extractionFailed(msg)
        }
    }
}