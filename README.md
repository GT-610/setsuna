[中文](README.zh-CN.md)

<div align="center">
  <img src="assets/logo/app.png" width="112" alt="Setsuna" />
  <h1>Setsuna</h1>
  <p>A desktop download manager for aria2.<br />
  Local downloads work on first launch. Remote instances join the same task list.</p>
  <p>
    <a href="https://github.com/GT-610/setsuna/releases/latest"><img src="https://img.shields.io/github/v/release/GT-610/setsuna?label=download&style=for-the-badge" alt="Download" /></a>
    <img src="https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20%7C%20Linux-blue?style=for-the-badge" alt="Platforms" />
    <img src="https://img.shields.io/badge/license-GPL--3.0-blue?style=for-the-badge" alt="License" />
  </p>
</div>

Setsuna bundles the Aria2 Next engine, so a new install can start downloading
without a separate aria2 setup. If you already run aria2 on a NAS, a seedbox or
a VPS, add it under **Instance** and its tasks appear next to local ones with
the same controls.

![Download list with local tasks in light theme](docs/screenshots/downloads-light.png)

## What you get

- **Local engine included.** The bundled Aria2 Next 2.5.5 starts with the app.
  If it cannot start, the download page shows the reason and a retry button on
  the same screen.
- **One list for every engine.** Local and remote downloads share the same
  filters, search, sorting and bulk actions. With more than one engine
  connected, rows show their instance and the list can be filtered by it.
- **Links, magnets, torrents and metalinks.** Add one or several links at once,
  drag `.torrent` and `.metalink` files into the window, or use the file
  pickers. Advanced options cover the save location, request headers, a proxy
  and per-task limits.
- **Full task control.** Pause, resume, retry, remove, remove with files, open
  the file or its folder. Details show files, pieces, peers, trackers and
  task-level options.
- **Desktop integration.** Tray icon with speed, completion notifications, run
  at startup, magnet and `thunder://` handlers, clipboard watching, speed
  limits with a schedule, sleep prevention, and shutdown when the queue
  finishes.
- **Appearance and language.** Light, dark or system theme with a preset or
  custom accent color; English and Chinese interface.

## Coming from Motrix or AriaNg

Setsuna covers the local workflow of Motrix and the remote workflow of AriaNg.
You can use both at the same time.

| If you used | What carries over |
| --- | --- |
| Motrix / Motrix Next | Bundled aria2 engine, magnet, `thunder://`, torrent and metalink input, tray and notifications, speed limits and schedule, shutdown when finished, migration of an existing portable `data/` directory. |
| AriaNg | Multiple aria2 hosts, HTTP/HTTPS and WS/WSS transports, RPC secret, custom RPC path and headers, full task control, BitTorrent peers and trackers, per-instance engine settings, session saving and result purging. |
| Both | A merged task list whose search and filters span every connected instance. |

AriaNg is a browser front end for aria2. Setsuna is a native desktop client for
the same JSON-RPC API. Remote instances are optional; the local engine works on
its own.

## Install

Download the latest package from
[Releases](https://github.com/GT-610/setsuna/releases/latest). Every package
includes the pinned engine; no separate aria2 install is required.

| Platform | Package | First run |
| --- | --- | --- |
| Windows x64 | `Setsuna_v<version>_windows_x64.zip` | Extract anywhere and run `Setsuna.exe`. |
| macOS 12+ | `Setsuna_v<version>_macos_arm64.dmg` or `Setsuna_v<version>_macos_x64.dmg` | Open the DMG and drag Setsuna to Applications. Ad-hoc-signed builds need Open Anyway in System Settings once. |
| Linux x64 / arm64 | `Setsuna_v<version>_linux_x64.tar.gz`, `.deb`, and the matching `arm64` packages | Portable: extract and run `./setsuna`. Debian/Ubuntu: `sudo apt install ./Setsuna_v<version>_linux_x64.deb`. |

## Quick start

1. Launch Setsuna. The status bar shows **Local engine running** when the
   bundled engine is ready.
2. Select **Add Task** and paste a link or a magnet link. The same dialog
   accepts `.torrent` and `.metalink` files, multiple URLs, a custom save
   location, request headers, a proxy and per-task speed limits.
3. Use the row actions to pause, resume or retry. The overflow menu opens task
   details, the downloaded file or its folder.
4. The run mode in **Settings → System Integration** decides what closing the
   window does: quit, hide to the tray, or turn the tray off.

## Remote aria2

Skip this section if every download happens on this computer.

1. On the aria2 host, enable RPC and set a secret.

   ```ini
   enable-rpc=true
   rpc-listen-all=true
   rpc-secret=change-me
   ```

   Keep `rpc-listen-all=false` when aria2 is reached through an SSH tunnel or a
   reverse proxy on the same machine.
2. In Setsuna, open **Instance**, select **+**, and enter a name, host, port and
   transport (`http`, `https`, `ws` or `wss`). Set the RPC path and the secret.
   Custom headers cover reverse proxies that require them.
3. Select **Connect**. Setsuna reports the aria2 version it found, and the
   instance's tasks join the download list.
4. Open the instance to reach its engine settings: connection and transfer
   limits, BitTorrent and network options, and file or session maintenance.

## Appearance

The theme can follow the system or stay light or dark. Accent colors come from
presets or a custom hex value. The interface is available in English and
Chinese.

| Light | Dark |
| --- | --- |
| ![Settings in light theme](docs/screenshots/settings-light.png) | ![Settings in dark theme](docs/screenshots/settings-dark.png) |

## Your data

- Settings, instance profiles and logs live in the platform application support
  folder.
- An existing portable `data/` folder is copied on first launch and kept as a
  recovery backup, so the migration can be retried.
- RPC secrets and custom headers are stored in the OS credential store. If
  secure storage is unavailable, existing values are left untouched and never
  rewritten as plaintext.
- Downloads write to the folder configured for their engine. The app does not
  collect telemetry; the only optional outbound request is the GitHub release
  check.

## Build from source

You need Flutter 3.47.9 (the version pinned in CI) or a compatible Flutter
version, plus the toolchain for your target platform.

```bash
flutter pub get
./tool/prepare_dev_core.sh
flutter run                 # add -d windows, macos or linux
flutter analyze
flutter test
```

On Windows without a bash shell, prepare the engine with PowerShell:

```powershell
./tool/prepare_aria2_next.ps1 -Target windows-x64 -Destination .dev-core/core
```

On Linux, install `libsecret-1-dev` before building. Packaged builds need
`libsecret-1-0` and a Secret Service provider such as GNOME Keyring or KWallet.

Debug builds look for the engine in `SETSUNA_CORE_DIR`, then `.dev-core/core`,
then the application support folder. Release packages include only the bundled
engine and are produced by the scripts in `tool/`; the workflow in
`.github/workflows/release.yml` builds every platform from a version tag.

## Contributing

Use [Issues](https://github.com/GT-610/setsuna/issues) for bug reports and
feature requests. Pull requests are welcome; before opening one, run:

```bash
dart format .
flutter analyze --fatal-infos --fatal-warnings
flutter test
```

All three desktop targets ship from the same tag. A change needs to build and
pass the test suite on Windows, macOS and Linux.

## License

[GPLv3](LICENSE)

Release packages include the Aria2 Next license and its source notice next to
the bundled binary.

## Acknowledgements

- [Aria2 Next](https://github.com/AnInsomniacy/aria2-next) provides the bundled
  engine and its release binaries.
- [aria2](https://aria2.github.io/) defines the RPC API and the download
  engine.
- [Flutter](https://flutter.dev/) powers the desktop shell.
- [Motrix](https://github.com/agalwood/Motrix),
  [Motrix Next](https://github.com/AnInsomniacy/motrix-next) and
  [AriaNg](https://github.com/mayswind/AriaNg) informed the workflow and
  information architecture; no code was copied.
