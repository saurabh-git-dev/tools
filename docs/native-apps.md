# Native apps

Windows, Linux, Android and iOS apps wrap the same site in a thin
[Tauri 2](https://tauri.app) shell (`src-tauri/`). The built site (`dist/`)
is bundled inside the app, so every tool works offline exactly as on the web,
and a tool added under `src/actions/` shows up in all the apps with no extra
work. Native code is only for what a browser can't do: Local share, which
finds devices on the local network and pairs, chats, calls and sends files
with them directly (see [local-share.md](local-share.md)).

| Platform | Files | Runs on |
|---|---|---|
| Windows x64 | `…_x64-setup.exe` (installer), `…_x64_en-US.msi` | Windows 10/11 (WebView2) |
| Linux x64 | `.AppImage`, `.deb`, `.rpm` | glibc 2.35+ (Ubuntu 22.04, Debian 12, Fedora 36 …) |
| Linux arm64 | `.AppImage`, `.deb`, `.rpm` | same, on ARM (Raspberry Pi 5, ARM laptops) |
| Android | `…_android.apk` (arm64, armv7, x86_64) | Android 7+ |
| iOS | not built by CI yet; build locally (see [Building locally](#building-locally)) | iOS 15+ |

## Inside the app

- The page is served from the app's own origin with the same cross-origin
  isolation headers as the site (`app.security.headers` in
  `src-tauri/tauri.conf.json`), so multi-threaded WASM engines still work.
- `isNativeApp()` (`src/pwa/install.svelte.ts`) tells the page it is inside
  the app; the service worker is skipped there because every file is already
  bundled.
- Camera, microphone and screen capture are allowed for the app's own page
  (`on_permission_request` in `src-tauri/src/lib.rs`). On Linux the app also
  switches on WebKitGTK's media stream and WebRTC settings, which are off by
  default; on Android, `src-tauri/scripts/android-init.sh` adds the camera,
  microphone and network permissions, and the system asks for the camera and
  microphone the first time. It also pads the app by the system bars'
  insets, since Android draws apps edge to edge, so the header never sits
  under the status bar. On iOS, `src-tauri/Info.ios.plist` adds the camera,
  microphone and local network usage descriptions the system's own
  permission prompts (camera/microphone, and Local share's local network
  access) need; Tauri merges it into the generated Info.plist.
- Links that leave the app (a scanned QR code's web page, email, phone
  number or map) open in the system's browser or app through
  `app_open_url` (`src-tauri/src/lib.rs`, called by `src/core/open-link.ts`);
  script and local-file links are refused.
- Local share runs in the native side (`src-tauri/src/local/`), started with
  the app; on Android it holds a Wi-Fi multicast lock so discovery works, and
  on iOS it needs the Local Network permission (see above).
- Linux uses the system WebKitGTK rather than Chromium: video tools fall back
  to ffmpeg.wasm where WebCodecs is missing.

## Share with Tools

Files can be shared to the app from outside it (`src-tauri/src/shared.rs`,
`src/ui/connect/ShareDialog.svelte`):

- **Windows**: "Share with Tools" in Explorer's right-click menu for any
  file (Windows 11: under "Show more options"). Added by the installer
  (`src-tauri/windows/share-menu.nsh`) and the MSI (`share-menu.wxs`).
- **Linux**: Tools is listed under "Open With" for common file types
  (`src-tauri/linux/tools.desktop`, `Exec=tools %F`).
- **Android**: "Share with Tools" in the share sheet, for one or several
  files of any type, or text (`src-tauri/scripts/android-init.sh` adds the
  intent filters; MainActivity copies the files into the app).
- **iOS**: not set up yet; it would need a separate Share Extension app
  target, beyond what `tauri ios init` scaffolds.

A second launch with files hands them to the running app
(`tauri-plugin-single-instance`). The app then asks where they go: a new
device by QR code (P2P), a device connected by code, a saved Local share
device (sent when it is back, if it is away, for up to 10 minutes), a
nearby device, a browser on the Wi-Fi (A2B), or a tool.

## Releases

Every merge to `main` runs `.github/workflows/release.yml`:

1. **Version**: the next semver from the commit messages since the last
   `v*` tag. A breaking change (`feat!:`, `fix!:` or "BREAKING CHANGE") bumps
   major, `feat:` bumps minor, anything else bumps patch. Merge commits carry
   the PR title, so title a PR `feat: …` for a minor release.
2. **Site**: checked, tested, built and published to GitHub Pages.
3. **Apps**: Windows, Linux x64, Linux arm64 and Android are built in
   parallel with that version. (iOS isn't built by CI yet; see
   [iOS](#ios) below.)
4. **Release**: the commit is tagged `vX.Y.Z` and a GitHub release is created
   with all the app files and generated notes.

Pull requests that change `src-tauri/` or the workflow run the app builds
too, without releasing.

### Android signing

Add these repository secrets (Settings → Secrets and variables → Actions) so
every APK is signed with the same key and installs as an update over the
last one. Without them each APK is signed with a throwaway key.

```sh
keytool -genkey -v -keystore tools-release.jks -alias tools -keyalg RSA -keysize 4096 -validity 10000
base64 -w0 tools-release.jks
```

| Secret | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | the base64 output |
| `ANDROID_KEYSTORE_PASSWORD` | keystore password |
| `ANDROID_KEY_ALIAS` | `tools` |
| `ANDROID_KEY_PASSWORD` | key password (often the same) |

Keep the `.jks` file and passwords safe: losing them means users have to
uninstall to get updates.

Windows and Linux builds are unsigned; Windows SmartScreen asks "More info →
Run anyway" on first launch until a code-signing certificate is added.

### iOS

`src-tauri/scripts/ios-init.sh` and `src-tauri/Info.ios.plist` (camera,
microphone and local network usage descriptions) make the iOS target
buildable, but no CI job builds it yet: GitHub Apps need a separate
`workflows` permission to add or change files under `.github/workflows/`,
which this project's isn't set up with. Building for the iOS Simulator needs
no Apple Developer account or signing, so the smallest addition is a job
like this (modeled on `android` in `release.yml`), added by hand once that
permission is granted:

```yaml
  ios:
    needs: version
    runs-on: macos-15
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 22
          cache: npm
      - uses: dtolnay/rust-toolchain@stable
        with:
          targets: aarch64-apple-ios-sim
      - uses: Swatinem/rust-cache@v2
        with:
          workspaces: src-tauri
      - run: npm ci
      - run: src-tauri/scripts/ios-init.sh
      - run: npx tauri ios build --target aarch64-sim --debug --ci --config '{"version":"${{ needs.version.outputs.version }}"}'
        env:
          APP_VERSION: ${{ needs.version.outputs.version }}
      - name: Zip the Simulator app
        run: |
          mkdir -p out
          app=$(find src-tauri/gen/apple/build -name '*.app' -type d | head -1)
          ditto -c -k --sequesterRsrc --keepParent "$app" "out/Tools_${{ needs.version.outputs.version }}_ios_simulator.zip"
      - uses: actions/upload-artifact@v4
        with:
          name: app-ios-simulator
          if-no-files-found: error
          path: out/*.zip
```

Add `ios` to the `release` job's `needs:` too, so a broken iOS build blocks
the release the same way a broken desktop or Android one does.

A real device or App Store/TestFlight build needs a Mac, Xcode, and an
enrolled Apple Developer account (the paid Program, for App Store
distribution); there isn't one set up for this project. Once there is one,
the `ios` job would need these repository secrets, the same way the
`android` job switches from a throwaway key to `ANDROID_KEYSTORE_BASE64`
once it's set:

| Secret | Value |
|---|---|
| `APPLE_TEAM_ID` | the 10-character Team ID (Apple Developer portal) |
| `APPLE_API_KEY_ID`, `APPLE_API_ISSUER`, `APPLE_API_KEY_P8` | an App Store Connect API key, for automatic signing |

`tauri.conf.json`'s `bundle.iOS.developmentTeam` (or an `APPLE_DEVELOPMENT_TEAM`
environment variable) would also need the team ID, and a build targeting a
device or the App Store (`--export-method app-store-connect`, say) would
replace the Simulator-only `aarch64-sim` build.

## Building locally

```sh
npm ci
npm run tauri dev                      # desktop window with hot reload
npm run tauri build                    # installers in src-tauri/target/release/bundle/
src-tauri/scripts/android-init.sh && npm run tauri android dev   # needs Android SDK + NDK
src-tauri/scripts/ios-init.sh && npm run tauri ios dev           # needs a Mac with Xcode
```

Linux needs `libwebkit2gtk-4.1-dev librsvg2-dev patchelf`; see
[Tauri's prerequisites](https://tauri.app/start/prerequisites/).
