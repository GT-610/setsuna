# Setsuna

Setsuna is a cross-platform desktop download manager built on aria2. It runs a
local engine for everyday downloads and can connect to remote aria2 instances
when you need them, all in one task list.

## What it does

- **Local engine, no setup.** The bundled aria2 engine starts in the background.
  A missing or failed engine shows its reason in the empty state, with a retry
  that stays on the same screen.
- **One task list.** Downloads from the local engine and every connected remote
  instance are merged, filtered, searched and sorted together.
- **Add anything.** One form accepts links, magnets, `.torrent` and `.metalink`
  input; optional fields live in a collapsed advanced section.
- **Full task control.** Pause, resume, retry, remove, remove with files, open
  file or folder, and per-task options while the task is stopped.
- **Desktop behavior.** Tray, notifications, protocol links (`magnet:`,
  `thunder://`), clipboard monitoring, run at startup, a speed-limit schedule and
  an optional shutdown when everything finishes.

## Platforms

- Windows (primary target, published releases)
- macOS 12 or newer
- Linux

## Development

Prerequisites: a Flutter SDK that matches `pubspec.yaml`, its bundled Dart SDK,
and the platform toolchain for your target.

```bash
flutter pub get
flutter run -d windows
flutter analyze
flutter test
flutter build windows --release
```

Debug builds look for a local aria2 core in `SETSUNA_CORE_DIR`, then
`.dev-core/core`, then the application support directory. Prepare the
development core once:

```bash
./tool/prepare_dev_core.sh
```

On Windows PowerShell:

```powershell
./tool/prepare_aria2_next.ps1 -Target windows-x64 -Destination .dev-core/core
```

Release packages use only the bundled core.

## Releases

Release packages download the Aria2 Next binary described in
`tool/aria2_next_release.json`, verify its SHA-256 checksum, run a process and
JSON-RPC smoke test, then package it with Setsuna; the engine license and source
link ship beside the binary.

```powershell
.\tool\build_windows_release.ps1 -BuildName 1.1.0 -BuildNumber 1
```

```bash
MACOS_AD_HOC_SIGNING=true \
  tool/package_macos_release.sh macos-arm64 1.1.0 1 local arm64 dist
tool/package_linux_release.sh \
  linux-x64 linux-x64 x64 amd64 1.1.0 1 local x64 dist
```

`pubspec.yaml` is the single source of truth for the version. Pushing a tag that
matches it builds every platform; tags that disagree with `pubspec.yaml`, or
that are not on the default branch, are rejected. Pre-release tags such as
`v1.2.0-rc.1` are published as pre-releases and are never offered by the in-app
update check.

## Application data

- Configuration, session state and logs live in the platform application support
  directory, never beside the executable.
- An existing portable `data/` directory is copied on first launch and kept as a
  recovery backup; migration is safe to retry.
- RPC secrets and custom RPC headers are stored with `flutter_secure_storage` on
  Windows and Linux, and through a small login-keychain bridge on macOS.
  If secure storage is unavailable, existing data is left untouched and
  credentials are never rewritten as plaintext.

Linux development needs `libsecret-1-dev`; packaged builds need `libsecret-1-0`
and a Secret Service provider such as GNOME Keyring or KWallet.

```bash
sudo apt-get install libsecret-1-dev libsecret-1-0 gnome-keyring
```

## Architecture notes

- Repository classes own schema-versioned atomic JSON persistence.
- RPC clients connect lazily, apply custom headers to HTTP and WebSocket
  transports, and never replay a non-idempotent request after it may have been
  sent.
- Download polling is application-scoped: a failing instance keeps its last
  successful snapshot as stale data without clearing healthy instances, and the
  full `files`/`bittorrent` payload is only re-fetched when the cheap projection
  changes.

## License

[GPLv3](LICENSE)

## Acknowledgements

- [Aria2 Next](https://github.com/AnInsomniacy/aria2-next)
- [aria2](https://aria2.github.io/)
- [Flutter](https://flutter.dev/)
