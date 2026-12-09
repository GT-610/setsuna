[English](README.md)

<div align="center">
  <img src="assets/logo/app.png" width="112" alt="Setsuna" />
  <h1>Setsuna</h1>
  <p>基于 aria2 的桌面下载管理器。<br />
  本地下载开箱可用；远程实例的任务进入同一个列表。</p>
  <p>
    <a href="https://github.com/GT-610/setsuna/releases/latest"><img src="https://img.shields.io/github/v/release/GT-610/setsuna?label=download&style=for-the-badge" alt="下载" /></a>
    <img src="https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20%7C%20Linux-blue?style=for-the-badge" alt="平台" />
    <img src="https://img.shields.io/badge/license-GPL--3.0-blue?style=for-the-badge" alt="许可证" />
  </p>
</div>

Setsuna 自带 Aria2 Next 引擎，装好后启动就能下载，不需要另外配置 aria2。如果 NAS、seedbox 或 VPS 上已经在跑 aria2，在 **实例** 里添加即可，远程任务会和本地任务出现在同一个列表中，操作方式也一致。

![浅色主题下的本地下载列表](docs/screenshots/downloads-light.png)

## 主要功能

- **自带本地引擎。** 应用启动时会拉起内置的 Aria2 Next 2.5.5。引擎无法启动时，下载页会说明原因，并在原页面提供重试。
- **本地和远程共用一个列表。** 两种下载共用筛选、搜索、排序和批量操作；连接多个引擎时，任务会标明所属实例，也可以按实例筛选。
- **链接、磁力、种子和 metalink。** 支持一次添加多个链接，也可以把 `.torrent`、`.metalink` 文件拖进窗口或用文件选择器添加。高级选项里可以改保存位置、请求头、代理和单任务限速。
- **单个任务的操作。** 暂停、继续、重试、删除、连同文件删除、打开文件或所在文件夹。详情页提供文件、分片、Peer、Tracker 和任务选项。
- **桌面集成。** 托盘显示速度、完成通知、开机启动、接管 magnet 和 `thunder://` 链接、剪贴板监听、限速与限速计划、阻止休眠、队列结束后关机。
- **外观与语言。** 浅色、深色或跟随系统，主题色可选预设或自定义；界面提供英文和中文。

## 从 Motrix 或 AriaNg 过来

Setsuna 覆盖 Motrix 的本地下载流程和 AriaNg 的远程 aria2 管理流程，两者可以同时使用。

| 如果你用过 | 可以带走的功能 |
| --- | --- |
| Motrix / Motrix Next | 内置 aria2 引擎；magnet、`thunder://`、种子和 metalink 输入；托盘与通知；限速与限速计划；完成后关机；已有便携版 `data/` 目录的迁移。 |
| AriaNg | 多台 aria2 主机；HTTP/HTTPS 和 WS/WSS；RPC secret；自定义 RPC 路径和请求头；完整的任务操作；BT Peer 和 Tracker；按实例的引擎设置；保存会话和清理记录。 |
| 两者都用 | 合并的任务列表，搜索和筛选覆盖所有已连接的实例。 |

AriaNg 是运行在浏览器里的 aria2 前端；Setsuna 是同一套 JSON-RPC API 的原生桌面客户端。远程实例不是必选项，只用本地引擎也能正常使用。

## 安装

从 [Releases](https://github.com/GT-610/setsuna/releases/latest) 下载对应平台的包。每个包都带固定版本的引擎，不需要另外安装 aria2。

| 平台 | 包名 | 首次运行 |
| --- | --- | --- |
| Windows x64 | `Setsuna_v<version>_windows_x64.zip` | 解压后运行 `Setsuna.exe`。 |
| macOS 12+ | `Setsuna_v<version>_macos_arm64.dmg` 或 `Setsuna_v<version>_macos_x64.dmg` | 打开 DMG，把 Setsuna 拖进“应用程序”。未公证的构建首次启动时需要在“系统设置”里选择“仍要打开”。 |
| Linux x64 / arm64 | `Setsuna_v<version>_linux_x64.tar.gz`、`.deb`，以及对应的 `arm64` 包 | 便携包解压后运行 `./setsuna`；Debian/Ubuntu 用 `sudo apt install ./Setsuna_v<version>_linux_x64.deb`。 |

## 快速开始

1. 启动 Setsuna。内置引擎就绪后，底部状态栏会显示 **本地引擎运行中**。
2. 点 **添加任务**，粘贴链接或磁力链接。同一个对话框也接受 `.torrent`、`.metalink` 文件、多个 URL、自定义保存位置、请求头、代理和单任务限速。
3. 用行内按钮暂停、继续或重试；更多菜单可以打开任务详情、已下载文件或所在文件夹。
4. **设置 → 系统集成** 里的运行模式决定关闭窗口后的行为：退出、隐藏到托盘，或关闭托盘。

## 远程 aria2

如果所有下载都在这台电脑上完成，可以跳过这一节。

1. 在 aria2 主机上启用 RPC 并设置 secret。

   ```ini
   enable-rpc=true
   rpc-listen-all=true
   rpc-secret=change-me
   ```

   如果通过 SSH 隧道或本机反向代理访问 aria2，保持
   `rpc-listen-all=false`。
2. 打开 **实例**，点 **+**，填写名称、主机、端口和传输方式（`http`、`https`、`ws` 或 `wss`）。设置 RPC 路径和 secret；反向代理需要额外请求头时可以在同一页填写。
3. 点 **连接**。Setsuna 会显示读到的 aria2 版本，该实例的任务随后进入下载列表。
4. 打开该实例可以修改引擎设置：连接与传输、BT 与网络、文件与会话维护。

## 外观

主题可以跟随系统，也可以固定为浅色或深色。主题色支持预设和自定义色值。界面提供英文和中文。

| 浅色 | 深色 |
| --- | --- |
| ![浅色主题下的设置页](docs/screenshots/settings-light.png) | ![深色主题下的设置页](docs/screenshots/settings-dark.png) |

## 数据与隐私

- 设置、实例配置和日志存放在平台的应用支持目录，不写在可执行文件旁边。
- 首次启动会复制已有的便携版 `data/` 目录，并保留为恢复备份，迁移可以重试。
- RPC secret 和自定义请求头保存在系统凭据存储中。安全存储不可用时，已有数据不会被改写，凭据也不会以明文重新写入。
- 下载写入各引擎配置的目录。应用不收集遥测，唯一的可选外部请求是 GitHub 版本检查。

## 从源码构建

需要 Flutter 3.47.9（CI 固定的版本）或兼容的 Flutter 版本，以及目标平台的工具链。

```bash
flutter pub get
./tool/prepare_dev_core.sh
flutter run                 # 加 -d windows、macos 或 linux 指定平台
flutter analyze
flutter test
```

Windows 上不装 bash 也可以用 PowerShell 准备引擎：

```powershell
./tool/prepare_aria2_next.ps1 -Target windows-x64 -Destination .dev-core/core
```

Linux 构建前需要安装 `libsecret-1-dev`；运行发布包需要 `libsecret-1-0` 和 GNOME Keyring、KWallet 之类的 Secret Service 实现。

调试构建会依次在 `SETSUNA_CORE_DIR`、`.dev-core/core` 和应用支持目录中查找引擎。发布包只带内置引擎，打包脚本在 `tool/`，`.github/workflows/release.yml` 会在版本标签上构建所有平台。

## 参与贡献

问题和功能请求请提交到 [Issues](https://github.com/GT-610/setsuna/issues)。欢迎提交 Pull Request，提交前请运行：

```bash
dart format .
flutter analyze --fatal-infos --fatal-warnings
flutter test
```

三个桌面平台从同一个标签构建发布，改动需要在 Windows、macOS 和 Linux 上都能构建并通过测试。

## 许可

[GPLv3](LICENSE)

发布包会在内置引擎旁边附带 Aria2 Next 的许可证和源码说明。

## 致谢

- [Aria2 Next](https://github.com/AnInsomniacy/aria2-next) 提供内置引擎和发布二进制。
- [aria2](https://aria2.github.io/) 定义了 RPC 接口和下载引擎。
- [Flutter](https://flutter.dev/) 提供桌面外壳。
- [Motrix](https://github.com/agalwood/Motrix)、[Motrix Next](https://github.com/AnInsomniacy/motrix-next) 和 [AriaNg](https://github.com/mayswind/AriaNg) 影响了工作流和信息架构；没有复制代码。
