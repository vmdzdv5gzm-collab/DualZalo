# DualZalo

Run two or more completely independent **Zalo** accounts simultaneously on **macOS** and **Windows** — without session logouts, single-instance lock collisions, or Keychain conflicts.

---

## Features

- **Isolated Native Desktop Instances:** Launches multiple independent instances of official Zalo PC with separate profile home directories, user data directories, temporary/lock directories, and isolated credential storage.
- **Built-in Dual Split-Screen Web Workspace:** Side-by-side resizable split view running two simultaneous `https://chat.zalo.me` sessions with isolated cookies, storage, and voice/video call permissions.
- **1-Click Dock & Desktop Shortcuts:** Generate standalone macOS `.app` wrappers in `~/Applications` or Windows `.lnk` shortcuts on the Desktop per profile.
- **Real-Time Process Monitor & Graceful Stop:** Live running status + PID tracking, window focus switching, and graceful shutdown (never force-killing SQLite databases as the primary stop method).
- **Storage & Cache Inspector:** Per-profile disk usage breakdown (excluding user `Downloads`, `Desktop`, and `Documents` folders) with non-destructive cache clearing.
- **Menu Bar / System Tray Quick Controller:** Launch, focus, or gracefully stop profiles directly from the macOS Menu Bar or Windows System Tray.

---

## Download & Install (Free Releases)

Download the latest release from the **[GitHub Releases](../../releases)** page.

### macOS (macOS 14.0 Sonoma or later — Universal Apple Silicon & Intel)

1. Download **`DualZalo-<version>-macOS-Universal.dmg`** (or `.zip`).
2. Open the DMG and drag **`DualZalo.app`** into **`Applications`**.
3. **First launch (ad-hoc signed free build):** Because free builds are ad-hoc signed without a paid Apple Developer ID certificate, macOS Gatekeeper may show an "unidentified developer" prompt on first open. Use any of these methods once:
   - **Option A:** Right-click **`DualZalo.app`** in Applications → **Open** → **Open**.
   - **Option B:** Open **System Settings → Privacy & Security** → click **Open Anyway**.
   - **Option C (Terminal):**
     ```bash
     xattr -cr /Applications/DualZalo.app
     ```
4. Install official [Zalo Desktop](https://zalo.me/pc) in `/Applications/Zalo.app` for Native Desktop mode (optional if you only use Split View web mode).

### Windows (Windows 10 / 11 — 64-bit)

1. Download either:
   - **`DualZalo-Setup-<version>-Windows-x64.exe`** (standard installer), or
   - **`DualZalo-Portable-<version>-Windows-x64.exe`** (no installation required).
2. **First launch (unsigned free build):** If Windows Defender SmartScreen displays *"Windows protected your PC"*, click **More info** → **Run anyway**.
3. Ensure official [Zalo PC](https://zalo.me/pc) is installed (or point DualZalo to your `Zalo.exe` using **Locate…** in the sidebar).

---

## Build from Source

### macOS

Requirements: macOS 14+, Xcode 15+ (Swift 5.9+).

```bash
# Run unit tests
swift test

# Build & package Universal macOS .app, .dmg, and .zip into build/release/
./scripts/package_macos_release.sh 1.0.0
```

### Windows

Requirements: Node.js 20+ (and Windows 10/11 to package `.exe` installers).

```bash
cd windows
npm install
npm test
npm run dist:win
```

---

## Cutting a Public Release

Push a semantic version tag (`v*`) to GitHub to automatically build, test, checksum, and publish both **macOS Universal** and **Windows x64** installers via [`.github/workflows/release.yml`](.github/workflows/release.yml):

```bash
git tag v1.0.0
git push origin v1.0.0
```

---

## License

MIT License — see [LICENSE](LICENSE).
