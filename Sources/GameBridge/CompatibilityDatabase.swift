import Foundation

enum CompatStatus {
    case success, failure
}

struct CompatibilityEngineResult {
    let engineLabel: String
    let status: CompatStatus
    let notes: String
}

struct CompatibilityWarning {
    let message: String
}

struct GameCompatibilityEntry {
    let matchKeywords: [String]   // lowercase substrings matched against the game's name
    let displayName: String
    let versionTested: String
    let hardwareTested: String
    let resolutionTested: String
    let engineResults: [CompatibilityEngineResult]
    let warnings: [CompatibilityWarning]
}

/// Community/tester-sourced compatibility notes, keyed by game name.
/// Add a new `GameCompatibilityEntry` here to surface it automatically
/// in the Compatibility tab whenever a matching game is selected.
enum CompatibilityDatabase {
    static let entries: [GameCompatibilityEntry] = [
        GameCompatibilityEntry(
            matchKeywords: ["gorebox"],
            displayName: "GoreBox",
            versionTested: "1.15.14.15 Beta",
            hardwareTested: "Apple M1 8GB",
            resolutionTested: "1680×1050 (no MetalFX)",
            engineResults: [
                CompatibilityEngineResult(
                    engineLabel: "GPTK3 + DXMT",
                    status: .success,
                    notes: "Medium/Low 60 FPS (75% Res), skips intro?"
                ),
                CompatibilityEngineResult(
                    engineLabel: "GPTK3 + DXVK",
                    status: .success,
                    notes: "Same perf, plays full intro"
                ),
                CompatibilityEngineResult(
                    engineLabel: "GPTK3 + D3DMetal",
                    status: .failure,
                    notes: "Fails init dx11 / Blue Screen"
                )
            ],
            warnings: [
                CompatibilityWarning(
                    message: "Sometimes blue-screens randomly on this system — seems more frequent with Msync enabled, but not guaranteed. If you hit it, try disabling Msync (use Esync instead) in Advanced."
                )
            ]
        ),

        GameCompatibilityEntry(
            matchKeywords: ["litecraft"],
            displayName: "Litecraft",
            versionTested: "Unknown",
            hardwareTested: "Apple M1 8GB",
            resolutionTested: "1680×1050 (no MetalFX)",
            engineResults: [
                CompatibilityEngineResult(
                    engineLabel: "Wine Staging",
                    status: .failure,
                    notes: "Does not launch. Disabling Large Address Aware does not appear to resolve the issue."
                ),
                CompatibilityEngineResult(
                    engineLabel: "GPTK3 + DXMT",
                    status: .failure,
                    notes: "Game window appears and begins loading, but crashes with EXCEPTION_WINE_ASSERTION."
                )
            ],
            warnings: [
                CompatibilityWarning(
                    message: "Repeated WineD3D/OpenGL warnings may appear before the crash. The fatal error is an internal Wine virtual memory assertion (alloc_pages_vprot in virtual.c), causing EXCEPTION_WINE_ASSERTION and process exit code 105."
                )
            ]
        )
    ]

    static func entry(for gameName: String) -> GameCompatibilityEntry? {
        let lower = gameName.lowercased()
        return entries.first { entry in
            entry.matchKeywords.contains { lower.contains($0) }
        }
    }
}