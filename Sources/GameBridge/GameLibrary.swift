import Foundation
import AppKit

/// A single game saved in the user's library, so they don't have to
/// re-pick the .exe every time. Each game remembers its own runner,
/// window mode and size.
struct LibraryGame: Identifiable, Codable, Equatable {
    var id: String { path }
    var name: String
    var path: String
    var runnerID: String?
    var displayMode: DisplayMode = .fullscreen
    var windowWidth: Int = 1280
    var windowHeight: Int = 800

    var iconFileURL: URL {
        let safeName = id.replacingOccurrences(of: "/", with: "_")
        return GameLibrary.iconsDirectory.appendingPathComponent(safeName + ".png")
    }
}

/// Persists the user's game list + icons to ~/Library/Application Support/GameBridge.
final class GameLibrary: ObservableObject {
    @Published var games: [LibraryGame] = []

    static let supportDirectory: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GameBridge", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static let iconsDirectory: URL = {
        let dir = supportDirectory.appendingPathComponent("Icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static let libraryFile = supportDirectory.appendingPathComponent("library.json")

    init() { load() }

    func load() {
        guard let data = try? Data(contentsOf: Self.libraryFile),
              let decoded = try? JSONDecoder().decode([LibraryGame].self, from: data) else { return }
        games = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(games) else { return }
        try? data.write(to: Self.libraryFile)
    }

    /// Adds a game picked via NSOpenPanel, guessing its name from the filename
    /// and trying to grab an icon for it.
    @discardableResult
    func addGame(path: String, runnerID: String?) -> LibraryGame {
        if let existing = games.first(where: { $0.path == path }) { return existing }

        let rawName = (path as NSString).lastPathComponent
        let name = rawName.replacingOccurrences(of: ".exe", with: "", options: .caseInsensitive)
        let game = LibraryGame(name: name, path: path, runnerID: runnerID)
        extractIcon(for: game)
        games.append(game)
        persist()
        return game
    }

    func removeGame(_ game: LibraryGame) {
        games.removeAll { $0.id == game.id }
        try? FileManager.default.removeItem(at: game.iconFileURL)
        persist()
    }

    func update(_ game: LibraryGame) {
        guard let idx = games.firstIndex(where: { $0.id == game.id }) else { return }
        games[idx] = game
        persist()
    }

    func icon(for game: LibraryGame) -> NSImage {
        if let data = try? Data(contentsOf: game.iconFileURL), let img = NSImage(data: data) {
            return img
        }
        return NSWorkspace.shared.icon(forFile: "/System/Applications/Utilities/Terminal.app")
    }

    /// Lets the user pick a custom .png/.icns for a game — useful because macOS
    /// can't read icons embedded inside a Windows .exe's PE resources, so
    /// auto-extraction only gives a generic file icon.
    func chooseCustomIcon(for game: LibraryGame) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = []
        panel.canChooseFiles = true
        panel.title = "Choose icon"
        guard panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url) else { return }
        saveIcon(image, for: game)
    }

    private func extractIcon(for game: LibraryGame) {
        // macOS has no built-in way to read icons out of a Windows .exe's PE
        // resource table, so this falls back to the generic executable icon.
        // Users can override it via chooseCustomIcon(for:).
        let icon = NSWorkspace.shared.icon(forFile: game.path)
        saveIcon(icon, for: game)
    }

    private func saveIcon(_ icon: NSImage, for game: LibraryGame) {
        icon.size = NSSize(width: 128, height: 128)
        guard let tiff = icon.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: game.iconFileURL)
        objectWillChange.send()
    }
}