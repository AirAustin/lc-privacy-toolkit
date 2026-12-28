![Privacy Toolkit for LiveContainer • iOS 15+ • ARM64 • EN/PL](docs/assets/cover.svg)

# ⚠️‼️ DISCLAIMER: THIS PROJECT HAS BEEN FULLY DEVELOPED WITH THE USE OF AI ⚠️‼️
**The whole project was made using Astra/Carbon. I am only responsible for providing the idea and testing, while chat was responsible for building. I cannot claim I understand or have manually reviewed the code. Bugs and issues are expected. Use at your own risk and please use the toolkit responsibly.**

# Privacy Toolkit v3.1 for LiveContainer

**Privacy Toolkit** assigns a coherent, persistent iPhone hardware and software profile to an app container in LiveContainer without a jailbreak. **PrivacyDiag 3.0** audits real iOS system APIs, verifies screen and view geometry, detects cross-layer inconsistencies, and tests data isolation between separate containers.

[Installation](#installation) · [Profiles](#profiles) · [PrivacyDiag 3.0](#privacydiag-30) · [Isolation Test](#isolation-test) · [Building](#building) · [Scope & Limitations](docs/PARAMETER_AND_ISOLATION_MATRIX.md)

| Component | Purpose | Artifact |
| --- | --- | --- |
| [Privacy Toolkit](Tweak/) | In-process privacy, anti-fingerprinting, and storage isolation tweak with a native mint-navy control panel | `PrivacyToolkit.dylib` |
| [PrivacyDiag 3.0](DiagnosticApp/) | Standalone diagnostic app with automated API consistency checks, screen geometry analysis, Before/After diffs, Container A/B isolation verdicts, and v3 Markdown/JSON reports | `PrivacyDiagnostic.ipa` |

Both components operate independently and target **ARM64 on iOS 15.0+**. Actual behavior depends on the host iOS version, guest application architecture, and LiveContainer configuration.

## Installation

1. Download **Privacy Toolkit v3.1** from [GitHub Releases](https://github.com/AirAustin/lc-privacy-toolkit/releases), download the **LiveContainer-PrivacyToolkit-ARM64** artifact from a successful run in the **Actions** tab, or [build the project locally](#building). Extract the archive and transfer the files to your iPhone.
2. In LiveContainer, import `PrivacyToolkit.dylib` into the **Tweaks** folder assigned to your target app and make sure tweak injection is enabled for that app. When upgrading from an older build, keep only a single copy of `PrivacyToolkit.dylib` in the active tweaks folder.
3. Launch the guest app and tap the floating **PT** button to open the settings panel (the interface defaults to **English** and can be switched between **English** and **Polish** per container under **Interface Language**). You can also open the panel with a three-finger double tap or by shaking the device when those gestures are enabled.
4. Optionally install `PrivacyDiagnostic.ipa` in LiveContainer via **Apps → +** (the interface also defaults to **English** and can be switched between **English** and **Polish** per container via the globe button in the navigation bar). Upon launch, the **Audit** tab automatically evaluates cross-API consistency and screen geometry. To compare readings before and after enabling the tweak, run PrivacyDiag once without PT, save a baseline snapshot, enable PT for the same container, relaunch, and open the **Before / After** tab.

## Profiles

<table>
<tr>
<td width="34%" align="center" valign="top">
<img src="docs/assets/panel.svg" width="246" alt="Mockup of the PT control panel showing an iPhone 17 Pro profile card, profile generator button, and gesture settings"><br>
<sub>PT in-app panel mockup</sub>
</td>
<td valign="top">
<h3>First Launch</h3>
<p>When launched inside a new LiveContainer instance that has no existing configuration, PT automatically generates and persists a complete device profile. Subsequent launches in that container reload the saved settings.</p>
<h3>Changing Hardware</h3>
<p>Selecting a device preset updates the model, compatible iOS release, and storage tier while preserving existing container identifiers. Carrier and radio network settings can be adjusted independently.</p>
<h3>Generating a New Coherent Profile</h3>
<p>The profile generator previews a newly randomized, internally consistent identity before applying it. Applying a new profile rotates device/vendor identifiers (such as IDFV and Firebase Installation ID) as well as isolated Keychain and WebKit namespaces, which may sign out active sessions.</p>
<p>Always close and relaunch the guest app after switching profiles so cached frameworks and active WebKit processes pick up the updated parameters.</p>
</td>
</tr>
</table>

### What the Profile Generator Coordinates

| Catalog | Coordinated Dependencies |
| --- | --- |
| **31 iPhone models** | iPhone 11 through iPhone 17 series, including mini, Plus, Pro, Pro Max, 16e, 17e, Air, and SE (2nd & 3rd gen). Each model locks in its real board ID, Apple GPU family, RAM size, pixel/point resolution, scale factor, 60/120 Hz refresh rate, cellular capability, and Face ID / Touch ID biometry. |
| **24 iOS releases** | Curated releases across iOS 16, 17, 18, and 26. The generator enforces each model's minimum supported OS and release timeline, pairing matching Apple build numbers and Darwin kernel versions. |
| **20 SIM variants** | 18 carrier brands across 4 host radio networks in Poland (MCC `260`), distinguishing MVNO SIM card codes from underlying radio networks and selecting LTE or 5G NSA based on hardware capability. |
| **PL regional preset** | Polish preferred language and keyboard layout, `Europe/Warsaw` time zone, 24-hour clock format, Gregorian calendar, and metric measurement units. |

[Device & OS Catalog](Tweak/Sources/PTProfileCatalog.h) · [SIM & Network Reference (PL)](docs/SIM_PL.md)

PT stores per-container configuration at `<container>/Library/Application Support/PrivacyToolkit/config.json`. Configuration files can be exported and imported from the panel. Importing a JSON file originating from a different container automatically rotates identifiers and data namespaces to prevent accidental cross-container correlation. Manual edits to raw JSON fields may break catalog consistency rules.

## PrivacyDiag 3.0

`PrivacyDiagnostic.ipa` is a diagnostic companion (it never hooks or modifies system parameters, writing canary tokens only into its own app stores when explicitly triggered during an isolation test). Version **3.0** introduces a dark mint-navy interface aligned with the tweak panel and four dedicated workspaces:

- **Audit** — Automatically cross-checks over 130 real API probes across C/POSIX (`sysctlbyname`, `sysctl`, `uname`, `statfs`, `stat`, `clock_gettime`, `localtime_r`, `getenv`, `getifaddrs`), Mach (`host_info`), CoreFoundation, Objective-C/UIKit, and `WKWebView` JavaScript. Flags hard API contradictions, hardware specification mismatches, and LiveContainer/dyld/VPN environment exposure.
- **Screen & View Geometry Diagnostics** — Built into the Audit view and v3 reports; compares `UIScreen.bounds`, `UIScreen.nativeBounds`, `scale` / `nativeScale` (including `2.88x` iPhone mini downsampling), `UIScreen.fixedCoordinateSpace`, `UIWindowScene.coordinateSpace.bounds`, `statusBarFrame`, `UIWindow.bounds` vs `UIWindow.frame` centering offsets, `safeAreaInsets` (Home Button vs Notch vs Dynamic Island), `UIViewController` view dimensions, and `WKWebView` viewport metrics (`screen.width×height`, `window.innerWidth×innerHeight`, `devicePixelRatio`).
- **Live Reads** — Full categorized raw readouts from every probed native and WebKit API, with instant search and tap-to-copy inspection.
- **Before / After** — Diffs current readings against a saved pre-tweak baseline (`Documents/PrivacyDiagnostic_Baseline.json`) with `All`, `Changed`, and `Unchanged` filters.
- **Containers A/B** — Side-by-side isolation analyzer comparing Container A against Container B across sandbox paths, `IDFV`, `IDFA`, `WKWebsiteDataStore` UUIDs, and 22 canary storage channels, labeling every channel as isolated or leaked while warning if both snapshots came from the same container.
- **Structured Reports 3.0** — One-tap export or copy of clean Markdown (`.md`) and full JSON (`.json`) v3 reports featuring an executive summary, error and warning callouts, screen layer tables, Container A/B isolation tables, and escaped raw/diff API tables.

## Isolation Test

![Example of an expected persistent marker lifecycle: written in Container A, absent in Container B, and preserved upon returning to Container A.](docs/assets/containers.svg)

Enable PT for PrivacyDiag and create two separate containers (**Container A** and **Container B**) of the app in LiveContainer without cloning container data. Keep their profiles intact and avoid running data-wipe actions during the test.

1. **Container A** — Open the **Containers A/B** tab, trigger step **1** to write a fresh `PD-<UUID>` canary token across all 22 storage channels, and export `PrivacyDiag_ContainerA.json` to the iOS Files app (or copy it to the clipboard if pasteboard isolation is disabled). Clipboard marker writing is optional.
2. **Container B** — Close Container A, switch to Container B in LiveContainer, open **Containers A/B**, and use step **2** to load `PrivacyDiag_ContainerA.json` from Files (or clipboard). PrivacyDiag automatically compares Container A and Container B across every identity and storage channel and highlights any shared state.
3. **Return to Container A** — Switch back to Container A and refresh readings (read-only, without generating new markers). Persistent stores should still hold the original `PD-…` token, whereas volatile RAM stores, caches, and temporary directories may clear after process termination.

Read errors or WebKit timeouts are marked inconclusive and do not confirm isolation. Canary tests verify local storage separation inside PrivacyDiag; always verify account session visibility separately inside your target application.

### Settings That Affect Results

- **Screen Bounds** — Overriding logical `UIScreen.bounds` for system UIKit callers is enabled by default and preserved across profile regenerations. If a guest app exhibits clipped layouts, disable the logical `UIScreen.bounds` override for system frameworks and relaunch the app.
- **WebKit Data Store** — By default, PT assigns an isolated persistent `WKWebsiteDataStore` with a dedicated UUID when supported by the host OS (iOS 17+), falling back to an ephemeral non-persistent RAM store on older systems.
- **Private Safari Sign-In** — Requests ephemeral (`prefersEphemeralWebBrowserSession`) sessions for `ASWebAuthenticationSession`. This does not affect standard external Safari tabs or credentials stored directly by the app. The last session launch status can be inspected in PT under **Data Isolation**.
- **CoreTelephony** — On newer iOS SDKs, deprecated `CTCarrier` fields natively return placeholder values such as `--` and `65535`. Check the PT panel to view the active simulated SIM brand and radio network.

> [!IMPORTANT]
> Privacy Toolkit operates strictly in-process inside the guest application. It cannot isolate out-of-process system daemons, data manually cloned with a container, or server-side account state. Always redact identifiers, network addresses, and private file paths before sharing diagnostic reports, and never publish your container `config.json`.

## Building

On macOS with Xcode Command Line Tools and the `iphoneos` SDK installed, build both ARM64 artifacts from the repository root with a single command:

```bash
bash scripts/build_all.sh
```

Compiled artifacts are placed in `dist/` (git-ignored):
- `dist/PrivacyToolkit.dylib`
- `dist/PrivacyDiagnostic.ipa`

You can also build either component individually with `bash scripts/build_tweak.sh` or `bash scripts/build_diagnostic_ipa.sh` (Theos is also supported via `Tweak/Makefile` and `DiagnosticApp/Makefile` when `$THEOS` is configured).

[GitHub Actions](.github/workflows/build-ios-arm64.yml) runs automated C and Objective-C verification suites (`tests/profile_catalog.c` and `tests/profile_config.m`), compiles both ARM64 binaries on macOS, validates the `.ipa` bundle and Mach-O architectures, and generates `SHA256SUMS`. After extracting a build artifact on macOS, verify integrity with:

```bash
shasum -a 256 -c SHA256SUMS
```

The workflow can also be triggered manually via **Actions → Run workflow**.

## Documentation

- [On-device installation, testing workflow, and sign-in diagnostics (PL)](docs/TESTING_GUIDE_PL.md)
- [Parameter coverage, storage isolation behavior, and technical limitations (PL)](docs/PARAMETER_AND_ISOLATION_MATRIX.md)
- [Polish SIM card & radio network catalog reference (PL)](docs/SIM_PL.md)
- [PrivacyDiag app icon artwork and source assets (PL)](docs/APP_ICON.md)
