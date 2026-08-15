import Foundation

enum RunnerType: String, CaseIterable, Identifiable {
    case gptk3
    case gptk4beta2
    case wineStaging
    case crossover

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gptk3: return "Apple GPTK 3"
        case .gptk4beta2: return "Apple GPTK 4 (Beta 2)"
        case .wineStaging: return "Wine Staging"
        case .crossover: return "CrossOver"
        }
    }

    var icon: String {
        switch self {
        case .gptk3, .gptk4beta2: return "applelogo"
        case .wineStaging: return "wineglass"
        case .crossover: return "arrow.triangle.2.circlepath"
        }
    }
}

struct DiscoveredRunner: Identifiable {
    var id: String { winePath.path }
    let type: RunnerType
    let winePath: URL
    let libPath: URL?
}

/// A downloadable engine/build the user can pick from a dropdown.
enum DownloadableBuild: String, CaseIterable, Identifiable {
    case wineStaging
    case gptk3

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wineStaging: return "Wine Staging (ARM64)"
        case .gptk3: return "Apple GPTK 3"
        }
    }

    var subtitle: String {
        switch self {
        case .wineStaging: return "One-click download, no Apple account needed"
        case .gptk3: return "Downloaded on demand from Gcenx's GitHub mirror — keeps the app small"
        }
    }

    /// Whether this build can be fetched automatically, or just opens a page.
    var isAutomatic: Bool { true }
}

/// Whether a game runs fullscreen (default Wine behavior) or inside a
/// virtual desktop window of a fixed size.
enum DisplayMode: String, Codable, CaseIterable, Identifiable {
    case fullscreen
    case windowed

    var id: String { rawValue }
    var title: String {
        switch self {
        case .fullscreen: return "Fullscreen"
        case .windowed: return "Windowed"
        }
    }
    var icon: String {
        switch self {
        case .fullscreen: return "rectangle.fill"
        case .windowed: return "macwindow"
        }
    }
}

enum DXVersion: String, CaseIterable, Identifiable {
    case dxvk = "DXVK (Vulkan → D3D9/10/11)"
    case d3dmetal = "D3DMetal (Apple, D3D11/12)"
    case dxmt = "DXMT (community, D3D11 → Metal)"
    case native = "Native / off"
    var id: String { rawValue }
}

/// Everything configurable about a single bottle (Wine prefix), surfaced
/// in the Advanced tab. Kept flat and Codable so it can be saved per-bottle.
struct BottleConfig: Codable, Equatable {
    var windowsVersion: String = "win10"
    var dxWrapper: String = DXVersion.dxvk.rawValue
    var enableEsync: Bool = true
    var enableMsync: Bool = false
    var enableHUD: Bool = false          // DXVK/MangoHud-style overlay
    var enableCSMT: Bool = true          // command stream multithreading
    var enableLargeAddressAware: Bool = true // can trigger alloc_pages_vprot crashes on some GPTK builds
    var winetricksVerbs: [String] = []   // e.g. "vcrun2019", "corefonts"
    var customEnvVars: [String: String] = [:]

    /// Turns the config into environment variables ProcessRunner can inject.
    var environment: [String: String] {
        var env: [String: String] = [:]
        env["WINEESYNC"] = enableEsync ? "1" : "0"
        env["WINEMSYNC"] = enableMsync ? "1" : "0"
        env["WINE_CSMT"] = enableCSMT ? "1" : "0"
        if enableLargeAddressAware {
            env["WINE_LARGE_ADDRESS_AWARE"] = "1"
        }
        if dxWrapper == DXVersion.dxvk.rawValue {
            env["DXVK_HUD"] = enableHUD ? "1" : "0"
        }
        if dxWrapper == DXVersion.d3dmetal.rawValue {
            env["D3DM_SUPPORT_DXR"] = "1"
            if enableHUD {
                env["MTL_HUD_ENABLED"] = "1"
            }
        }
        if dxWrapper == DXVersion.dxmt.rawValue {
            if enableHUD {
                env["MTL_HUD_ENABLED"] = "1"
            }
        }
        for (k, v) in customEnvVars { env[k] = v }
        return env
    }
}