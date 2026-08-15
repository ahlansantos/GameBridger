# GameBridge

<img src="pictures/runner.png" alt="GameBridge" width="600">


GameBridge is a native macOS game porting tool and runner manager built with Swift and SwiftUI. It provides an interface to configure and run Windows executables (`.exe`) on Apple Silicon using multiple compatibility engines.

## Features

- **Multiple Engines**: Auto-detects Apple GPTK 3, GPTK 4 (Beta 2), Wine Staging (Homebrew and local), and CrossOver.
- **One-Click Downloads**: Fetches and installs the latest ARM64 Wine Staging builds from GitHub releases with built-in archive verification.
- **Async Launcher**: Launches games in the background - the app stays fully responsive during execution.
- **Stop All**: Instantly terminates hanging prefixes, `wineserver`, and all wine processes.
- **Live Logs**: Dedicated Logs tab with real-time `stdout`/`stderr` output from Wine and running games.
- **Advanced Configuration**:
  - DirectX translation: DXVK, D3DMetal, DXMT, Native.
  - Performance HUD: MetalHUD for D3DMetal/DXMT.
  - Windows version emulation: Windows 11, 10, 7, XP.
  - Esync, Msync, CSMT, and large address aware toggles.

## Requirements

- macOS 14.0 (Sonoma) or newer
- Apple Silicon (M1/M2/M3/M4) recommended

## Installation

### Homebrew (recommended)

```bash
brew tap ahlansantos/gamebridge
brew install --cask gamebridge
```

GameBridge isn't notarized (no paid Apple Developer account), so Homebrew is the easiest way to get an unquarantined build without fighting Gatekeeper by hand. See the `homebrew-tap/` folder in this repo for the cask formula.

### Build it yourself

```bash
git clone https://github.com/ahlansantos/GameBridge.git
cd GameBridge
swift run GameBridge
```

You'll need to add GPTK3 yourself on first run (Runners tab > Download).

## Build Instructions

```bash
swift build
swift run
```

Or open the project in Xcode and run the `GameBridge` scheme (`Cmd + R`).

## Important Notes

~~ Apple GPTK**: Due to file size and licensing restrictions, GPTK binaries are not stored in the source repository. GPTK3 is bundled in the release binary. GPTK 4 support is planned for a future update. ~~

## Known Issues and Limitations

- **DXVK HUD**: The DXVK performance overlay does not work. Use MetalHUD with D3DMetal or DXMT instead.
- **Winetricks**: Not implemented. The section is visible in the Advanced tab as a placeholder only. Winetricks support is planned for a future release.

## License

MIT License.
