# Setsuna

Setsuna is a Flutter desktop client for aria2 that combines:

- built-in aria2 management for local daily use
- remote aria2 connection profiles and task management
- desktop-focused integrations such as tray, notifications, protocol handling, UPnP/NAT-PMP, and run-at-startup

The current product goal is to cover the day-to-day workflow of a Motrix-style desktop downloader while also providing AriaNg-style remote aria2 management in a single app.

## Current Capabilities

### Built-in instance

- Managed built-in aria2 instance with start, reconnect, and settings application
- Hardened engine lifecycle: proxy environment stripping (host proxies never
  leak into downloads), SOCKS rejection for `--all-proxy`, and automatic RPC
  port-conflict recovery with persistence and a user-visible notice
- `--detach-share-only` on Aria2 Next engines so seeding tasks do not consume
  concurrent-download slots
- Built-in aria2 settings page with desktop-oriented options
- Session reset tool for built-in aria2 recovery
- BT and seeding support, including seeding-aware task state handling
- UPnP / NAT-PMP integration for built-in aria2

### Remote instances

- Saved remote RPC profiles with protocol, host, port, secret, RPC path, and custom RPC headers
- Remote aria2 global settings page for common transfer, BT, network, and proxy options
- Remote status and maintenance page with runtime summary, save session, and stopped-record cleanup
- Unified download list and task operations across connected built-in and remote instances

### Download workflow

- Add tasks through URI, Torrent, and Metalink
- Optional magnet metadata-only flow: stage magnets with `pause-metadata`,
  pick files once the torrent metadata arrives, and resume; canceling removes
  the staged task entirely
- Pause, resume, retry (with rollback on partial re-submission), remove, open
  folder, and batch task actions across instances
- Task details dialog with Overview / Pieces / Files / Options / Trackers /
  Peers tabs: piece-map visualization, BT swarm health estimation, peer client
  identification with per-peer piece bars, copy-magnet-link action, and live
  per-task option editing (`getOption`/`changeOption`) gated by aria2 status
  rules
- IDM-style file-category routing: extension-based subdirectory rules applied
  to URI tasks at add time
- BT seeding detection aligned with aria2 task semantics

### Speed control

- Status-bar speed capsule: tap or long-press for a quick up/down limit editor
- Global speed-limit settings card with an optional weekday + time-window
  schedule (overnight windows supported); the scheduler passively pushes or
  releases `max-overall-*-limit` without ever mutating user-configured values
- Per-task download/upload limits through the details dialog options tab

### Automation

- Shut down after downloads complete, with a cancellable 60-second countdown;
  new activity cancels it automatically (seeding does not block shutdown)
- Clipboard monitoring for http(s)/ftp/magnet/thunder links with self-copy
  suppression and size guards; detected links open the add-task dialog
  prefilled
- Daily background update check against GitHub Releases plus a manual check in
  maintenance settings

### Desktop shell

- System tray integration
- Desktop notifications
- Protocol handling for supported external download links
- Run-at-startup integration
- Optional custom title bar and window behavior controls

## Supported Platforms

- Windows
- macOS 12.0 or newer
- Linux

Desktop integration quality is currently strongest on Windows, which is the primary development target. macOS builds target the Xcode version shipped on GitHub's `macos-latest` runner image.

## Development

### Prerequisites

- Flutter SDK compatible with this repository
- Dart SDK compatible with the installed Flutter SDK
- Platform toolchain for your target desktop OS

### Common commands

```bash
flutter pub get
flutter run -d windows
flutter analyze
flutter test
flutter build windows --release
```

Debug builds look for a local aria2 core in `SETSUNA_CORE_DIR`, `.dev-core/core`,
or the application support directory. Prepare the checked-in development core
once before the first `flutter run`:

```bash
./tool/prepare_dev_core.sh
```

On Windows PowerShell, run
`./tool/prepare_aria2_next.ps1 -Target windows-x64 -Destination .dev-core/core`.
Release packages continue to use the bundled core only.

### Reproducible desktop releases

Release builds download the platform-specific Aria2 Next binary described in
`tool/aria2_next_release.json`, verify its SHA-256 checksum, and run a process
and JSON-RPC smoke test before packaging it with Setsuna. The engine license and
exact source link are included beside the binary.

Use the checked-in helpers instead of reusing an existing `build/` directory.
On Windows:

```powershell
.\tool\build_windows_release.ps1 -BuildName 1.1.0 -BuildNumber 1
```

On macOS for local package validation (both architectures cross-compile on an
Apple Silicon host):

```bash
MACOS_AD_HOC_SIGNING=true \
  tool/package_macos_release.sh macos-arm64 1.1.0 1 local arm64 dist
MACOS_AD_HOC_SIGNING=true \
  tool/package_macos_release.sh macos-x64 1.1.0 1 local x64 dist
```

On Linux x64:

```bash
tool/package_linux_release.sh \
  linux-x64 linux-x64 x64 amd64 1.1.0 1 local x64 dist
```

On Linux ARM64:

```bash
tool/package_linux_release.sh \
  linux-arm64 linux-arm64 arm64 arm64 1.1.0 1 local arm64 dist
```

Runtime settings, logs, and session files are rejected from every release
artifact. GitHub Actions publishes a Windows x64 ZIP and Linux x64/ARM64
tarballs and Debian packages, then attaches Apple Silicon and Intel macOS DMGs
when the macOS job succeeds.

Both macOS packages are cross-compiled on the Apple Silicon `macos-latest`
image, so no Intel runner is required. The macOS job is deliberately
non-blocking: if those runners are unavailable, the Windows and Linux release
still publishes, and the macOS job attaches its DMGs to the same release once
it finishes.

### Releasing

`pubspec.yaml` is the single source of truth for the version. `1.1.0+1` means
version name `1.1.0` and build number `1`; build numbers increment on every
release. Pushing a matching tag builds and publishes all platforms:

```bash
# 1. Bump the version in pubspec.yaml (for example to 1.1.1+2) and commit it.
# 2. Tag the commit and push the tag.
git tag v1.1.1
git push origin v1.1.1
```

The workflow rejects tags that do not match `pubspec.yaml`, tags whose commit is
not on the default branch, and non-positive build numbers. It checks formatting,
analysis, and tests before building, then publishes a GitHub release named after
the tag with generated release notes and a SHA-256 checksum file.

Tags with a pre-release suffix such as `v1.2.0-rc.1` are published as
pre-releases. The in-app update check reads `/releases/latest`, which excludes
pre-releases, so stable users are never prompted to install one. Releases stay
in order across the migration from the old commit-count tags: `1.1.0` sorts
above every `1.0.x` release, so installed copies still detect the update.

When all of these GitHub Actions secrets are configured, published macOS
packages use Developer ID signing and Apple notarization:
`MACOS_CERTIFICATE_BASE64`, `MACOS_CERTIFICATE_PASSWORD`,
`MACOS_SIGNING_IDENTITY`, `MACOS_NOTARY_APPLE_ID`, `MACOS_NOTARY_TEAM_ID`, and
`MACOS_NOTARY_PASSWORD`. The certificate must be a base64-encoded Developer ID
Application PKCS #12 file, and the notarization password must be an app-specific
password. Without `MACOS_CERTIFICATE_BASE64`, the release workflow produces
ad hoc-signed, non-notarized macOS DMGs, which may require a Gatekeeper override
before first use.

### Application data and credentials

- Configuration, session state, and logs use the platform application support
  directory rather than the executable directory.
- Existing portable `data/` directories are copied on first launch. The source
  directory is retained as a recovery backup and migration is safe to retry.
- RPC secrets and custom RPC headers are stored with
  `flutter_secure_storage` on Windows (Credential protection) and Linux (Secret
  Service). macOS uses a small native bridge to the login keychain instead: the
  plugin's data-protection keychain requires a team-signed entitlement, which
  ad-hoc release packages do not have. Credentials are removed from the JSON
  after verified migration.
- If secure storage is unavailable, Setsuna keeps legacy data intact and
  refuses to rewrite credentials as plaintext.

Linux development requires `libsecret-1-dev`; packaged applications require
`libsecret-1-0` and an available Secret Service provider such as GNOME Keyring
or KWallet.

```bash
sudo apt-get install libsecret-1-dev libsecret-1-0 gnome-keyring
```

The built-in engine is Aria2 Next, launched as a separate process and managed
through the aria2-compatible JSON-RPC interface. Windows, macOS, and Linux
release packages all include the matching platform binary. Development builds
without a packaged core continue to support remote aria2 instances.

### Runtime architecture

- Repository classes own schema-versioned, atomic JSON persistence.
- RPC clients connect lazily, apply custom headers to HTTP and WebSocket
  transports, and never automatically replay a non-idempotent request after it
  may have been sent.
- Download polling is application-scoped. A failed instance retains its last
  successful task snapshot as stale data without clearing healthy instances.
- Polling uses an AriaNg-style two-phase refresh: cheap basic-field
  projections every tick, with a full `files`/`bittorrent` re-fetch only when
  the projected snapshot actually changed. `aria2.getGlobalStat` rides the
  same multicall and feeds the status bar and tray speeds.

### Project structure

```text
lib/
  app.dart
  constants/
  generated/
  l10n/
  models/
  pages/
  services/
  utils/
test/
```

## Roadmap

Deferred for now, in rough priority order:

- ED2K support surface (the bundled Aria2 Next engine can provide it; needs
  dedicated RPC/UI design)
- Local HTTP API for browser-extension integration
- A lightweight/headless mode that keeps downloads running with the window
  closed

## Notes

- Built-in instance management remains the primary product path.
- Remote instance management is designed as a desktop companion workflow, not a browser-style frontend clone.

## License

[GPLv3](LICENSE)

## Acknowledgements

- [Aria2 Next](https://github.com/AnInsomniacy/aria2-next)
- [aria2](https://aria2.github.io/)
- [Flutter](https://flutter.dev/)
