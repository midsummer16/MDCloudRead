# MD云阅读 (`com.ztt.CloudRead`)

基于 **HarmonyOS Stage 模型**、**`@kit.UIDesignKit` HDS 设计规范** 与 **离线 ArkWeb + 原生 `@kit.PDFKit`** 打造的多格式技术文档阅读器，同时内置完整的 **4GB 物理内存 Linux CLI 开发、低内存编译、离线签名与真机原地升级闭环**。

| 项目信息 | 当前值 |
| :--- | :--- |
| 应用名称 | MD云阅读 |
| 应用包名 (`bundleName`) | `com.ztt.CloudRead`（**禁止修改**，确保覆盖升级与沙箱数据保留） |
| 当前版本 | **`v1.9.3` (`versionCode: 1000021`)** |
| SDK 基线 | `compatibleSdkVersion: "6.1.0(23)"` / `targetSdkVersion: "26.0.1"` |
| 目标设备 | HarmonyOS 手机（真机实测 `VOL-AL00`，API 26） |
| 安装包体（Debug 签名） | 约 **`5.9 MB`**（`6,180,297` 字节，0 第三方重型引擎） |
| 开发环境 | Ubuntu 24.04 (`x86_64`) · 4GB RAM · Command Line Tools `26.0.1.450` |

---

## 一、核心功能概览

| 模块 | 能力说明 | 实现技术 |
| :--- | :--- | :--- |
| **多格式离线阅读** | 支持 **Markdown**（GFM 表格、任务清单、代码高亮、KaTeX 公式、Mermaid 图表、YAML Frontmatter、GitHub Alerts、`<details>` 折叠、脚注）、**独立 SVG 矢量图**（安全清洗、双指无损缩放 `0.2x~12x`、拖动/双击复位、4 种画布底色、XML 源码高亮）、**原生 PDF**（加密解锁、书签目录、滑块/页码跳页、搜索跳转、单/双页与连续滚动）、**代码 / JSON / XML / YAML**（38 种语言高亮、行号、换行、代码大纲、JSON 格式化与折叠树）、**TXT / LOG**（长文排版 / 等宽行号切换、章节识别）、**CSV / TSV**（RFC-4180 解析、冻结表头、智能排序、实时筛选、每批 500 行分页）、**离线 HTML**（禁用脚本安全清洗、阅读排版 / 原样式切换、相对路径本地配图） | 离线 `ArkWeb` + 内置 `markdown-it` / `highlight.js` / `KaTeX` / `Mermaid` + 原生 `@kit.PDFKit` |
| **本地管理与创作** | 多格式文档多选导入（5 组 `DocumentViewPicker` 筛选器）、含配图 `.zip` 整包解压导入、新建本地 `.md`（空白 / 待办 / 技术模板）与快捷语法编辑栏、跨文档全文检索（本地 + GitHub，PDF 跳过正文扫描防卡顿）、收藏/最近阅读、书架多格式横向筛选芯片与格式角标 | `@kit.CoreFileKit` + `@kit.BasicServicesKit` (`zlib`) + `Preferences` + 磁盘 JSON 快照备份 |
| **云端双向同步** | 支持 **GitHub / Gitee / GitLab / Gitea**（PAT 硬件级加密托管、镜像加速、ETag/SHA 增量同步、索引范围切换）与 **WebDAV 网盘**（坚果云 / Alist / NAS / Nextcloud，支持 `PROPFIND / HEAD / GET / PUT` 双向回推与冲突副本保护） | `@kit.NetworkKit` + `@kit.RemoteCommunicationKit` + `@kit.Security.AssetStoreKit` |
| **知识库与批注** | 全格式文内多点书签（含 PDF 页码书签）、4 色划线高亮与上下文锚定批注、一键汇总导出读书笔记 `.md`、YAML Frontmatter / `#标签` 聚合、自定义书架分组与 Obsidian `[[双链]]` / 反向链接面板 | `ArkWeb` 选区桥接 + `Preferences` (`SCHEMA_VERSION = 3`) |
| **离线语音与后台播控** | 支持 Markdown / TXT / HTML 分段离线朗读、上下句/暂停/续播、`0.75x~2.0x` 倍速，直走系统媒体音量通道（`STREAM_USAGE_MUSIC`），并接入 **`AVSession` 锁屏/通知栏播控与 `audioPlayback` 后台长时任务** | `@kit.CoreSpeechKit` + `@kit.AVSessionKit` + `@kit.BackgroundTasksKit` |
| **系统体验与隐私安全** | 浅/深色、暖纸感、豆沙护眼绿与 OLED 纯黑主题，**多语言国际化（跟随系统 + 简中 / 繁中 / English / 日本語 / 한국어 / العربية RTL / Deutsch / Italiano / Français）**，自定义本地字体（`.ttf/.otf/.woff2`），Mermaid/宽表全屏双指缩放，横屏 50/50 分屏实时编辑与零权限相册插图，沉浸式阅读进度条，三档陀螺仪自动旋转，**生物识别/PIN 应用隐私锁**，**`PasteButton` 合规智能剪贴板识别**（Git 仓库 / 网页剪藏 / 笔记），以及 **`@kit.FormKit` 桌面服务卡片** | `@kit.UIDesignKit` + `@kit.LocalizationKit` + `@kit.UserAuthenticationKit` + `PasteButton` + `@kit.FormKit` |
| **导出、剪藏、备份与直开** | 离线导出 A4 PDF / SVG 高清 PNG / 原文件与系统分享、网页 URL 剪藏为离线 `.md`、整库 `.zip` 一键备份/恢复（自动剔除私有凭据与重置隐私锁）、系统文件管理多格式 `FileOpen` 直开 | `WebviewController.createPdf` + `@kit.ShareKit` + `@kit.CoreFileKit` |

---

## 二、目录结构

```text
/home/ztt/AI/huawei/
├── app/
│   ├── AppScope/
│   │   ├── app.json5                          # 包名、versionCode、versionName
│   │   └── resources/base/media/app_icon.png  # 1024×1024 RGB 全出血应用图标
│   ├── build-profile.json5                    # compatibleSdkVersion 6.1.0(23) / targetSdkVersion 26.0.1
│   ├── code-linter.json5                      # CodeLinter 静态检查规则
│   ├── hvigor/hvigor-config.json5             # 4GB 低内存 Hvigor 配置（禁 daemon/parallel）
│   └── entry/src/main/
│       ├── module.json5                       # 权限（后台/生物识别）、audioPlayback、Form 扩展与 FileOpen 技能
│       ├── ets/
│       │   ├── entryability/EntryAbility.ets  # 生命周期、沉浸式窗口、应用锁超时、剪贴板探测、卡片路由与外部 URI
│       │   ├── entryformability/EntryFormAbility.ets # @kit.FormKit 桌面卡片生命周期与数据推送
│       │   ├── widget/pages/WidgetCard.ets    # 2*2 / 2*4 桌面服务卡片（最近阅读 + 一键新建）
│       │   ├── models/Models.ets              # 文档/仓库/WebDAV/书签/批注/分组/卡片/设置模型
│       │   ├── pages/Index.ets                # HdsNavigation + 悬浮 HdsTabs 主框架、锁屏浮层与路由
│       │   ├── services/
│       │   │   ├── FileFormatUtil.ets         # 多格式识别、标签提取、高亮语言、角标与 UTD 映射
│       │   │   ├── StorageService.ets         # Preferences (v3) + 备份快照 + 全文检索 + 双链 + 卡片载荷
│       │   │   ├── ImportService.ets          # 多格式/ZIP/外部 URI/相册插图/本地字体导入
│       │   │   ├── GitHubSyncService.ets      # 多 Git 平台（GitHub/Gitee/GitLab/Gitea）增量同步
│       │   │   ├── WebDavSyncService.ets      # WebDAV PROPFIND/HEAD/GET/PUT 双向同步
│       │   │   ├── WebClipperService.ets      # 网页 URL 剪藏为离线 Markdown
│       │   │   ├── BackupService.ets          # 整库 .zip 备份与恢复（剔除凭据）
│       │   │   ├── TokenVaultService.ets      # AssetStoreKit 加密托管 PAT 与 WebDAV 密码
│       │   │   ├── ExportService.ets          # PDF/PNG/原文件导出与系统分享
│       │   │   ├── TtsService.ets             # 离线语音朗读（媒体音量通道）
│       │   │   ├── TtsSessionManager.ets      # AVSession 锁屏播控与 audioPlayback 后台任务
│       │   │   ├── AppLockService.ets         # @kit.UserAuthenticationKit 人脸/指纹/PIN 应用锁
│       │   │   ├── ClipboardUtil.ts           # 智能剪贴板内容分类（Git 仓库 / 网页 / 笔记）
│       │   │   ├── I18n.ets                   # 多语言引擎（跟随系统 + 9 语种切换 + RTL + 词典按需加载）
│       │   │   └── WidgetRefreshService.ets   # 批量刷新桌面卡片并自动清理失效 formId
│       │   └── views/
│       │       ├── BookshelfTab.ets           # 统一全量书架、全文检索、分组/标签、新建、剪藏与 PasteButton
│       │       ├── GitHubTab.ets              # 云端同步列表（Git 仓库 + WebDAV 网盘）
│       │       ├── RepoDetailPage.ets         # Git / WebDAV 目录树与平铺浏览
│       │       ├── RepoFormSheet.ets          # Git 仓库新增/编辑表单（支持预填 URL）
│       │       ├── WebDavFormSheet.ets        # WebDAV 新增/编辑表单与连接测试
│       │       ├── ReaderPage.ets             # ArkWeb 多格式阅读、分屏编辑、书签/批注/双链与后台朗读
│       │       ├── PdfReaderPage.ets          # 原生 @kit.PDFKit 阅读页（含页码书签）
│       │       ├── SettingsTab.ets            # 主题/旋转/同步策略/整库备份/隐私锁/版本信息
│       │       └── ThemeHelper.ets            # 主题、状态栏、方向、常亮与格式化工具
│       └── resources/
│           ├── base/profile/form_config.json    # 桌面服务卡片配置（2*2 / 2*4）
│           ├── base/media/start_window_icon.png # 192×192 RGBA 超椭圆冷启动闪屏图标
│           ├── {zh_CN,zh_Hant,en,ja,ko,ar,de,it,fr}/element/string.json # 系统级多语言应用名与卡片描述
│           └── rawfile/
│               ├── i18n/                        # 8 份 507 键多语言 JSON 词典
│               └── reader/                      # index.html / reader.css / reader.js / vendor/
├── assets/cloudread_icon_1024.png             # 独立导出 1024×1024 主图标
├── release/v1.2.1/                            # 发布清单、商店素材、隐私政策与 SHA256 校验（产物包已 gitignore）
├── scripts/                                   # 环境检查、CLT 初始化、低内存构建、签名与部署脚本
├── Makefile                                   # 常用开发命令入口
├── AGENTS.md                                  # 工作区强制规范（README 追加与 Git 提交约定）
├── .gitignore                                 # 忽略 .signing/、.toolchain/、构建缓存与 *.hap/*.app
└── README.md                                  # 项目说明与全版本更新日志
```

> 注：`.signing/`（证书与私钥）、`.toolchain/`（Command Line Tools）、`downloads/*.zip` 与 `*.hap` / `*.app` 仅存于本地，已由 `.gitignore` 严格忽略，不会提交进 Git。

---

## 三、4GB 内存 Linux CLI 开发、编译、签名与真机升级

### 1. 首次环境搭建
1. 从 [华为开发者联盟下载中心](https://developer.huawei.com/consumer/cn/download/command-line-tools-for-hmos) 下载 **Command Line Tools for Linux (`x86_64`)** 压缩包，放入 `downloads/`。
2. 初始化工具链与环境变量：
   ```bash
   make setup
   ./scripts/setup-clt.sh --bashrc   # 可选：写入 ~/.bashrc 自动加载
   ```
3. 体检与检查：
   ```bash
   make check    # 体检内存、zram、JDK、Node、工具链与真机状态
   make lint     # 运行 codelinter 静态检查
   make build    # 低内存模式编译 debug 未签名 HAP
   ```

### 2. 常用命令速查 (`Makefile`)

| 命令 | 说明 |
| :--- | :--- |
| `make check` | 全面体检系统内存、zram、Swap、运行时、CLT 工具链、HDC 与签名文件 |
| `make setup [ZIP=路径]` | 解压安装 Command Line Tools，修复权限并同步工程 SDK 版本 |
| `make udev` | 写入华为 USB 调试 `udev` 规则（需 `sudo`，仅 USB 调试需要） |
| `make lint` | 运行 `codelinter` 检查 ArkTS 源码规范（交付须零缺陷） |
| `make build` | 4GB 低内存模式编译 `debug` 版未签名 `.hap` |
| `make build-release` | 4GB 低内存模式编译 `release` 版未签名 `.hap` |
| `make build-app` | 4GB 低内存模式编译 `release` 版 `.hap` 与上架用 `.app` |
| `make gen-csr` | 本地生成调试 ECC 密钥库 `.signing/debug.p12` 与 `.signing/debug.csr` |
| `make gen-release-csr` | 本地生成上架发布密钥库 `.signing/release.p12` 与 `.signing/release.csr` |
| `make udid` | 读取已连接鸿蒙真机的 64 位 UDID |
| `make sign` | 使用 `hap-sign-tool.jar` 离线调试签名生成 `entry-default-signed.hap` |
| `make sign-release` | 使用 AGC 发布证书/Profile 签名 release `.hap` 与 `.app` |
| `make run` | 通过 USB 真机 **`hdc install -r` 原地覆盖安装** 并启动 `EntryAbility` |
| `make run-wifi ADDR=IP:PORT` | 通过 Wi-Fi 无线调试安装并启动应用（免 `sudo`） |
| `make log` | 过滤查看真机 `CloudRead` / `com.ztt.CloudRead` 实时 `HiLog` |
| `make clean` | 停止残留 `hvigor` 守护进程并清理构建缓存目录 |

### 3. 4GB 物理内存优化机制
- **运行时限额**（`scripts/env.sh`）：`NODE_OPTIONS="--max-old-space-size=1536"`、`HAP_SIGN_JVM_OPTS="-Xmx384m"`；优先使用 CLT 内置 Node 与 JRE。
- **Hvigor 策略**（`app/hvigor/hvigor-config.json5`）：`daemon: false`、`parallel: false`、`incremental: true`、`hvigor.pool.maxSize: 2`、`ohos.arkCompile.maxSize: 1`、`enableMemoryCache: false`。
- **实测峰值**：完整编译总耗时约 `12~15s`，单进程峰值 RSS 约 `586~631 MiB`，编译结束后内存立即归还。
- **IDE 轻量化**（`.vscode/settings.json`）：仅推荐 `NailyZero.vscode-naily-ets`，`typescript.tsserver.maxTsServerMemory: 512`，排除 `.toolchain/`、`downloads/`、`oh_modules/`、`.hvigor/`、`build/` 监听。

### 4. 真机连接、离线签名与覆盖升级红线
1. **连接真机**：USB 开启开发者选项与 USB 调试并信任本机（首次需 `make udev`），或使用无线调试 `make run-wifi ADDR=192.168.x.x:xxxxx`。
2. **离线签名**：`make udid` 获取真机 UDID -> `make gen-csr` -> 在 AppGallery Connect 为包名 **`com.ztt.CloudRead`** 申请调试证书（保存为 `.signing/debug.cer`）与 Profile（保存为 `.signing/debug.p7b`）-> `make sign`。
3. **升级数据无损红线**：
   > 真机更新版本**严禁执行 `hdc uninstall`**！请始终递增 `app/AppScope/app.json5` 的 `versionCode`、保持 `bundleName: "com.ztt.CloudRead"` 及存储键不变，使用 **`make run`（内部为 `hdc install -r`）** 原地覆盖安装以保留所有本地文档、阅读进度与 GitHub 仓库配置。

---

## 四、开发维护与版本记录约定

本项目通过根目录 [AGENTS.md](AGENTS.md) 固化以下协作规范（后续每次迭代/修复自动执行）：

1. **同步更新 README**：每次功能新增、缺陷修复或版本变更完成后，必须在下方「版本更新日志（Changelog）」**顶部**追加对应条目（版本号、`versionCode`、改动摘要与关键验证结果）。
2. **规范 Git 管理**：
   - 使用 Conventional Commits（`feat:` / `fix:` / `docs:` / `refactor:` / `chore:`）提交变更；
   - 提交前核查 `git status` 与暂存列表，严禁将 `.signing/`、`*.p12`、`*.cer`、`*.p7b`、`*.csr`、`*.env`、`.toolchain/`、`*.hap`、`*.app` 纳入版本库；
   - 每次 `versionCode` / `versionName` 递增发版时创建对应附注 Git Tag（如 `v1.4.0`）。

---

## 五、版本更新日志（Changelog）

> 倒序排列：后续新版本或修改记录请直接追加在本提示行下方、最新版本之上。

### `v1.9.3` (`versionCode: 1000021`) — 修复切换语言后按钮未跟随更新并新增应用主题色设置
- **全量修复 `@Builder` 语言实时响应性（全部视图 + `ThemeHelper.ets`）**：
  - 根因：ArkUI `@Builder` 将 `L('...', this.appLang)` 按值传入后，切换 `appLang` 不会重新调用该 `@Builder` 更新文本，导致设置页的「陀螺仪自动 / 跟随系统 / 锁定竖屏」、主题模式、默认阅读背景、底部 Tab 及各表单/筛选芯片残留旧语言；
  - 将 `SettingsTab`、`Index`、`BookshelfTab`、`ReaderPage`、`PdfReaderPage`、`RepoDetailPage`、`RepoFormSheet`、`WebDavFormSheet` 中全部 21 处 `@Builder` 改为传入静态 `labelKey` 或枚举，在函数体内部直接调用 `L(..., this.appLang)` / `Lf(..., this.appLang)`，并为 `SettingsTab` 芯片排补齐横向 `Scroll`（`EdgeEffect.Spring` + `alwaysEnabled: true`）；
  - 为 `formatRelativeTime(ts, lang)` 补传 `this.appLang`（覆盖 `BookshelfTab`、`GitHubTab`、`RepoDetailPage`）。
- **新增 6 套高对比度应用主题色设置（`Models.ets` / `ThemeHelper.ets` / `StorageService.ets` / `EntryAbility.ets` / 全视图 / `reader.js` / `WidgetCard.ets`）**：
  - 支持 **鸿蒙蓝（默认）/ 翡翠绿 / 湖光青 / 琥珀橙 / 丁香紫 / 绯红玫** 6 套预设（浅/深色均满足 WCAG AA `>= 4.55:1`），将 `ACCENT_PRESETS` 与 `getAccentPreset()` 置于纯数据层 `Models.ets` 避免循环依赖；
  - 通过 `AppStorage`（`appAccentId`、`appAccent`、`appAccentText`，随浅/深色自动联动）+ `Index.ets` `WithTheme` + `ThemeControl.setDefaultTheme` + `reader.js` `--cr-accent` + `WidgetCard` 联动，实现导航栏、书架、云同步、设置、WebView、PDF、开关/滑块、动作菜单与桌面卡片零重启即时生效；
  - `BookshelfTab` 圆形 `PasteButton` 通过 `ForEach([this.appAccent])` 在换色时重建静态实例，满足鸿蒙安全控件规范。
- **多语言与版本同步**：8 份 `rawfile/i18n/*.json` 补齐 7 个新词条（各 `528` 键，`BAD_BUILDERS: 0`、`BAD_COLORS: 0`）；`app.json5` 递增至 `1000021 / "1.9.3"`，`BackupService.ets` 与 `SettingsTab.ets` 同步更新。
- **验证**：`node --check reader.js` 通过；`make lint` 零缺陷；`make build` 成功（`31.6s`，总耗时 `0:33.75`，峰值 RSS `690.7 MiB`）；`make sign` 成功，签名包 **`6,180,297` B (`5.89 MB` / `5.9M`)**；真机 `8AZUT26815010264` 原地覆盖安装成功（`bm dump` 确认 `1000021 / 1.9.3`）；实测不重启应用从简体中文切至 English，设置页全部芯片（`System/Light/Dark`、`Blue/Emerald/...`、`Auto (gyro)/System/Lock portrait`、`System/Sepia/Sage/OLED black`）与底部 Tab 实时更新；实测切换「翡翠绿」后设置页、开关、底部 Tab、书架、圆形 `PasteButton`（通过安全控件授权）与阅读器 WebView（引用条、Mermaid 全屏按钮、双链、脚注与进度箭头）全部同步变色，`hilog` 零崩溃；收尾已将真机恢复为简体中文 + 鸿蒙蓝。

### `v1.9.2` (`versionCode: 1000020`) — 书架首页精简重构与分组长按管理
- **顶部导航栏双图标直达（`Index.ets`）**：书架页右上角拆分为 **「新建 `.md`」**（`sys.symbol.square_and_pencil`，一键直达）与 **`+` 导入/剪藏**（精简为导入文档、导入 `.zip`、网页 URL 剪藏 3 项）。
- **书架头部 6 排 → 2 排精简重构（`BookshelfTab.ets`）**：
  - 移除与右上角重复的 3 个大按钮行（竖屏/横屏统一收口）；
  - 将常驻 `智能粘贴` 卡片缩为搜索框右侧 **40×40 圆形静态 `PasteButton`**（0 额外行高，满足鸿蒙安全控件不可动态改样式约束）；
  - 保留 `全部 / 本地 / 云端 / 最近 / 收藏` 一级筛选常驻，右侧新增 **「筛选」** 开关按钮，点击后在行内展开 **格式 / 分组 / `#标签`** 筛选卡片（含「重置」）；面板收起且有激活条件时展示可点 `×` 清除的已选胶囊，同步更新空状态提示文案。
- **自定义分组重命名与长按管理（`StorageService.ets` / `BookshelfTab.ets`）**：新增 `renameFolder()`（删除能力保留原有文档并自动清空成员 `folderId`）；分组胶囊包裹 `Row` 并使用互斥手势组（`LongPressGesture(400ms)` + `TapGesture`）弹出「重命名分组 / 删除分组（保留文档）」菜单，无分组时右滑移动自动展开筛选区与新建输入框；`ForEach` key 含 `f.name` 确保重命名即时刷新。
- **多语言与版本同步**：8 份 `rawfile/i18n/*.json` 全部补齐 14 个新增词条（各 521 键，100 项 `Index/BookshelfTab` 引用键占位符校验通过）；`app.json5` 递增至 `1000020 / "1.9.2"`，`BackupService.ets` 与 `SettingsTab.ets` 同步更新。
- **验证**：`make lint` 零缺陷；`make build` 成功（`21.2s`，总耗时 `0:23.46`，峰值 RSS `740.2 MiB`）；`make sign` 成功，签名包 **`6,116,405` B (`5.83 MB` / `5.9M`)**；真机 `8AZUT26815010264` 原地覆盖安装成功（`bm dump` 确认 `1000020 / 1.9.2`）；实测确认首页 2 排精简布局、行内展开筛选面板、激活筛选胶囊、临时分组新建 → 长按菜单 → 重命名 → 删除（原有 `专利` 分组完好无损）、40×40 圆形 `PasteButton` 正常通过安全控件授权，`hilog` 零崩溃。

### `v1.9.1` (`versionCode: 1000019`) — 修复 Mermaid/SVG 全屏缩放消失与重写《欢迎使用 MD云阅读》
- **修复 Mermaid 全屏缩放 `0×0` 塌陷与同类 SVG/缩放问题（`reader.js` / `reader.css`）**：
  - 根因：Mermaid 生成的 `<svg width="100%" viewBox="...">` 在 Flex 弹层 `.cr-zoom-inner`（`width: auto`）下塌陷为 `0×0` px，且 `cloneNode(true)` 复制出重复 `id` / `url(#...)`；
  - 新增 `parseSvgPixelAttr()`（正确忽略 `%` / `auto`）、`computeFitDimensions()`、`rewriteSvgCloneIds()`（最长 ID 优先替换 `<style>` 与 `url(#...)`/`href`）及 `prepareSvgCloneForZoom()`，将克隆 SVG 规范化为显式像素尺寸并隔离 ID；
  - 举一反三同步修复：`sanitizeSvgMarkup()` 与 `renderSvgView()` 解决独立 `viewBox`-only / `width="100%"` SVG 塌陷；`crRequestSvgPng()` 导出 PNG 前写入显式 `width`/`height`；宽表全屏自动按视口缩放并作为「复位」比例；Mermaid 渲染失败时隐藏「全屏缩放」按钮；`crRender`/`crSetLang` 时自动关闭残留缩放弹层；修正 `reader.css` 中 `html[data-dir="rtl"] .cr-zoom-bar` 选择器拼写错误（原 `.cr-zoom-toolbar`）并移除 `.svg-inner` / `.cr-zoom-inner` 冲突的宽高限制。
- **重写内置《欢迎使用 MD云阅读》（`StorageService.ets`）**：
  - 全面覆盖 `v1.9.x` 现有能力（多格式离线阅读、Git 多平台 + WebDAV 双向同步、知识库批注与双链、后台朗读与隐私锁、10 种语言与 RTL、桌面卡片、整库备份及常用手势速查），附带可交互 GFM 宽表、代码块、KaTeX 公式、Mermaid 流程图、`<details>` 折叠、脚注与双链示例；
  - 引入 `KEY_WELCOME_VERSION = 'builtin_welcome_ver'`（`WELCOME_DOC_VERSION = 2`），仅在旧内置文档未被用户改写时单次安全刷新（保留收藏、进度与分组）。
- **版本与备份清单**：`app.json5` 递增至 `1000019 / "1.9.1"`，`BackupService.ets` 与 `SettingsTab.ets` 同步更新（保持 i18n 键不变）。
- **验证**：`node --check reader.js` 与 SVG 辅助函数自检通过（`SVG_ZOOM_HELPERS_SELF_CHECK_OK`）；`make lint` 零缺陷；`make build` 成功（`15.3s`，总耗时 `0:17.60`，峰值 RSS `679.5 MiB`）；`make sign` 成功，签名包 **`6,089,119` B (`5.8 MB`)**；真机 `8AZUT26815010264` 原地覆盖安装成功（`bm dump` 确认 `1000019 / 1.9.1`），实拍确认书架内置示例已自动迁移为 `欢迎使用 MD云阅读`（`#指南`、`#示例`、`5.6 KB`、`已读 81%`），`hilog` 零崩溃。

### `v1.9.0` (`versionCode: 1000018`) — 多语言国际化（跟随系统 + 9 语种自定义 + 阿拉伯语 RTL）
- **核心多语言引擎（`I18n.ets` + `Models.ets` + `StorageService.ets`）**：
  - 默认「跟随系统」，自动解析设备语言并支持自定义切换 **简体中文 / 繁體中文 / English / 日本語 / 한국어 / العربية（RTL）/ Deutsch / Italiano / Français**（共 10 种模式）；
  - 采用按需加载单份 `rawfile/i18n/<lang>.json` 词典策略，兼顾 4GB 低内存编译速度与包体精简（未切换语种零驻留内存）；
  - `EntryAbility` 在 `onCreate` 阶段初始化词典、仅在 `loadContent` 后对非 `system` 模式调用 `setLanguage` 并同步 `i18n.System.setAppPreferredLanguage`；`system` 模式通过 `onConfigurationUpdate` 实时响应系统语言变化；
  - `EntryFormAbility` 与 `WidgetCard` 同步支持多语言及阿拉伯语 RTL。
- **系统级资源与全链路本地化**：
  - 在 `AppScope/resources` 与 `entry/src/main/resources` 新增 9 组限定词目录（`zh_CN` / `zh_Hant` / `en` / `ja` / `ko` / `ar` / `de` / `it` / `fr`）的 `element/string.json`（保留 `base` 兜底）；
  - 在全部 10 个视图、9 个业务服务、`WidgetCard` 及 `ArkWeb`（`reader.js` / `reader.css` / `index.html`）接入 `L()` / `Lf()` / `rL()` / `rLf()`，覆盖全部 **507** 个键（443 ArkTS + 64 Reader）；
  - `SettingsTab.ets`「外观与阅读主题」新增「应用语言」入口与选单半模态，切换后免重启即时刷新全局 UI、WebView 与桌面卡片；
  - 阿拉伯语界面启用 `Direction.Rtl` 与 `html[data-dir="rtl"]`，同时保持代码块、行号、KaTeX 公式、Mermaid 图表与 SVG 画布为 `LTR` 排布；离线 TTS 引擎语音参数维持 `'zh-CN'` 不变，避免无外语语音包设备朗读失败。
- **版本与备份清单**：`app.json5` 递增至 `1000018 / "1.9.0"`，`BackupService.ets` 同步更新 `appVersion: '1.9.0'`。
- **验证**：`node --check reader.js`、`resolveSystemLanguage` 断言自检通过（`I18N_RESOLVE_SELF_CHECK_OK`）；Python 校验确认全部 8 份词典 `507/507` 键全覆盖、0 空值、0 占位符偏差、64 个 `READER_I18N_KEYS` 全对齐及全部 10 组 `string.json` 键位一致；`make lint` 零缺陷；`make build` 成功（`21.2s`，总耗时 `0:23.19`，峰值 RSS `778.7 MiB`，`restool` 通过全部 10 组限定词目录）；`make sign` 成功，签名包 **`6,077,801` B (`5.8 MB`)**；当前未检测到 USB 设备（`[Empty]`），连接真机后执行 `make run` 即可原地覆盖升级。

### `v1.8.5` (`versionCode: 1000017`) — 全页面边界弹性回弹（UX 2.1.5.3.3）与四色高亮栏下方避让
- **举一反三补齐全部可滚动容器边界动效**（对齐华为《通用应用 UX 体验标准》2.1.5.3.3）：
  - 4 个主 `List`（`BookshelfTab` / `GitHubTab` / `SettingsTab` / `RepoDetailPage`）升级为 `.edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })`，短列表/空态也能回弹；
  - 6 个半模态 `List`（`ReaderPage` 书签/批注/双链/目录、`PdfReaderPage` 用户书签/目录）补齐 `.edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })`；
  - 10 个 `Scroll()`（4 个横向筛选/语法工具栏 + 6 个表单/设置半模态纵向滚动容器）补齐 `.edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })`，上下/左右到边均回弹；
  - `ReaderPage` 的 `Web` 组件开启 `.overScrollMode(OverScrollMode.ALWAYS)`。
- **四色高亮栏改为选区下方显示，避免遮挡系统「复制/全选」互动窗（`reader.js` / `reader.css`）**：
  - 新增 `computeSelectionBarTop()` 与 `positionSelectionToolbar()`：常规位置放置于 `rectBottom + 44`（避开上方系统菜单与下方拖拽水滴），贴近顶部（`rectTop < 88`）系统菜单下翻时自动避让至 `rectBottom + 108`，贴底时钳位至视口底部；
  - 补充 `scroll` 滚动跟随定位及 `.cr-sel-bar` 的 `user-select: none; touch-action: manipulation;`。
- **版本与备份清单**：`app.json5` 递增至 `1000017 / "1.8.5"`，`SettingsTab.ets` 与 `BackupService.ets` 同步更新。
- **验证**：`node --check reader.js` 与 `computeSelectionBarTop` 自检通过（`SELECTION_BAR_SELF_CHECK_OK`）；审计确认 `List(10) + Scroll(10) = 20` 处 `Spring + alwaysEnabled`、`Web(1)` 处 `OverScrollMode.ALWAYS`；`make lint` 零缺陷；`make build` 成功（`21.2s`，总耗时 `0:23.40`，峰值 RSS `745.3 MiB`）；`make sign` 成功，签名包 **`5,721,663` B (`5.5 MB`)**；真机 `8AZUT26815010264` 原地覆盖安装 `hdc install -r` 成功（`bm dump` 确认 `1000017 / 1.8.5`）；拉起时手机处于锁屏（`10106102`），待解锁后目视复核回弹与划词避让效果；`hilog` 零崩溃。

### `v1.8.4` (`versionCode: 1000016`) — 放宽锚点伪标签过滤正则至含中文
- **彻底清理中英文编号锚点伪标签（`StorageService.ets`）**：提取共享正则 `ANCHOR_SLUG_TAG_RE = /^\d+-[a-z0-9_\-\u4e00-\u9fa5]+$/i`，同时在 `normalizeDoc()` 与 `getAllTags()` 生效，使书架顶部标签栏与单篇文档卡片角标立即隐藏历史同步缓存中的 `#31-步骤一-定义副表拼接窗口`、`#323-sql函数的返回值类型是nullable` 等伪标签（保留 `#HarmonyOS`、`#2026`、`#学习笔记`、`#笔记-2026` 等正常标签）。
- **版本与备份清单**：`app.json5` 递增至 `1000016 / "1.8.4"`，`SettingsTab.ets` 与 `BackupService.ets` 同步更新。
- **验证**：`node` 正则自检 `ANCHOR_REGEX_SELF_CHECK_OK`；`make lint` 零缺陷；`make build` 成功（`16.6s`，总耗时 `0:18.78`，峰值 RSS `619.7 MiB`）；`make sign` 成功，签名包 **`5,715,128` B (`5.5 MB`)**；真机 `8AZUT26815010264` 原地覆盖安装 `hdc install -r` 成功（`bm dump` 确认 `1000016 / 1.8.4`），`uitest dumpLayout` 实测书架标签栏仅剩 `+ 分组`，中英文编号锚点伪标签全部清除。

### `v1.8.3` (`versionCode: 1000015`) — 真机全流程 QA 修复：目录弹窗、标签过滤与友好异常提示
- **修复目录半模态关闭按钮遮挡（`ReaderPage.ets` / `PdfReaderPage.ets`）**：将 `.bindSheet` 的 `showClose` 设为 `false`，保留 `dragBar: true`、下拉、侧滑返回与点击空白处关闭，彻底消除系统圆形 `X` 按钮遮挡第 4 个页签 `双链(0)` 的问题。
- **修复 Markdown 锚点链接污染书架标签（`FileFormatUtil.ets` / `StorageService.ets`）**：`extractMarkdownTags()` 在 `#tag` 扫描前剥离 `](...)` 与 HTML `href="..."`；`getAllTags()` 同步过滤已缓存的 ASCII 编号锚点（`/^\d+-[a-z0-9-]+$/i`）。*注：真机复测发现旧缓存中含中文的编号锚点（如 `#31-步骤一-定义副表拼接窗口`、`#323-sql函数的返回值类型是nullable`）仍需后续扩展字符类过滤。*
- **统一同步网络异常文案（`GitHubSyncService.ets` / `WebDavSyncService.ets` / `GitHubTab.ets`）**：新增 `GitHubSyncService.formatSyncError()` 兼容 `Error`、`BusinessError` 及历史原始 JSON 字符串，映射 `2300028`（超时）、`2300006`（DNS）、`2300007`（连接失败）、`2300060/2300058`（SSL）为中文提示并截断 `<= 120` 字符。
- **版本与备份清单**：`app.json5` 递增至 `1000015 / "1.8.3"`，`SettingsTab.ets` 与 `BackupService.ets` 同步更新。
- **验证**：`node` 自检 `ALL_SELF_CHECKS_OK`；`make lint` 零缺陷；`make build` 成功（`19.4s`，峰值 RSS `756.1 MiB`）；`make sign` 成功，签名包 **`5,715,460` B (`5.5 MB`)**；真机 `8AZUT26815010264` 原地覆盖安装（`bm dump` 确认 `1000015 / 1.8.3`）；真机实拍通过云同步（5 仓全部成功绿态）、Markdown 4 页签目录零遮挡、SVG 矢量预览、原生 PDFKit 论文渲染（12 页）、深色模式悬浮毛玻璃底栏，并清理临时剪藏 `网页剪藏`；`hilog` 扫描零崩溃（`ZERO_CRASHES`）。

### `v1.8.2` (`versionCode: 1000014`) — 自动默认分支、Gitee 目录树同步与安全加固
- **修复 GitHub / Gitee 同步报错（`GitHubSyncService.ets`）**：
  - 分支 `404` / `422` 自动查询仓库 `default_branch`（及 `main ↔ master` 回退）并回写配置；
  - GitHub 公开库 API `403` 限流时直接跳过提交检测走无限制 Zipball 下载（并在 `main` 404 时重试 `master`）；
  - Gitee 弃用返回登录/验证码 HTML 页的网页归档接口，改用官方 API v5 `git/trees/{branch}?recursive=1` + `raw` 并发（4）下载，优先 `README` 与 `docs/`（默认上限 `150` 篇、单文件 `8 MB`，大仓可配子目录）；
  - 解压前校验 ZIP 魔数 `PK`（`0x50 0x4B`），杜绝把 HTML 错误页交给 `zlib` 抛出 `BusinessError 900003`。
- **离线审计安全加固**：
  - `BackupService.ets` 补充恢复清单 `..` 路径穿越校验并更新 `appVersion: '1.8.2'`；
  - `WebDavSyncService.ets` 修复子目录文档冲突备份落在根目录的问题。
- **验证**：`make lint` 零缺陷；`make build` 成功（`11.18s`，峰值 RSS `710.2 MiB`）；`make sign` 成功，签名包 **`5,705,898` B (`5.4 MB`)**；真机 `8AZUT26815010264` 原地覆盖安装成功（`bm dump` 确认 `1000014 / 1.8.2`）；`curl` 端到端验证 `MhLiao/DB@master` ZIP `504b0304` 与 `OpenMLDB@main` / `GreatSQL@master` Gitee Tree + Raw `200 text/plain` 全部通过；真机实时交互 Suite 1~5 因手机息屏锁定（`10106102`）待解锁后补测。

### `v1.8.1` (`versionCode: 1000013`) — 书架同步资料按文件夹展示与真机排版修复
- **书架云端同步文件夹视图**：`BookshelfTab.ets` 在 `全部` 与 `云端` 默认未筛选/未搜索状态下，将每个有文档的 Git 仓库与 WebDAV 源聚合展示为单个文件夹卡片（平台角标、文档总数、子目录数、同步时间与未读更新红点），点击直达 `RepoDetailPage` 按目录树浏览；搜索、格式筛选或标签/分组筛选时仍可直达全部匹配文件。`RepoDetailPage.ets` 列表项补充阅读进度与收藏星标按钮。
- **真机发现的问题修复**：
  - `Index.ets` 为根 `HdsNavigation` 增加 `.hideBackButton(true)`，移除 3 个主 Tab 左上角多余的 `<` 返回箭头；
  - `Index.ets` 新增 `switchTab(index)` 同步调用 `tabsController.changeIndex(index)`，修复 `PasteButton` / 菜单编程式切换 Tab 时标题高亮与视口内容不同步的问题；
  - `BookshelfTab.ets` 为横向筛选 `Scroll()` 增加 `.align(Alignment.Start)`，修复 `+ 分组` 单个芯片居中显示；
  - `reader.css` 覆写 `.code-wrap .cr-code-pre` 的内边距与字号，修复 Markdown 代码块左侧行号与代码行垂直错位；
  - `EntryAbility.ets` + `BookshelfTab.ets` 补充 `pendingNewDoc` 标记，修复桌面卡片冷启动点击「+ 新建」时被 `aboutToAppear()` 忽略的边界情况。
- **验证**：`make lint` 零缺陷；`make build` 成功（`11.11s`，总耗时 `0:13.37`，峰值 RSS `703.8 MiB`）；`make sign` 成功，签名包 **`5,677,663` B (`5.4 MB`)**；真机 `8AZUT26815010264` 原地覆盖安装 `hdc install -r` 成功（`bm dump` 确认 `1000013 / 1.8.1`），实拍截图确认书架文件夹卡片、去返回箭头、`+ 分组` 靠左及代码块行号对齐全部正常，零 `CloudRead` JS/ArkTS 报错。

### `v1.8.0` (`versionCode: 1000012`) — 锁屏后台朗读、生物识别应用锁、智能剪贴板与桌面服务卡片
- **离线 TTS 后台长时播放与锁屏播控（`@kit.AVSessionKit` + `@kit.BackgroundTasksKit`）**：新建 `TtsSessionManager.ets`，`module.json5` 新增 `ohos.permission.KEEP_BACKGROUND_RUNNING` 与 `EntryAbility` `backgroundModes: ["audioPlayback"]`；联动 `TtsService.ets` 与 `ReaderPage.ets`，实现锁屏/通知栏标题同步、播放/暂停/停止/上下句回调及播完/退出自动释放资源。
- **生物识别 / PIN 应用隐私锁（`@kit.UserAuthenticationKit`）**：新建 `AppLockService.ets`，`module.json5` 新增 `ohos.permission.ACCESS_BIOMETRIC`；`SettingsTab.ets` 新增「隐私与安全」开关（开启与关闭均需身份验证防误锁，跨设备恢复备份时强制置 `false`）；`EntryAbility.ets` 与 `Index.ets` 支持冷启动与后台超过 15 秒锁定并展示毛玻璃解锁浮层。
- **合规智能剪贴板捕获（`PasteButton` 安全控件）**：新建 `ClipboardUtil.ts`（含 `node` 自检），`EntryAbility.ets` 通过免权限 `hasDataSync()` 提示剪贴板状态；`BookshelfTab.ets` 集成原生 `PasteButton` 胶囊，一键按内容自动路由至 **Git 仓库预填**（`RepoFormSheet.ets` `initialRepoUrl`）、**网页 URL 剪藏** 或 **新建剪贴板 Markdown 笔记**。
- **HarmonyOS 桌面服务卡片（`@kit.FormKit`）**：新建 `EntryFormAbility.ets`、`WidgetCard.ets`、`WidgetRefreshService.ets` 与 `profile/form_config.json`，支持 `2*2` / `2*4` 规格展示最近阅读 Top 3（进度/格式角标）与「+ 新建」快捷入口，点击直达对应文档或新建表单；`StorageService.ets` 新增 `KEY_FORM_IDS` 与扁平化 `WidgetCardPayload`，阅读退出/退至后台自动刷新并清理失效 `formId`。
- **验证**：`ClipboardUtil` `node` 自检通过；`make lint` 零缺陷；`make build` 成功（`16.27s`，总耗时 `0:18.78`，峰值 RSS `774.6 MiB`）；`make sign` 成功，签名包 **`5,651,924` B (`5.4 MB`)**（较 `v1.7.0` 增 `+138.4 KB`）；`hdc list targets` 当前 `[Empty]`，待连接真机通过 `make run`（`hdc install -r`）原地覆盖验收。

### `v1.7.0` (`versionCode: 1000011`) — Mermaid/宽表全屏缩放、横屏分屏编辑、沉浸阅读、新主题与自定义字体
- **Mermaid 图表与宽表格全屏缩放**：`reader.js` / `reader.css` 为 `.mermaid-wrap` 与 `.table-wrap` 新增「全屏缩放 / 全屏表格」按钮，支持双指无损缩放（`0.3x~8x`）、单指拖动平移与双击复位。
- **横屏「左写右看」实时分屏预览 & 零权限相册插图**：`ReaderPage.ets` 横屏编辑 Markdown 时自动以 50/50 双栏保活 `Web` 进行 300ms 防抖实时预览；语法栏新增「插图」，调用 `photoAccessHelper.PhotoViewPicker`（零媒体权限）拷入文档 `images/` 目录并自动插入相对引用。
- **沉浸式全屏与顶部阅读进度条**：单击正文非交互区域通过 `HdsNavDestination.hideTitleBar` 隐藏/唤出标题栏，顶部固定 `2.5px` 阅读进度条。
- **护眼新主题与自定义本地字体**：新增 **豆沙护眼绿 (`#E3EDCD`)** 与 **OLED 纯黑 (`#000000`)** 主题；支持导入 `.ttf/.otf/.woff2` 至 `${filesDir}/fonts/`（通过 `Web.onInterceptRequest` 离线提供，零包体增加），并纳入整库 `.zip` 备份恢复。
- **代码块增强与盘古之白**：Markdown 代码块支持可选行号列与超 25 行自动折叠/展开，新增中英文混排自动加空格开关；`StorageService.ets` 新增 `cloneSettings()` 防止设置项被局部覆盖。
- **验证**：`node --check reader.js` 通过；`make lint` 零缺陷；`make build` 成功（`17.37s`，峰值 RSS `661.6 MiB`）；`make sign` 成功，签名包 **`5,510,166` B (`5.3 MB`)**（较 `v1.6.0` 仅增 `+42.0 KB`）；`hdc list targets` 当前 `[Empty]`，待连接真机原地覆盖验收。

### `v1.6.0` (`versionCode: 1000010`) — 全格式文内书签、划线高亮批注、标签/文件夹与 Obsidian 双链
- **全格式文内多点书签**：`ReaderPage.ets`（MD/TXT/HTML 等）与 `PdfReaderPage.ets`（PDF）目录半模态新增「书签」分页，支持记录阅读位置/页码、自动摘要、备注与一键跳转/删除。
- **划线高亮与阅读批注**：`reader.js` / `reader.css` 新增选区悬浮工具条（黄/绿/蓝/粉 4 色高亮 + 写批注）、基于上下文（`prefix/quote/suffix`）持久化还原高亮与跳转脉冲动画；`ReaderPage.ets` 提供批注编辑浮层卡片及 **「一键汇总导出读书笔记 `.md`」**（含 `[[来源文档]]` 双链）。
- **自定义文件夹与 `#标签` 聚合**：`FileFormatUtil.ets` 新增 `extractMarkdownTags()` 自动提取 YAML Frontmatter 与正文 `#标签`；`BookshelfTab.ets` 新增文件夹与 `#标签` 横向过滤条、行内新建分组与右滑移入分组操作。
- **Obsidian `[[双链]]` 与反向链接**：`reader.js` 支持解析 `[[文档名]]` / `[[文档|别名]]` / `[[文档#标题]]` 并跨文档跳转；`StorageService.ets` 新增 `findDocByWikiTarget` 与 `findBacklinks`，目录半模态新增「双链」分页展示反向链接。
- **数据层升级兼容**：`StorageService.ets` 升级 `SCHEMA_VERSION = 3`，新增 `KEY_BOOKMARKS` / `KEY_ANNOTATIONS` / `KEY_FOLDERS` 并纳入磁盘快照与 `BackupService.ets` 整库 `.zip` 备份恢复。
- **验证**：`node --check reader.js` 通过；`make lint` 零缺陷；`make build` 成功（`16.73s`，峰值 RSS `671.4 MiB`）；`make sign` 成功，签名包 **`5,467,143` B (`5.3 MB`)**（较 `v1.5.0` 增量 `+213.8 KB`）；`hdc list targets` 当前 `[Empty]`，待连接真机原地覆盖验收。

### `v1.5.0` (`versionCode: 1000009`) — 统一全量书架、WebDAV 双向同步、多 Git 平台、网页剪藏与整库备份
- **统一全量书架**：`BookshelfTab.ets` 默认视图由「仅本地」升级为 **「全部」（混合展示本地 + 内置 + GitHub/Gitee/GitLab/Gitea + WebDAV 全部同步资料）**，保留 `本地 / 云端 / 最近 / 收藏` 筛选芯片，卡片展示来源名称与「待同步」标记，左滑删除仅作用于本地文档。
- **WebDAV 双向同步（`@kit.RemoteCommunicationKit`）**：新建 `WebDavSyncService.ets` 与 `WebDavFormSheet.ets`；零外部依赖支持 `PROPFIND / HEAD / GET / PUT`（兼容坚果云 / Alist / NAS / Nextcloud）、测试连接、递归索引（深度 5 层 / 400 份）、ETag 增量拉取、本地修改 `PUT` 回推（带远端冲突副本保护）及 `AssetStoreKit` 加密托管密码。
- **多 Git 平台同步**：扩展 `GitHubSyncService.ets`、`RepoFormSheet.ets`、`GitHubTab.ets` 与 `RepoDetailPage.ets`（Tab 2 升级为「云端同步」），支持 **GitHub / Gitee / GitLab / Gitea**（自动识别 URL 平台、自建实例地址、复用 `RepoDetailPage` 同时浏览 Git 与 WebDAV 目录）。
- **网页文章剪藏为离线 `.md`**：新建 `WebClipperService.ets`，从书架 `+` 菜单输入 URL 自动抓取 `<title>` 与正文主体转为含来源 Frontmatter 的离线 Markdown。
- **整库一键备份与恢复（`.zip`）**：新建 `BackupService.ets`，接入 `SettingsTab.ets`，打包/还原本地文档与全部配置快照（严格剔除任何明文 Token / 密码）。
- **数据层前向兼容**：`StorageService.ets` 升级 `SCHEMA_VERSION = 2`，新增 `KEY_WEBDAV`、`webdav/` 目录与磁盘备份字段，保留全部历史本地文档与仓库键位。
- **验证**：`make lint` 零缺陷；`make build` 成功（`12.24s`，峰值 RSS `622.2 MiB`）；`make sign` 成功，签名包 **`5,248,237` B (`5.1 MB`)**（较 `v1.4.0` 增量 `+274.4 KB`）；`hdc list targets` 当前 `[Empty]`，待连接真机后通过 `make run`（`hdc install -r`）原地覆盖验收。

### `v1.4.0` (`versionCode: 1000008`) — 多格式技术阅读全能包
- **统一格式模型与工具单源**：在 `Models.ets` 新增 `DocFileFormat`、`RepoIndexMode`、`PdfBookmarkItem` 及向后兼容可选字段 `fileFormat?` / `indexMode?`；新建 `FileFormatUtil.ets` 统一维护后缀识别、仓库索引过滤、38 种语言高亮映射、标题提取、格式图标/角标与系统分享 UTD 映射。
- **独立 SVG 矢量图阅读**：`reader.js` / `reader.css` 新增 `DOMParser` 安全清洗（剥离脚本 / `on*` / 外链）、双指无损缩放（`0.2x~12x`）、单指平移、双击复位、4 种画布底色（透明棋盘格 / 纯白 / 深灰 / 纯黑）、XML 源码高亮复制及离屏 Canvas 导出/分享高清 PNG（单边上限 `3072px`）。
- **原生 PDF 阅读 (`@kit.PDFKit`)**：新建 `PdfReaderPage.ets`（严格限定 `@since 5.0.0(12)` 兼容接口），支持加密 PDF 密码解锁、书签目录与滑块/页码跳页（独立节点拆绑 `bindSheet`）、文内关键词搜索跳转、适应宽度/整页、单/双页、连续滚动、横竖屏与常亮、底部悬浮页码胶囊、系统分享与另存。
- **代码 / JSON / TXT / CSV / HTML 离线渲染**：
  - 代码/配置/JSON：复用 `highlight.min.js`，独立行号栏、自动换行、代码大纲跳转；合法 `.json` 支持「原源码 / 格式化 / 可折叠树」切换。
  - 纯文本/日志：支持「长文排版 / 等宽行号」、章节识别与离线 TTS 朗读。
  - CSV/TSV 表格：RFC-4180 解析、冻结表头、横向滚动、点击列头智能排序、实时行筛选及每批 `500` 行按需加载。
  - 离线 HTML：禁用脚本安全清洗，支持「阅读排版 / 保留原样式」、本地相对配图、目录/统计与离线 TTS 朗读。
- **全链路打通**：`ImportService.ets` 新增 `importSupportedFiles()`（5 组 `DocumentViewPicker` 筛选器），ZIP 整包默认全格式索引，`importExternalUri` 支持按 MIME 补后缀且不对 PDF 读文本；`StorageService.ets` 全文检索跳过 PDF 正文扫描、`saveLocalDocText` 禁止覆写 PDF；`GitHubSyncService.ets` / `RepoFormSheet.ets` 支持 `indexMode`（默认「文档与图纸」，可选「含源代码与配置」）；`ExportService.ets` 扩展通用原文件分享/另存与 PNG 导出；书架与仓库详情页补齐格式角标、图标与多格式筛选条；`module.json5` 新增 PDF / SVG / HTML / CSV / TSV / XML / JSON / source-code 的 `FileOpen` 与 `viewData/sendData` 技能。
- **验证**：`make lint` 零缺陷；`make build` 成功（`11.65s`，峰值 RSS `615.7 MiB`）；`make sign` 成功，签名包 **`4,967,215` B (`4.8 MB`)**（较 `v1.3.0` 增量 `+268.0 KB`，含 Debug `sourceMaps.map` `+59.2 KB`）；`hdc install -r` 原地覆盖安装成功，`bm dump` 确认 `1000008 / 1.4.0` 及全部新 `FileOpen` 技能已注册。

### `v1.3.0` (`versionCode: 1000007`) — 陀螺仪自动旋转与横竖屏排版适配
- **三档屏幕旋转模式（默认「陀螺仪自动」）**：新增 `OrientationModeSetting`（`'sensor' | 'system' | 'portrait'`），`module.json5` 配置 `"orientation": "auto_rotation"`；支持在「设置页 -> 屏幕旋转模式」与「阅读页 -> 排版 -> 屏幕旋转」双入口切换（分别映射 `AUTO_ROTATION` / `AUTO_ROTATION_UNSPECIFIED` / `PORTRAIT`）。
- **横屏挖孔避让与阅读排版**：`EntryAbility.ets` 监听 `TYPE_CUTOUT` 左右安全区与 `windowSizeChange`；`reader.css` / `reader.js` 限宽居中版心（`740px` + 动态左右安全区）、横屏图片限高 `78vh`，并在旋转重排后自动恢复阅读滚动比例。
- **全局响应式适配**：主列表 `760 vp`、设置 `720 vp`、表单 `680 vp` 居中限宽；横屏半模态切换 `SheetSize.LARGE` 并支持滚动；书架横屏合并搜索与操作按钮为紧凑单行；悬浮朗读条居中限宽 `460 vp`。
- **验证**：`make lint` 零缺陷；`make build` 成功（`12.78s`，峰值 RSS `631.1 MiB`）；`make sign` 成功，签名包 `4,692,786` B（`4.5 MB`）。

### `v1.2.1` (`versionCode: 1000006`) — 离线朗读音量通道修复与上架准备
- **修复离线朗读不受音量键控制**：将 `TtsService.ets` 的 `soundChannel` 从 `3`（`STREAM_USAGE_VOICE_ASSISTANT`）改为 **`1`**（`STREAM_USAGE_MUSIC`），`volume` 设为 `1`，使朗读直接跟随手机侧边媒体音量键调节。
- **Release 上架发布脚手架**：补充 `build-release` / `build-app` / `gen-release-csr` / `sign-release` 脚本及 `release/v1.2.1/` 清单、素材、隐私政策与校验文件，并初始化 Git 仓库。
- **验证**：`make lint` 零缺陷；`make build` 成功（`9.22s`，峰值 RSS `599.7 MiB`）；真机 `hdc install -r` 安装并拉起成功，`bm dump` 确认 `1000006 / 1.2.1`，`hilog` 确认设备 `.md` UTD 为 `general.markdown`。

### `v1.2.0` (`versionCode: 1000005`) — 顶栏配色修复、新建文档与离线朗读
- **修复浅色模式左上角标题发白**：将 `Index.ets` / `RepoDetailPage.ets` 的 `IMMERSIVE_GRADIENT_BLUR` 调整为 `GRADIENT_BLUR`，并在所有导航页显式绑定 `originalStyle` / `scrollEffectStyle` 语义前景色（`$r('sys.color.font_primary')` / `$r('sys.color.icon_primary')`）。
- **补齐文件管理「用其他应用打开 `.md`」**：`module.json5` 新增 `linkFeature: "FileOpen"`，覆盖 `general.markdown` / `general.plain-text` / `general.text` / `text/markdown` / `text/plain`；`EntryAbility.ets` 兼容 `want.uri` 与 `ability.params.stream`。
- **新建本地 `.md` 与快捷语法栏**：书架顶部新增「新建 .md」按钮与 `+` 菜单首项入口（空白 / 待办 / 技术模板）；编辑态增加横向语法插入栏（`H1`/`H2`/加粗/斜体/代码/代码块/待办/引用/表格/分割线/日期）。
- **系统离线语音朗读**：新建 `TtsService.ets` 封装 `@kit.CoreSpeechKit`（基于 API `4.1.0(11)` `speak`/`stop` 分段控制，支持暂停/续播、上下句、`0.75x~2.0x` 倍速与底部悬浮毛玻璃播放条）。
- **验证**：`make lint` 零缺陷；`make build` 成功（`13.20s`，峰值 RSS `629.0 MiB`）；真机 `hdc install -r` 成功，`bm dump` 确认 `1000005 / 1.2.0`。

### `v1.1.0` (`versionCode: 1000004`) — 目录修复与轻量化功能拓展
- **修复右上角「目录」按钮闪退无响应**：定位同节点链式绑定两个 `.bindSheet()` 导致状态覆盖冲销，拆绑至独立 `Stack`（目录）与 `Column`（排版）节点并做互斥开关；改用排版后 DOM 提取纯净标题并新增 `crGetTocState()`；修复目录 `ForEach` Key；编辑态以 `Visibility.None` 保活 `Web`。
- **跨文档全文检索**：扫描全部本地与 GitHub 文档生成摘要卡片，点击直达阅读页并自动高亮定位。
- **阅读体验套件**：字数/字符数/阅读时长统计、当前章节高亮、保持屏幕常亮开关、滚动 `>= 10%` 悬浮 `XX% ↑` 回顶按钮。
- **Markdown 进阶渲染**：扩展 YAML Frontmatter 卡片、GitHub Alerts（`NOTE`/`TIP`/`IMPORTANT`/`WARNING`/`CAUTION`）、XSS 安全 `<details>/<summary>` 折叠块、脚注 `[^1]` 与 `@media print`。
- **离线导出 PDF & 系统分享**：新建 `ExportService.ets` 接入 `WebviewController.createPdf`、`DocumentViewPicker.save` 与 `@kit.ShareKit`。
- **外部 `.md` 直接打开 & 图标去重瘦身**：配置 `viewData` 外部打开能力；移除重复 `entry/.../media/startIcon.png`（净减 `~299 KB`，签名包从 `4.6 MB` 降至 `4.4 MB`）。
- **验证**：`make lint` 零缺陷；`make build` 成功（`12.57s`，峰值 RSS `627.7 MiB`）；真机 `hdc install -r` 安装并拉起成功。

### `v1.0.3` (`versionCode: 1000003`) — 正式更名为「MD云阅读」
- 将 `AppScope` 与 `entry` 的 `string.json`、`SettingsTab.ets`、`index.html`、`StorageService.ets` 中用户可见名称统一由 `CloudRead` 改为 **MD云阅读**。
- 严格保留 `bundleName: "com.ztt.CloudRead"` 与全部沙箱/首选项键位不变，确保签名与升级数据无损。

### `v1.0.2` (`versionCode: 1000002`) — 应用图标与冷启动闪屏规范化
- 生成 `1024×1024` 8-bit RGB 全出血无外框鸿蒙青蓝渐变主图标（`assets/cloudread_icon_1024.png` 与 `app_icon.png`）。
- 生成 `192×192` RGBA 4× 超采样超椭圆冷启动闪屏图标 `start_window_icon.png`（符合 `<= 256×256` 规范）。
- **验证**：`make lint` 零缺陷；`make build` 成功（`9.59s`，峰值 RSS `586.8 MiB`）；真机 `hdc install -r` 安装并拉起成功。

### `v1.0.1` (`versionCode: 1000001`) — 沉浸式安全区、悬浮毛玻璃胶囊与升级保数据加固
- **顶部状态栏避让与渐变模糊**：联动 `setWindowSystemBarProperties` 与浅/深色切换；`titleBar` 启用 `avoidLayoutSafeArea: true`（阅读页加 `enableComponentSafeArea: true`）及渐变模糊。
- **底部原生悬浮毛玻璃胶囊**：`compatibleSdkVersion` 升级至 **`6.1.0(23)`**；`HdsTabs` 开启 `barOverlap(true)`、`barBackgroundBlurStyle(BlurStyle.COMPONENT_THICK)`、`barFloatingStyle`（`IMMERSIVE` + `EXQUISITE`）并绑定三个 Tab 的 `Scroller`；列表末尾补齐胶囊避让留白。
- **升级数据无损保留**：`StorageService.ets` 引入 `schema_version = 1`、磁盘备份镜像 `cloudread_index_backup.json` 与 `normalizeDoc`/`normalizeRepo`/`normalizeSettings` 前向兼容补全，防止覆盖升级或新增字段导致配置丢失。
- **验证**：`make lint` 零缺陷；`make build` 成功（`12.89s`，峰值 RSS `623.2 MiB`）；真机 `hdc install -r` 安装并拉起成功。

### `v1.0.0` (`versionCode: 1000000`) — 4GB 内存开发环境与 M1 首个可用版
- **开发环境**：完成 4GB RAM Linux CLI 工具链（CLT `26.0.1.450`、低内存 `hvigor-config.json5`、`env.sh`、`build.sh`、`sign.sh`、`deploy.sh`、`Makefile`、USB udev 与离线调试签名闭环）。
- **M1 核心功能**：搭建 HarmonyOS Stage + `@kit.UIDesignKit` 三 Tab 主框架（书架 / GitHub / 设置）；集成离线 ArkWeb Markdown 引擎（`markdown-it`、`highlight.js`、`KaTeX`、`Mermaid`、文内搜索、图片缩放与相对路径资源拦截）；支持本地 `.md` 与 `.zip` 文档包导入、轻量本地修订、GitHub 公开/私有仓库同步（`AssetStoreKit` PAT 加密托管、国内镜像前缀、分支/子目录、ETag/SHA 增量检测）及浅色/深色/护眼纸感主题。
