# Setsuna 设计重构评审：从 Aria2 管理台回到下载管理器

- 日期：2026-12-04
- 代码基线：`v1.1.0`（1347a5f），`flutter analyze` 无告警
- 范围：`lib/` 33.6k 行（含生成 l10n，手写约 26.5k），README、l10n、测试
- 参考：Motrix Next（MIT）、AriaNg（MIT），仅作信息架构与交互参考，未复制代码

## 结论

问题不在皮肤，在产品模型。

Setsuna 现在的实际形态是「AriaNg 的任务管理台 + Motrix 的外壳 + 一套自研的 aria2 运维面板」叠在一起。下载页要求用户先理解「连接哪个实例」，设置散在四个页面，任务操作按 aria2 的动词命名，而真正的主路径——打开应用、本地引擎已就绪、加任务、看进度、打开文件——在开发构建里甚至跑不通。

要继续做成稳定的桌面下载软件，先做三件事：

1. 把引擎降级为基础设施。本地引擎默认启动、不可见；远程实例是可选能力，不是与下载并列的一等公民。
2. 把下载页从「多维筛选台」改成「一个列表 + 三个状态」。状态、类型、实例不再混在同一列单选里。
3. 把设置从四处收拢成一处，本地与远程引擎共用同一套选项模型和表单。

功能上建议：保留 9 项核心能力，降级 4 项，删除 11 项，具体见下文取舍表。

---

## 实施进展（2026-12-04）

分支：`feat/native-desktop-shell`，基于 `main`（1347a5f）。

已完成：

- 开发构建的 core 查找：`tool/prepare_dev_core.sh`、`SETSUNA_CORE_DIR`、`.dev-core/core`，macOS 本地引擎已能启动。
- 原生标题栏、`NavigationRail` 自适应、`IndexedStack`、`BottomAppBar` 状态栏。
- 下载页改为 `AppBar` + `SegmentedButton` + `SearchBar` + `ListTile` 行；删除筛选树、任务卡和旧工具栏。
- 移除不再等于停止：新增 `removeTask`，删除旧的 `stopTask` 删除语义；批量操作只作用于选中项。
- 移除 `hideTitleBar`、`DesktopPageHeader`、`VirtualWindowFrame`；实例页与设置页改用 `AppBar`。
- 设置首页保留三个 Tab（通用 / 系统 / 关于），Tab 内改为原生分组控件；限速计划收进展开区。
- 添加任务合并为单一表单，高级设置默认折叠。任务详情保留概览、文件和仅 BitTorrent 显示的 Peer 页。
- 左栏维持紧凑图标栏（约 80px，仅当前项显示文字），把宽度留给下载列表；不做 `extended` 侧栏。
- 内建与远程引擎设置共用 `EngineOptions` 与同一个三 Tab 编辑器（连接与传输 / BT 与网络 / 文件与维护），字段、校验、文案只有一份。
- 隐藏窗口且无活动任务时，轮询从 1s 降到 4s；窗口恢复或有下载进行时立即回到 1s。
- 本地引擎仍在启动时点击「添加任务」提示「本地引擎正在启动」，不再让用户去理解「连接实例」。
- 检查更新与日志入口从「维护与恢复」移到「关于」Tab 下的「诊断」，维护区只保留重置设置。
- 新增 1000 条任务的列表回归测试：只构建可视行（<40 个 `TaskTile`），滚动到底部仍能解析到最后一条，防止列表退回非懒加载实现。
- 实例页改为原生 `ListTile` 行：状态图标、名称、连接详情、一个主操作加「⋯」菜单（设置 / 维护 / 检查 / 编辑 / 删除），删掉每行 7 个图标按钮的卡片。
- 远程状态页并入实例条目的维护对话框，删除 596 行独立路由；本地化条目由 540 条压到 461 条，删除未引用的 Tracker 列表组件；README 由 276 行压到 118 行。
- macOS release 构建通过（`flutter build macos --release`，60.6MB）；Windows 发布构建仍待 Windows 环境执行。
- 本地引擎后台启动。下载页空态、底部状态栏和实例条目显示引擎状态，缺失或启动失败时可查看原因并原地重试。
- 已裁剪文件分类、Tracker 自动同步和失焦自动隐藏。

仍未完成：

- Windows 发布构建与 Windows 11 全流程回归（需 Windows 环境）。
- 1000 条任务的实际帧率测量；目前只有懒加载测试。
- l10n 现为 466 条，未到「350 左右」的目标；继续压缩需要再砍功能。

---

## 一、现状证据

> 本节所有代码链接固定在基线提交 `1347a5f`（v1.1.0），因为描述的是重构前的状态；其中部分文件已在本分支删除。

### 1.1 信息架构：两套左栏和一组伪分类

当前窗口在 1200px 宽时，左侧先占 88px 的图标导航栏，再占 190px 的筛选栏，正文只剩约 920px。

![当前下载页](assets/current-download-page.png)

- 图标导航栏只显示当前项的标签，其余只有图标（[app.dart:1012](https://github.com/GT-610/setsuna/blob/1347a5f/lib/app.dart#L1012-L1048)）。
- 筛选栏是 190px 的树形列表，包含「全部任务 / 按状态 3 项 / 按类型 2 项 / 按实例 N 项」（[filter_selector.dart:33](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/components/filter_selector.dart#L33-L114)）。

更根本的问题是分类模型。`CategoryType {all, byStatus, byType, byInstance}` 与 `FilterOption` 把三个正交维度塞进同一个单选状态（[enums.dart:6](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/enums.dart#L6-L10)）。切到「按实例」会把状态或类型条件重置为「全部」（[download_page.dart:450](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/download_page.dart#L450-L476)），状态条件随之丢失，所以用户无法表达「内建实例里正在下载的任务」。这不是少一个组合条件，是模型表达不了。

下载页的空态写的是「没有已连接的实例。连接一个实例后即可查看任务。」（[task_list_view.dart:56](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/components/task_list_view.dart#L56-L66)）。对一个本地下载器，这句话等于把 AriaNg 的「先连 RPC」流程搬进了桌面应用：用户还没下载任何东西，先被要求理解实例。

和参考项目的结构差异：

| | Motrix Next | Setsuna 现状 | 建议 |
|---|---|---|---|
| 左栏 | 图标栏 + 任务视图（下载中 / 已完成） | 图标栏 + 7+N 项树（状态 / 类型 / 实例） | 一个带标签侧栏 + 三个一级入口 |
| 任务视图 | 状态两分 | 状态 × 类型 × 实例混选 | 状态分段 + 引擎下拉 |
| 引擎 | 内置，用户不可见 | 与下载并列的「实例」页 | 降级为第二级，远程才需要配置 |

### 1.2 主路径在开发构建里是断的

- Debug 包没有内置 core：`build/macos/Build/Products/Debug/setsuna.app/Contents/Resources/data` 不存在。
- 于是 `validateBuiltinFiles` 返回「Built-in aria2 is not bundled for this platform. Remote instances remain available.」（[builtin_instance_service.dart:141](https://github.com/GT-610/setsuna/blob/1347a5f/lib/services/builtin_instance_service.dart#L141-L149)），即使 macOS 是受支持平台。
- 应用把「引擎不可用」和「实例未连接」压成同一个 `ConnectionStatus.failed`，首屏只显示「未连接」，没有修复入口。

这不是开发环境的偶发问题，是状态模型缺了一层：引擎是否安装、是否在启动、是否运行，与 RPC 是否连上是四件事，现在只有「连接/未连接/失败」。

### 1.3 任务操作语义错误

任务菜单里「停止」和「删除」最终走同一个函数：

- 菜单「停止」→ `_handleStopTask` → `DownloadTaskService.stopTask`（[task_list_item.dart:53](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/components/task_list_item.dart#L53-L55)）。
- 菜单「删除」→ `_handleDeleteTask` → 同样调用 `stopTask`（[task_list_item.dart:69](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/components/task_list_item.dart#L69-L71)）。
- `stopTask` 实际做的是 `removeTask` / `removeDownloadResult`，并在本地任务上先弹「仅移除任务 / 移除并删除文件」（[download_task_service.dart:265](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/services/download_task_service.dart#L265-L331)）。

结果：用户点「停止」，任务记录消失，还可能删掉已下载文件。暂停、停止、移除、删除文件四个动作被压成两个菜单项。

批量操作也有同类问题。每次暂停/继续/删除都先弹「在全部已连接实例中… / 在 X 中…」（[task_action_dialogs.dart:145](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/components/task_action_dialogs.dart#L145-L245)），只有一个引擎时这一步是纯噪声。工具栏的「全部删除」实际作用于当前筛选结果（[download_page.dart:668](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/download_page.dart#L668-L689)），标签却没有说明范围。

### 1.4 设置：四个页面，两套引擎选项

| 设置入口 | 体量 | 内容 |
|---|---|---|
| 应用设置 | 1109 行 | 全局行为、限速、外观、维护、系统集成、关于 |
| 内建引擎设置 | 1491 行 | 连接、传输、限速、BT、网络、文件、维护 |
| 远程引擎设置 | 886 行 | 与内建几乎相同的字段，另一套实现 |
| 远程状态与维护 | 596 行 | 运行摘要、保存会话、清空记录 |

同一个 aria2 选项存在两份模型：

- 本地：`Settings` 的 40 多个字段（[settings.dart:77](https://github.com/GT-610/setsuna/blob/1347a5f/lib/models/settings.dart#L77-L122)），保存后写 `aria2.conf` 并重启/热应用。
- 远程：`Map<String, String>` 表单（[remote_instance_settings_page.dart:276](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/remote_instance_settings_page.dart#L276-L350)），通过 `changeOption` 应用。

下载目录甚至存了两份：`Settings.downloadDir` 是源，`Aria2Instance.downloadDir` 由它派生后又写进 `aria2_instances.json`（[instance_manager.dart:592](https://github.com/GT-610/setsuna/blob/1347a5f/lib/services/instance_manager.dart#L592-L616)，[builtin_instance_service.dart:751](https://github.com/GT-610/setsuna/blob/1347a5f/lib/services/builtin_instance_service.dart#L751-L766)）。用户改一处，另一处可能还是旧值。

### 1.5 视觉语言：移动端卡片 + Web 管理台

单条任务行现在包含：常驻复选框、状态图标、名称、状态胶囊、进度条、实例名、大小/速度/剩余时间、上传速度、连接数、暂停按钮、打开目录、更多菜单（[task_list_item.dart:118](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/components/task_list_item.dart#L118-L229)）。

其中至少四项是默认不该出现的：

- 常驻复选框：桌面端应悬停或按住 Ctrl/Cmd 才出现选择。现在每行左侧固定 32px，视觉上像移动端多选列表。
- 每行实例名：单引擎用户每行都看到「Built-in Instance」（[task_list_item.dart:170](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/components/task_list_item.dart#L170-L173)）。
- 上传速度：所有活动任务都显示「↑ 0 B/s」，包括 HTTP 下载（[task_list_item.dart:183](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/components/task_list_item.dart#L183-L187)）。
- 默认按名称排序：`_sortOption = TaskSortOption.name`（[download_page.dart:44](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/download_page.dart#L44)），新任务不会出现在顶部。

每行还是 8px 圆角、带边框的 Card（[task_list_item.dart:93](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/components/task_list_item.dart#L93-L104)）。列表由几十张卡片组成，而不是一张连续的表格/行列表。

窗口层还有一个可见缺陷：`WindowOptions` 的背景是透明（[system_tray_service.dart:350](https://github.com/GT-610/setsuna/blob/1347a5f/lib/services/system_tray_service.dart#L350-L361)），macOS 原生标题栏显示为 28px 黑条；`AppVirtualWindowFrame` 又只在「隐藏标题栏」时额外画一条 caption（[virtual_window_frame.dart:23](https://github.com/GT-610/setsuna/blob/1347a5f/lib/widgets/virtual_window_frame.dart#L23-L31)），两套标题栏逻辑并存。

### 1.6 代码结构在反向依赖 UI

- 领域模型放在 `pages/download_page/models/`，17 个文件从页面目录导入它；`DownloadDataService` 作为服务层反向导入页面模型（[download_data_service.dart:4](https://github.com/GT-610/setsuna/blob/1347a5f/lib/services/download_data_service.dart#L4-L6)）。
- `app.dart` 1188 行，同时负责窗口、托盘、通知、关机、任务栏进度、电源管理、剪贴板、导航（[app.dart:619](https://github.com/GT-610/setsuna/blob/1347a5f/lib/app.dart#L619-L733)）。
- `ShutdownService` 导入 Flutter 和 l10n（[shutdown_service.dart:3](https://github.com/GT-610/setsuna/blob/1347a5f/lib/services/shutdown_service.dart#L3-L9)），服务层直接决定文案。
- `DownloadTask` 同时存原始值和格式化字符串（[task_parser.dart:106](https://github.com/GT-610/setsuna/blob/1347a5f/lib/pages/download_page/utils/task_parser.dart#L106-L109)），单位无法本地化，数据层承担了展示职责。
- 下载数据每秒 notify 一次，`app.dart` 的回调同时刷新托盘、任务栏进度、电源和关机状态（[app.dart:619](https://github.com/GT-610/setsuna/blob/1347a5f/lib/app.dart#L619-L682)），其中 `windowManager.isVisible()`、托盘 tooltip、托盘菜单每秒各走一次平台通道；空闲时也在做。

这些不是洁癖问题。它们让「改一个界面」必须同时改服务、模型和文案，也是当前 UI 难以收敛的原因。

---

## 二、功能取舍

判断标准只有一条：这个功能是否帮助用户完成「把一个文件下下来并打开」。围绕 aria2 运维的能力，默认不该出现在主界面。

### 保留

| 功能 | 处理 |
|---|---|
| 本地引擎自动启动与生命周期管理 | 保留，做成默认且不可见的路径；开发构建也要能跑 |
| 跨引擎统一任务列表 | 保留，这是与 Motrix 的差异点 |
| 远程 RPC 配置、密钥、自定义请求头 | 保留，降级到「引擎」页 |
| Magnet 元数据阶段与文件选择 | 保留，磁力场景刚需 |
| BT 详情（Peers、分片、Tracker） | 保留，收进任务详情的「高级」 |
| 全局限速 + 时段计划 | 保留，桌面下载器常见能力 |
| 托盘、通知、开机启动、协议关联 | 保留，默认克制 |
| 下载完成后关机 | 保留，默认关闭 |
| 更新检查、诊断日志 | 保留，日志移到「关于/诊断」 |

### 降级

| 功能 | 处理 |
|---|---|
| 远程 aria2 全局设置 | 与本地共用一套 `EngineOptionsForm`，从引擎详情进入 |
| 远程状态与维护 | 并入引擎详情的「维护」区，不再单独成页 |
| 按实例筛选 | 改成工具栏的引擎下拉，仅在多于一个引擎时出现 |
| 单任务 Options / 分片图 | 收进详情的「高级」，非 BT 任务不显示分片 |

### 删除

| 功能 | 理由 |
|---|---|
| 按类型/按实例侧栏筛选 | 与状态筛选正交，模型错误；由引擎下拉 + 搜索替代 |
| 文件分类目录（IDM 式扩展名路由） | 小众，牵扯路径规则、设置、对话框和测试；需要时以后做成下载后规则 |
| Tracker 自动同步与来源选择 | 依赖第三方列表和后台网络，不是核心差异；保留手动 Tracker 输入 |
| UPnP 开关 UI | 引擎自动尝试即可，失败在引擎状态里提示；不占用设置项 |
| 自动隐藏窗口 | 行为突兀，与「关闭到托盘」重复 |
| 三态运行模式 | 收敛为「关闭窗口时：最小化到托盘 / 退出」 |
| 自定义标题栏 / 隐藏标题栏 | 两套窗口逻辑，直接修原生标题栏背景 |
| 独立远程状态页 | 并入引擎详情 |
| 内建/远程两套设置页 | 合并为一套表单 |
| 调试日志主入口 | 移到「关于 → 诊断」 |
| ED2K、本地 HTTP API、headless 路线图 | 与当前产品定位无关，先从 README 删除 |

---

## 三、目标信息架构

![目标下载页](assets/target-download-page.png)

三个一级入口：

1. **下载**（默认）：标题 + 搜索 + 添加任务；状态分段「全部 / 下载中 / 已完成」；引擎下拉只在多引擎时出现；下面是连续的行列表；底部细状态栏。
2. **引擎**：本地引擎卡片（状态、版本、安装路径、启动/停止、设置入口）+ 远程引擎列表。远程条目用「连接/断开」一个主操作，其余进「⋯」菜单；详情页分「概览 / 设置 / 维护」。
3. **设置**：常规 / 外观 / 连接 / 高级 / 关于。本地引擎的下载目录、并发、分片、限速放在「常规」，端口、代理、BT 端口、Session/日志放在「高级」。

页面骨架全部用 Flutter 自带组件搭：`Scaffold` + `AppBar` + `NavigationRail` + `IndexedStack` + `BottomAppBar` + `ListView` + `ListTile` + `SegmentedButton` + `SearchBar` + `MenuAnchor` + `AlertDialog` / `TabBar`。只有 `TaskTile` 和 `EngineTile` 两个领域行做薄封装，不建通用组件库。

远程能力没有被砍掉，只是换了入口：配置过远程引擎后，下载页顶部出现引擎下拉，列表仍然合并展示；「引擎」页列出本地与远程，远程详情页提供「概览 / 设置 / 维护」，AriaNg 的全局选项、保存会话、清空记录都在这里。区别是它不再要求每个用户先理解 RPC；不需要远程的人可以一直不打开这一页。

四条交互规则：

- 本地优先：首次启动不需要用户「连接」任何东西；引擎未就绪时才出现修复卡片。
- 一个列表：状态是视图，引擎是过滤器，不是导航层级。
- 选择后才出现批量操作：无选择时工具栏只有添加、搜索、排序；有选择时整条工具栏切换为「已选 N 项 / 暂停 / 继续 / 移除 / 取消」。
- 动词即后果：「暂停」保留任务，「移除」只删记录，「移除并删除文件」才碰磁盘；不再出现「停止」这种在 aria2 里另有含义的词。

### 3.1 视觉基线

- 窗口：默认 1200×800，最小 900×600；保留系统标题栏，内容区从标题栏下方开始，不做自绘 caption。
- 形状：保留 Material 默认；输入框、卡片、按钮都不做全局改形。若胶囊形按钮仍显突兀，只改 `FilledButton` 这一处。
- 行高：任务行由 `ListTile` 决定，约 72–96；设置行 56；工具栏 56。
- 字体：用系统默认字体，中文走平台 fallback；不随包引入字体。速度、大小等数字用 `FontFeature.tabularFigures()` 防跳动。
- 颜色：`ColorScheme.fromSeed(..., dynamicSchemeVariant: neutral)`，不接动态取色；状态用一个色点 + 文字，不用整块彩色胶囊。
- 动效：用 Flutter 默认的平台转场与曲线，不自定义 spring/位移。

---

## 四、分批实施

批次按依赖排序，每一批都可以单独合并、单独验收。规模 S ≈ 半天，M ≈ 1–2 天，L ≈ 3–5 天。整包按单人含自测估算约 12–20 个工作日，不含 Windows 发布回归。

如果只先做一批：做 Batch 0 + 1。它们改动小、热重载就能看到效果，并且为 Batch 2 的列表重写腾出宽度和导航位置。

### Batch 0 · 可用性基线（S）

目标：开发构建也能跑通主路径，首屏不再死路。

- 增加 `tool/prepare_dev_core.sh`：调用现有的 `tool/prepare_aria2_next.sh`，把校验过的 core 放到 `.dev-core/core`（加入 `.gitignore`），不碰发布包。
- Debug 构建优先读 `SETSUNA_CORE_DIR` 或 `.dev-core/core`，release 仍只读 bundle；这样 `flutter run` 不需要手工拷二进制。
- 把「引擎可用性」从 `ConnectionStatus` 拆出来：`unavailable / starting / running / failed`，在状态栏、引擎页、空态三处一致展示。
- 空态按原因分支：引擎未就绪 → 「本地引擎未启动 [启动] [查看原因]」；引擎就绪无任务 → 「暂无任务 [添加任务]」。
- 修正「not bundled for this platform」的文案：macOS/Windows/Linux 受支持平台不应走到这句。

验收：全新克隆 + `flutter run`，本地引擎自动进入 running，添加一个 HTTP 任务能看到进度；删除 core 后重启，界面给出可操作的修复入口，而不是只显示「未连接」。

### Batch 1 · 外壳与导航（M）

目标：一个左栏、一套标题栏、一条状态栏。

- 移除 `AppVirtualWindowFrame` / `hideTitleBar` 设置，窗口背景改为 `surface`，保留原生标题栏；最小窗口 900×600。
- 保留 `NavigationRail`，只做自适应：宽度 ≥ 1000 时 `extended: true`，否则 `labelType: all`；三项：下载 / 引擎 / 设置。不自绘侧栏。
- `PageView` 换 `IndexedStack`：保留页面状态，去掉纵向翻页和 `PageController` 相关代码。
- 页头统一用 `AppBar`：`centerTitle: false`、`elevation: 0`、标题 + 动作按钮；删除 `DesktopPageHeader`。
- 状态栏用 `BottomAppBar(height: 36)`：引擎状态（可点进引擎页）、下载/上传速度、任务总数；删掉「活跃/等待」计数。
- 下载页去掉 `FilterSelector` 和 `VerticalDivider`，正文从约 920px 增加到约 1000px。
- 主题只改 5 个属性：`useMaterial3`、`fromSeed(neutral)`、`visualDensity: compact`、`appBarTheme`、`listTileTheme(dense: true)`；不引入新套件。

验收：1200×800 与 900×600 两档截图，只有一个左栏、标签常显、无黑色标题条、无重复计数；窗口缩放不出现溢出。

### Batch 2 · 下载列表（L）

目标：把「管理台表格」改成「桌面下载列表」。

- 先做领域模型搬迁：`DownloadTask`、`DownloadStatus`、`TaskSummary` 移到 `lib/models/`，服务层不再 import `pages/`。
- 筛选放进 `AppBar`：底部一行 `SegmentedButton`（全部 / 下载中 / 已完成，带计数）+ 引擎 `PopupMenuButton`（仅多引擎时）；搜索用 `SearchBar` 放在 `actions`；排序用 `PopupMenuButton`。删除 `CategoryType` / `FilterOption`。
- 行列表用 `ListView.separated` + `TaskTile`：内部就是一个 `ListTile`，`subtitle` 放 `LinearProgressIndicator` + 一行元信息，`trailing` 放一个主操作和一个「⋯」；不画卡片，不做悬停显示/隐藏。
- 列表信息降噪：单引擎不显示引擎名；上传速度仅在 >0 或 BT 时显示；状态只对「已暂停 / 做种中 / 失败」用文字和色点表达；默认按开始时间倒序。
- 多选沿用 `ListTile.selected`：Ctrl/Cmd 点击加选，Shift 点击连选；进入选择后 `AppBar` 切换为「关闭 / 已选 N 项 / 暂停 / 继续 / 移除」。
- 已完成任务提供「打开文件」，放进「⋯」菜单；不做双击打开，避免和 `ListTile` 的点击手势冲突。右键菜单补齐「打开文件 / 打开目录 / 复制链接」。
- 工具栏语义：常态只有「添加任务 / 搜索 / 排序」；「全部删除」从主工具栏移除，已完成任务用「清除已完成」菜单项。
- 任务命令统一为 `pause / resume / remove / removeWithFiles / retry / openFolder / copyLink`，修掉「停止 = 移除」；删除文件确认框里提供「以后不再询问」，替代设置项 `skipDeleteConfirm`。
- 批量作用域 = 当前选择；没有选择时按钮不出现，不再弹「在全部实例中还是某个实例中」。

验收：构造 50 条任务，完成「全部/下载中/已完成」切换、搜索、多选批量暂停、单条移除、移除并删文件；任何路径都不会在用户只点「暂停」时移除任务；900px 宽度无横向滚动。

### Batch 3 · 添加任务与任务详情（M）

目标：常见任务三次操作完成，高级能力不挡路。

- 添加任务用 `AlertDialog`：`TextField(maxLines: 3)` 链接 → `ListTile` 保存位置 → `DropdownButtonFormField` 引擎（仅多引擎时）→ `ExpansionTile` 高级 → 取消/添加。Torrent/Metalink 用两个 `TextButton` 选文件，不做 Tab。
- 高级折叠区用 `ExpansionTile`：重命名、分片数、Referer/Cookie/UA、单任务代理、本次添加后跳到下载中。
- 磁力元数据流程保留，进度和「选择文件」内联展示，不再用独立弹窗链。
- 详情用 `Dialog` + `DefaultTabController`：3 个 `Tab`（概览 / 文件 / Peers），内容用 `ListView` + `ListTile`；分片图、Trackers、原始 Options 放进「高级」`ExpansionTile`；Options 仅在任务暂停/停止时可编辑。

验收：HTTP、Magnet、Torrent 各添加一次，均在三次操作内完成；详情首屏不出现 aria2 原始键名；非 BT 任务没有空的分片/Peers 区。

### Batch 4 · 设置与引擎统一（L）

目标：一个选项只有一处定义、一套表单、一种保存语义。

- 拆分 `Settings`：`AppPreferences`（界面、托盘、通知、启动、剪贴板、更新）与 `EngineOptions`（目录、并发、分片、限速、BT、代理、端口、Session/日志）。
- 新建共享的 `EngineOptions` 字段定义与保存逻辑（渲染仍用 `ListTile` / `SwitchListTile` / `ExpansionTile`）：本地模式写入配置并选择「保存 / 保存并应用 / 重启后生效」；远程模式读取 `getGlobalOption` 并通过 `changeOption` 应用。删除 `builtin_instance_settings_page.dart` 与 `remote_instance_settings_page.dart` 的重复实现。
- 设置页用 `AppBar` + 单个 `ListView`，分组用 `Padding(Text)` + `Divider`，不搞多 Tab：常规（下载目录、并发、限速、通知、启动）/ 外观 / 连接（代理）/ 高级（BT 端口、DHT、Session、日志、UA）/ 关于（版本、更新、诊断日志、许可证）。
- 设置项一律用 `SwitchListTile` / `ListTile` / `ExpansionTile`，删除自绘的 `_buildSwitchTile`、`_buildTextCardTile`、`AppCard`、`SectionTitle`。
- 引擎详情同样用 `ListView` + 分组 + `ExpansionTile`，不单独做「概览/设置/维护」三 Tab。
- 引擎页的本地条目提供「引擎设置」深链，跳到设置页对应分组，不再维护第二份页面。
- 限速用 `SwitchListTile` + 下载/上传两个 `ListTile`（点开 `AlertDialog` 输入），时段计划放进同一个 `ExpansionTile`；删除独立 `SpeedLimitCard` 与应用设置里的重复入口。
- 迁移旧键：`runMode`、`autoHideWindow`、`hideTitleBar`、`fileCategory*`、`autoSyncTracker`、`trackerSource` 等读入后映射到新结构并标记清理。

验收：同一个下载目录、并发数、限速值在本地与远程引擎上使用同一组字段和校验；修改下载目录后新任务落到新目录；旧 `settings.json` 升级后无丢失、无启动异常；设置页只有一处能改同一个选项。

### Batch 5 · 裁剪、文案与文档（M）

目标：删掉不再维护的代码和承诺。

- 删除：`filter_selector.dart`、`task_toolbar.dart`、`task_list_item.dart`、`desktop_page_header.dart`、`app_card.dart`、`section_title.dart`、`sized_loading.dart`、`file_category*`、`tracker_sync_service.dart`、`tracker_list_setting.dart`、`auto_hide_window_service.dart`、`virtual_window_frame.dart`、`appearance_dialog.dart`（并入设置页）、`remote_instance_status_page.dart`（并入引擎详情）。
- l10n 从 543 条压到 350 条左右；主界面去掉 RPC、Session、stopped、instance 等内部词，统一用「引擎 / 任务 / 已暂停 / 已移除」。
- README 从 30 多条能力清单改成：定位一段、三张截图、五条核心能力、安装与构建、数据与许可证。
- 增加外壳与列表的 widget/golden 测试；删除对应旧测试。

验收：`flutter analyze` / `flutter test` 全绿；`grep` 不到已删功能的引用；README 不超过 120 行；主界面首屏不出现内部术语。

### Batch 6 · 稳定性与发布验收（M）

- 场景：core 缺失/损坏、RPC 端口冲突、睡眠唤醒、网络断开重连、50 GB 大文件、1000 条任务、窗口隐藏 24 小时。
- 性能：1000 条任务滚动稳定 60fps；窗口隐藏且无活动任务时轮询降频（1s → 3–5s），有活动任务恢复 1s。
- 修复 `_validateTaskResults` 依赖 multicall 返回顺序的脆弱校验，改为按方法名/`id` 取结果。
- Windows 与 macOS 各跑一遍完整流程；发布包确认不含日志、会话、配置。

验收：以上场景在 Windows 11 与 macOS 12+ 通过；冷启动到可交互 < 2s；无未捕获异常。

---

## 五、支撑这次改造的架构调整

只做会直接阻碍上面批次的部分，不趁机重写。

1. **领域模型出页面**：`lib/models/download_task.dart`、`lib/models/download_status.dart`。17 个导入点一次改完，放在 Batch 2 开头，避免列表重写期间反复改 import。
2. **设置拆分**：`AppPreferences` + `EngineOptions`，各自版本化；`Settings` 保留为聚合门面，避免一次性改所有调用点。
3. **任务命令层**：`TaskCommandService` 返回结构化结果（成功/失败/结果未知/跳过），不弹 SnackBar、不读 l10n；UI 决定提示文案。
4. **引擎状态机**：`EngineController` 管理 `unavailable → starting → running → failed`，RPC 连接状态作为子状态；托盘、状态栏、引擎页订阅同一状态。
5. **桌面集成协调器**：把托盘、通知、关机、任务栏进度、电源管理从 `app.dart` 抽到 `DesktopShellCoordinator`，`app.dart` 目标 < 300 行。
6. **格式化下沉到 UI**：`DownloadTask` 只保留原始数值，`formatBytes/formatSpeed/formatEta` 在 widget 层调用，单位跟 locale 走。

暂缓：换状态管理框架、换 UI 组件库、多引擎并行调度、插件系统、重写 RPC 传输层。这些会放大当前风险，不解决当前问题。

---

## 六、验收口径

- 首次启动到第一个任务开始下载 ≤ 3 次点击，且不需要理解「实例」概念。
- 主界面在 900px 宽下无横向滚动，单行高度 ≤ 96px。
- 任何「暂停」都不会移除任务；任何移除磁盘文件的操作都需要明确的动词和一次确认。
- 同一个引擎选项只有一处可修改，本地与远程共用字段、校验和文案。
- 删除的功能在代码、l10n、README 中都不再有引用。
- `flutter analyze`、`flutter test` 在每批合并前通过。

---

## 七、UI 套件与风格选型

### 7.1 判断

继续用 Material 3，不换套件；同时停止把 Material You 当作视觉风格。

需要先澄清一个术语：当前实现是 `ColorScheme.fromSeed` + Material 3 组件，并没有使用动态取色，所以严格说它不是 Material You，而是「M3 默认皮肤 + 自定义卡片」。现在看起来像移动端、交互也不够利落，主要来自这几个具体选择，而不是 Material 本身：

- `FilledButton` 的默认胶囊形（`StadiumBorder`）。
- `NavigationRail` 的图标栏 + 仅选中项显示标签。
- `fromSeed` 默认 `tonalSpot` 产生的带色表面。
- 每行一个 8px 圆角、带边框的 Card。
- 默认 40–48px 的控件高度与 Roboto。
- 下载页整页 `context.watch`，每秒刷新时整树重建，hover/选中反馈不稳定。

这六项都能在主题层和 1–2 个领域薄封装里改掉，不需要换 UI 套件。

### 7.2 备选对比

| 方案 | 适配现状 | 迁移成本 | 主要风险 | 结论 |
|---|---|---|---|---|
| Material 3 原生 + 轻主题 | 高 | 低（Batch 1 内，3–5 天） | 需要接受 Material 的默认形状 | 推荐 |
| Fluent UI（`fluent_ui` 4.18，BSD-3） | Windows 高；macOS/Linux 明显违和 | 高，需替换全部控件与主题 | 第三方维护、输入法/菜单细节、三平台一致性 | 不作为全局套件 |
| Cupertino / `macos_ui` | macOS 高；Windows 违和 | 高 | 同上，且桌面菜单/多窗口能力弱 | 不推荐 |
| shadcn_ui / shadcn_flutter / forui | 统一、紧凑，但偏 Web 工具感 | 中高 | 均为 1.0 前版本，API 会变；与 Material 生态混用成本高 | 现在不换 |
| 自研全套组件库 | 完全可控 | 很高 | 可访问性、IME、焦点遍历都要自己兜底 | 不推荐 |

`fluent_ui` 的社区和完成度都不错，但它是「让 Flutter 应用看起来像 Windows 应用」，不是「让跨平台下载器看起来专业」。Setsuna 的 Windows 用户占多数，但 macOS/Linux 也在发布范围内；全局 Fluent 会让后两者变成 Windows 模仿秀，平台自适应又会把设计和 QA 成本翻倍。

shadcn 系的问题是气质不对：它擅长仪表盘和 SaaS 后台，而当前界面已经太像管理台。换过去很可能把「AriaNg 管理台」的味道做得更足。

### 7.3 原生优先的落地方式

在 Batch 1 内完成，不新增 UI 依赖，不新增通用组件：

- 组件：页面骨架、列表、表单、弹窗全部用 SDK 自带组件；只保留 `TaskTile`（`ListTile` + 进度 + 元信息）和 `EngineTile`（`ListTile` + 状态）两个领域行，因为它们承载下载/引擎语义，不是通用样式。
- 主题：只改 5 个属性——`useMaterial3`、`ColorScheme.fromSeed(neutral)`、`visualDensity: compact`、`appBarTheme(centerTitle: false, elevation: 0)`、`listTileTheme(dense: true)`；最多再覆盖 `surface` 与 `outlineVariant` 两个颜色。
- 形状：保留 Material 默认；胶囊按钮如果突兀，只改 `FilledButton` 一处，不做全局 6px 体系。
- 字体：用平台默认；中文 fallback 现有逻辑保留；只给速度/大小/剩余时间的 `TextStyle` 加 `FontFeature.tabularFigures()`，不随包引入字体。
- 图标：继续用 `Icons.*_outlined`，20px；不引入图标包，不混用多套。
- 交互：用 `ListTile` 自带 hover/selected，`IconButton` 自带 tooltip，`showMenu` 做右键；不写自定义 hover/选区绘制。
- 密度：`VisualDensity.compact` + `listTileTheme(dense: true)`；任务行交给 `ListTile` 决定高度，不强制 96。

跨平台适配的边界也要定死：同一套 Material 布局在三平台运行，不为 macOS 写 Cupertino 布局，也不为 Windows 写 Fluent 布局。原生感来自窗口、字体、滚动、快捷键、文件对话框，而不是控件形状。

### 7.4 原生组件映射

| 现有 | 替换为 | 处理 |
|---|---|---|
| `NavigationRail`（仅选中标签） | 保持紧凑图标栏（`labelType.selected`） | 保留组件，不改宽度 |
| `FilterSelector` 190px 树 | `SegmentedButton` + `PopupMenuButton` | 删除 |
| `TaskToolbar` 自绘 Row | `AppBar` + `actions` + `bottom` | 删除 |
| `TaskListItem` Card 布局 | `ListTile`（`TaskTile` 薄封装） | 删除 |
| `_StatusBar` 自绘 | `BottomAppBar` | 删除 |
| `DesktopPageHeader` | `AppBar` | 删除 |
| `_buildSwitchTile` 等 | `SwitchListTile` / `ListTile` / `ExpansionTile` | 删除 |
| `AppCard` / `SectionTitle` | `Card` / `Padding(Text)` + `Divider` | 删除 |
| `PageView` | `IndexedStack` | 删除 |
| `VirtualWindowFrame` | 原生标题栏 | 删除 |
| `SizedLoading` | `CircularProgressIndicator` | 删除 |

### 7.5 布局取舍：紧凑左栏 + Tab 导航

这一版先按「内容优先」定稿，而不是照搬 Motrix 的两栏或 AriaNg 的多级菜单：

- 左栏保持约 80px 的图标栏，只有当前项显示文字。导航是三级固定入口，不是内容目录，占宽 190–220px 换来的信息量很低；在 1200px 窗口里等于把任务列表压到 920px，正好触到行内元信息换行的边界。紧凑栏把约 140px 还给列表。
- 设置页保留 Tab，不做单页长滚动。设置项之间没有阅读顺序，用户是「找某一类」而不是「从头读到尾」；三个 Tab（通用 / 系统 / 关于）把 30 多项压到每屏 8–12 项，比一条 1500px 的滚动条更容易定位。Tab 内仍是原生分组 tile，不恢复卡片。
- 引擎设置同样用三个 Tab（连接与传输 / BT 与网络 / 文件与维护），与本地/远程共用同一套字段和校验；本地引擎的限速值只在「设置 → 速度限制」里改一次，引擎页不再重复提供。
- Tab 用 SDK 的 `TabBar`；内容区用 `InstantTabView`（`IndexedStack`）瞬时切换，只让指示器短暂动画。桌面原生设置不滑动内容，`TabBarView` 的整页滑入在这里只会显得慢。

判断标准是「同样一次操作，用户的移动距离和需要理解的抽象」。Motrix 的任务视图两分法适合只有本地引擎的产品；Setsuna 要同时容纳远程实例，所以保留「下载 / 实例 / 设置」三个一级入口，把复杂度放进 Tab，而不是放进左栏的树。

### 7.6 平台适配点

UI 层不写 `Platform.is` 分支；差异集中在六个地方：

| 关注点 | 做法 |
|---|---|
| 窗口 | `window_manager` + 原生标题栏；三平台同一套；最小 900×600；背景色跟随主题 |
| 快捷键 | 同一个动作绑定 Ctrl 与 Cmd；`CallbackShortcuts` |
| 菜单 | macOS 可选 `PlatformMenuBar`（关于 / 退出 / 编辑）；Windows/Linux 不加强制菜单 |
| 文件与通知 | 现有 `file_picker`、`local_notifier`、`url_launcher`；不重写 |
| 字体与滚动 | 系统字体 + Flutter 默认平台滚动/转场；不覆盖 `ScrollBehavior`、不自定义 `PageTransitions` |
| 托盘 | 现有 `tray_manager`；Linux 桌面环境不支持时降级为无托盘，不阻塞启动 |

### 7.7 什么时候才值得换

- 产品收缩为 Windows 独占，且「原生 Fluent / Mica」成为明确卖点：可以局部引入 `fluent_ui` 或 `flutter_acrylic`，只做窗口与少数控件，不全局替换。
- 有专职设计团队维护品牌组件库：先抽 tokens 和 1–2 个领域组件，再评估是否脱离 Material。
- Material 在目标平台出现无法绕过的输入法、可访问性或渲染问题：目前没有看到这类证据。

成本对比很直接：换套件约 3–6 周，触及所有页面与测试，Windows 回归风险最高，收益主要是「看起来不同」；原生组件 + 轻主题 3–5 天，和 Batch 1 合并完成，直接解决密度、层级和一致性。风格不是这次改造的瓶颈，信息架构才是。

---

## 八、参考与许可证

参考项目已浅克隆到 `.vscode/references/`（该目录被 `.gitignore` 忽略，不会进入仓库）：

- [Motrix](https://github.com/agalwood/Motrix)：MIT
- [Motrix Next](https://github.com/ATLASxDevx/motrix-next)：MIT
- [AriaNg](https://github.com/mayswind/AriaNg)：MIT

只借鉴信息架构、行列表密度、状态分段与引擎选择位置，不复制代码。若后续复用任何实现，保留原始版权声明，并在 README 的 Acknowledgements 中补充来源与许可证。
