# MD云阅读

基于 **HarmonyOS** 打造的多格式离线文档阅读与轻量知识管理工具，支持 Markdown、SVG、PDF、代码、表格与离线网页阅读，以及多平台 Git / WebDAV 云端同步。

| 项目信息 | 当前值 |
| :--- | :--- |
| 应用名称 | MD云阅读 |
| 应用包名 | `com.ztt.CloudRead` |
| 当前版本 | **`v1.12.8` (`versionCode: 1000037`)** |
| 适用设备 | HarmonyOS 手机 / 平板（浅/深色自适应，横竖屏、陀螺仪旋转与大屏分栏） |
| 安装包体 | 调试签名约 **`6.39 MB`**（`6,699,049` B）；正式 Release（`v1.12.8`）`.hap` **`5.01 MB`**（`5,258,382` B）、`.app` **`2.35 MB`**（`2,468,147` B） |

---

## 一、核心功能概览

| 模块 | 能力说明 |
| :--- | :--- |
| **多格式离线阅读** | 支持 **Markdown**（GFM 表格、任务清单、代码高亮、KaTeX 公式、Mermaid 图表、YAML Frontmatter、GitHub Alerts、`<details>` 折叠、脚注）、**独立 SVG 矢量图**（安全清洗、双指无损缩放 `0.2x~12x`、拖动/双击复位、4 种画布底色、XML 源码高亮）、**原生 PDF**（加密解锁、书签目录、滑块/页码跳页、搜索跳转、单/双页与连续滚动）、**代码 / JSON / XML / YAML**（38 种语言高亮、行号、换行、代码大纲、JSON 格式化与折叠树）、**TXT / LOG**（长文排版 / 等宽行号切换、章节识别）、**CSV / TSV**（冻结表头、智能排序、实时筛选、每批 500 行分页）、**离线 HTML**（禁用脚本安全清洗、阅读排版 / 原样式切换、相对路径本地配图） |
| **极简书架与本地创作** | 顶部双图标直达 **新建 `.md`** 与 **导入/剪藏**；精简 2 排布局（搜索 + 圆形安全粘贴按钮、常驻一级筛选 `全部 / 本地 / 云端 / 最近 / 收藏` + 可折叠 **格式 / 分组 / `#标签`** 筛选面板）；支持多格式导入、含配图 `.zip` 整包解压、自定义分组长按重命名/删除与新建自动移入、标题无匹配自动展示正文全文命中；轻量编辑支持**光标处插入与选区包裹**（不跳回文档开头）、横屏 50/50 实时分屏预览与相册插图 |
| **云端双向同步** | 支持 **GitHub / Gitee / GitLab / Gitea**（PAT 加密托管、镜像加速、自动识别默认分支、增量同步、索引范围切换）与 **WebDAV 网盘**（坚果云 / Alist / NAS / Nextcloud，支持双向回推与冲突副本保护）；同步资料在书架按文件夹卡片聚合展示 |
| **知识库与批注** | 阅读顶栏 **一键添加/取消书签**（Markdown / TXT / HTML / PDF 全覆盖，自动按当前章节命名）、4 色划线高亮（置于系统选区菜单下方避让）与上下文锚定批注、一键汇总导出读书笔记 `.md`、YAML Frontmatter / `#标签` 聚合、Obsidian `[[双链]]` 与反向链接面板 |
| **离线语音与后台播控** | 支持 Markdown / TXT / HTML 分段离线朗读、上下句 / 暂停 / 续播、`0.75x~2.0x` 倍速，跟随手机媒体音量键调节，接入锁屏 / 通知栏播控与后台持续播放 |
| **个性化与隐私安全** | **6 套高对比度应用主题色**（鸿蒙蓝 / 翡翠绿 / 湖光青 / 琥珀橙 / 丁香紫 / 绯红玫，浅/深色自动适配）、浅/深色、暖纸感、豆沙护眼绿与 OLED 纯黑主题、**多语言国际化（跟随系统 + 简中 / 繁中 / English / 日本語 / 한국어 / العربية RTL / Deutsch / Italiano / Français）**、自定义本地字体（`.ttf/.otf/.woff2`）、Mermaid / 宽表全屏双指缩放、沉浸式阅读模式、三档陀螺仪自动旋转、全页面边界弹性回弹动效、**指纹/人脸/密码应用隐私锁**、合规智能剪贴板识别（Git 仓库 / 网页剪藏 / 笔记）与 **桌面服务卡片** |
| **导出、剪藏与备份** | 离线导出 A4 PDF / SVG 高清 PNG / 原文件与系统分享、网页 URL 剪藏为离线 `.md`、整库 `.zip` 一键备份/恢复（自动剔除私有凭据与重置隐私锁）、系统云/本地备份扩展（`BackupExtensionAbility`）、跨应用 UDMF 拖拽导入、碰一碰分享（Knock Share）、跨设备接续阅读（`continuable`）、文件管理多格式直开 |

---

## 二、支持格式与快捷操作

- **支持格式**：`.md`、`.markdown`、`.svg`、`.pdf`、`.txt`、`.log`、`.csv`、`.tsv`、`.html`、`.htm`、`.json`、`.xml`、`.yaml`、`.yml` 及主流源代码文件，另支持 `.zip` 整包导入。
- **高频快捷操作**：
  - **一键书签**：阅读 Markdown / PDF 时直接点击右上角 **书签图标** 添加，再次点击取消（自动以当前章节/页码命名）。
  - **书架文档长按**：长按任意文档或全文检索命中卡片可 **直接编辑 / 移至分组 / 分享原文件 / 移除文档**；左右滑动可快速移分组或删除。
  - **云同步目录与文件长按**：书架长按云同步文件夹卡片可 **立即同步 / 平铺查看全部文档 / 标记已读 / 移除同步源**；进入目录后，长按**子目录**可 **平铺查看 / 批量收藏或取消 / 批量移至分组 / 复制目录路径**；长按**云端文档**可 **另存为本地可编辑副本（Git）/ 直接编辑（WebDAV）/ 收藏 / 移至分组 / 分享原文件 / 复制路径**。
  - **云同步页与阅读器长按**：长按云同步 Tab 的仓库/网盘卡片可 **立即同步 / 编辑配置 / 复制地址 / 标记已读 / 移除**；阅读器长按右下角 **`XX% ↑`** 可 **跳至末尾 / 切换书签 / 切换沉浸模式**，长按目录/书签/批注条目可 **快速加书签 / 编辑 / 复制 / 删除**；PDF 长按悬浮页码胶囊可 **跳首页 / 跳末页 / 切换页码书签**。
  - **分组长按管理**：在「筛选」面板长按任意分组胶囊可 **重命名 / 删除（保留文档）**；移至分组时支持直接 **「+ 新建分组并移入」**。
  - **新建文档回车直建**：新建 `.md` 弹窗输入标题后按键盘回车直接创建并进入编辑。
  - **智能搜索回退**：书架默认按标题搜索，标题无匹配时自动展示正文全文命中结果。
  - **轻量编辑工具栏**：点击 **加粗 / 斜体 / 代码 / 代码块 / 标题 / 待办 / 引用 / 表格 / 分割线 / 插图 / 日期** 直接在光标处插入或包裹选中文字，光标自动落在标记中间且保持当前滚动位置。
  - **Mermaid / SVG / 宽表缩放**：点击右上角 **全屏缩放** 进入独立画布，支持双指无损缩放、单指平移与双击复位。
  - **桌面卡片**：添加 `2×2` 或 `2×4` 服务卡片到桌面，一键打开最近阅读 Top 3 或直达新建 `.md`。

---

## 三、版本更新日志（Changelog）

> 倒序排列：最新更新位于顶部。

### `v1.12.8` (`versionCode: 1000037`) — 修复 Markdown `CRCODE_0` 占位符泄漏并发布正式签名包
- **代码段占位符隔离与还原修复（`app/entry/src/main/resources/rawfile/reader/reader.js`）**：
  - 根因为 `protectCodeSegments()` 两遍扫描中，第二遍行内反引号正则会跨越第一遍围栏代码占位符（`\u0000CRCODE_0\u0000`）并嵌套吞入，而 `restoreCodeSegments()` 仅执行单次替换，残留 `\u0000CRCODE_0\u0000` 经 `markdown-it` 变为 `CRCODE_0` 显示在正文中；
  - 新增按 CommonMark 精确反引号长度匹配的线性扫描器 `protectInlineCode()`，围栏正则支持 CRLF 与 0–3 空格缩进且保留前导换行；行内扫描按占位符与空行切分隔离，杜绝吞入围栏块或跨段落匹配；占位符改为无 NUL 字符且防文档碰撞的 `@@CRCODE_...@@`，`restoreCodeSegments()` 兼容旧数组签名并最多 4 轮还原。
  - 同步更新 `preprocessDetails`、`preprocessFootnotes`、`renderMathInMarkdown` 与 `renderMarkdownBody` 4 处调用。
- **回归测试与版本同步（`tests/run_tests.mjs` / `app.json5` / `BackupService.ets` / `SettingsTab.ets`）**：
  - 新增 `protectInlineCode / protectCodeSegments / restoreCodeSegments` 联合 `markdown-it` 回归用例（覆盖真机复现文本、围栏前后单/双反引号、未闭合反引号跨空行不吞正文、CRLF、空围栏、字面量 `@@CRCODE_0@@` 碰撞及代码保护），并新增禁 `\u0000CRCODE_` 静态断言；版本递增至 `v1.12.8 (1000037)`。
- **验证与正式发版产物（`release/v1.12.8/`）**：
  - `node --check reader.js` 通过；`make test`：`ALL TESTS PASSED (i18n=675 keys x 8 locales)`；`make lint`：零缺陷（`No defects found in your code.`）；
  - `make build-app && make sign-release`：双项 AGC `verify-app` 校验通过：
    - `MDCloudRead-1.12.8-release-signed.hap`：**`5,258,382` B (`5.01 MB`)**，SHA-256 `52372720ac87cb2d625648438045740015c2c0568cf9cfa47ae1845d3c29ee14`
    - `MDCloudRead-1.12.8-release-signed.app`：**`2,468,147` B (`2.35 MB`)**，SHA-256 `ee6bb53e7f3d7ba091a2540fb2cd4fa54e947d5942a33074775813b70a08c2b2`
  - `make build && make sign`：`BUILD SUCCESSFUL in 11 s 183 ms`（总耗时 `0:13.59`，峰值 RSS `710.2 MiB`），调试签名包 **`6,699,049` B (`6.39 MB`)**；
  - **真机实测（`8AZUT26815010264`，`1320×2232`，`make run` 原地覆盖）**：`bm dump` 确认 `1000037 / 1.12.8`；实拍《欢迎使用 MD云阅读》确认用户编辑过的 `[!NOTE]` 围栏代码块正常渲染为 `TEXT · 6 行`（零 `CRCODE_0`、零乱码占位符），`hilog` 零 `FATAL/CPP_CRASH/JSERROR`。

### `v1.12.7` (`versionCode: 1000036`) — 修复语言弹层闪退、排版弹层遮挡与收藏菜单文案
- **设置页语言选择弹层闪退修复（`SettingsTab.ets`）**：根因为外层 `Column` 链式挂载了两个 `.bindSheet()`（`showLangSheet` 被 `showPrivacySheet` 覆盖）；将 `showLangSheet` 迁移至内层 `List` 节点（每节点仅保留一个 `bindSheet`），并在两侧点击时互斥关闭另一弹层。
- **阅读器排版弹层滚动与底部安全留白修复（`ReaderPage.ets`）**：`showStyleSheet` 统一使用 `SheetSize.LARGE`，外层 `Scroll()` 补充 `.height('100%').align(Alignment.Top)`，内容底部留白改为 `Math.max(48, this.bottomAvoidVp + 32)`，确保底部「左右边距」滑块完整可见且可调节。
- **右上角菜单动态收藏文案（`ReaderPage.ets` / `PdfReaderPage.ets`）**：菜单项 label 绑定为 `L(this.doc?.isFavorite ? '取消收藏' : '收藏', this.appLang)`（复用已有 8 语种 `'取消收藏'` 词条）。
- **回归护栏与版本同步（`tests/run_tests.mjs` / `app.json5` / `BackupService.ets` / `SettingsTab.ets`）**：新增 `SettingsTab` 禁链式双 `bindSheet`、`ReaderPage` 排版弹层 `SheetSize.LARGE` 及 Markdown/PDF 收藏文案绑定静态断言；版本递增至 `v1.12.7 (1000036)`。
- **验证与真机实测（`8AZUT26815010264`，`1320×2232`，`make run` 原地覆盖）**：
  - `make test`：`ALL TESTS PASSED (i18n=675 keys x 8 locales)`；
  - `make lint`：零缺陷（`No defects found in your code.`）；
  - `make build && make sign`：`BUILD SUCCESSFUL in 21 s 482 ms`（总耗时 `0:23.71`，峰值 RSS `716.2 MiB`），签名调试包 **`6,699,052` B (`6.39 MB`)**；
  - 真机验证：`bm dump` 确认 `1000036 / 1.12.7`；「应用语言」弹层稳定展开并完整展示全部 10 项；打开《欢迎使用 MD云阅读》实测右上角菜单 `取消收藏 → 收藏 → 取消收藏` 双向实时切换；「排版」弹层可平滑滚至底部，「左右边距」滑块位于 `[90,1890][1230,2010]` 留白充足；`hilog` 零 `FATAL/CPP_CRASH/JSERROR`。

### `v1.12.6` (`versionCode: 1000035`) — 修复底部悬浮毛玻璃胶囊右偏
- **HDS 悬浮底栏居中修复（`Index.ets`）**：根因为 `v1.11.0` 新增的 `.barWidth('100%')` 与手机/中屏 `.barFloatingStyle({ barWidth: ... })` 冲突导致胶囊向右偏移并裁切；拆出 `@Builder renderTabContents()`，仅在 `lg` 竖排分栏下应用 `.vertical(true).barWidth(76)`，手机/`md` 分支省略 `.barWidth()` 与 `.vertical()` 并保留 `index: this.currentTab` 保持切屏页签一致。
- **版本同步（`app.json5` / `BackupService.ets` / `SettingsTab.ets`）**：递增至 `v1.12.6 (1000035)`。
- **验证与真机实测（`8AZUT26815010264`，`1320×2232`，`make run` 原地覆盖）**：
  - `make test`：`ALL TESTS PASSED (i18n=675 keys x 8 locales)`；
  - `make lint`：零缺陷（`No defects found in your code.`）；
  - `make build && make sign`：`BUILD SUCCESSFUL in 14 s 164 ms`（总耗时 `0:16.56`，峰值 RSS `722.8 MiB`），签名调试包 **`6,699,371` B (`6.39 MB`)**；
  - 真机验证：`bm dump` 确认 `1000035 / 1.12.6`；`uitest dumpLayout` 确认 `TabBar` 恢复严格居中（`[180,1962][1140,2130]`，左右对称 `180 px`），三页截图均呈现完整毛玻璃悬浮胶囊；同时 `midsummer16/MDCloudRead` 完成真实 GitHub zipball 自动同步（`66 → 106 份文档 / 7 个子目录`），实测打通 `inspectZipCentralDirectory()` → `zlib.getOriginalSize()` → `decompressFile()` → `validateExtractedDirQuotaAsync()` → `commitRepoDirSwap()` 端到端链路。

### `v1.12.5` (`versionCode: 1000034`) — 审查闭环、完整事务、Bug 修复与全仓 Ponytail 精简
- **P1 备份与配置完整事务闭环（`BackupTransactionUtil.ts` / `BackupService.ets` / `StorageService.ets`）**：
  - `commitFileOpsWithRollback()` 改为返回结构化 `CommitOutcome`（`ok / rollbackComplete / failedRollbackPaths / errorMessage`），不再吞掉回滚失败；`BackupService` 仅在提交成功或完整回滚后清理 `rollbackDir`，回滚异常时保留旧文件副本并提示路径；
  - 新增 `applyAtomicPrefsWrites()`（先快照全部待写键、顺序写入并 `flushSync()`、任一步失败逆序还原/删除并 `flushSync()`），重构 `StorageService.importBackupSnapshot()` 为内存合并 + 原子提交 + 单次刷新备份快照（同时修复智能合并模式漏刷快照）；
  - 消除 `BackupService` 导入回退中的无上限 `copyFileStream()`，统一复用有界 `copyUriWithLimitSync()`；`ImportService` 在 TaskPool 失败时仅对 `<= 2 MB` 文件允许同步兜底。
- **P1/P2 同步缓存事务、Gitee 配额与 ZIP 中央目录预检（`GitHubSyncService.ets` / `WebDavSyncService.ets` / `ImportService.ets` / `BackupTransactionUtil.ts`）**：
  - 新增 `inspectZipCentralDirectory()`，在 `zlib.decompressFile()` 前逐条目核验文件数、目录深度、单文件大小、总大小与非法路径（ZIP64 回退 `zlib.getOriginalSize()` + 解压后配额双检）；
  - 抽离 `GitHubSyncService.commitRepoDirSwap()` 覆盖“目录切换 → 扫描索引 → 文档替换 → 元数据保存”全链路，统一用于常规 Git ZIP 与 Gitee API-tree 路径（失败回滚旧目录、`DocItem` 与元数据，不再先删旧缓存）；
  - Gitee 下载路径补齐深度过滤、单文件实际字节复核、200 MB 累计字节上限与解压目录后检；`scanAndPrunePackageDir()` 改为传参 `maxFiles` 并用 `continue` 保证超量后仍剪枝非法文件；
  - 修复 `WebDavSyncService.syncWebDav()` 在远端文件/目录被删除或重命名时静默丢弃 `localModified` 未推送修改的问题，并补充推送失败数量提示。
- **全仓 Bug 修复（`ReaderPage.ets` / `BookshelfTab.ets` / `Index.ets` / `reader.js` / `reader.css` / `ImportService.ets` / `WebClipperService.ets` / `StorageService.ets`）**：
  - 修复编辑态点击顶栏「编辑」图标静默丢失未保存修改（统一走 `exitEditModeWithConfirm()`）；
  - 修复跨设备接续 `pendingOpenRatio` 被 `this.doc.scrollProgress` 覆盖及双链跳转漏调 `syncActiveDocState()`；
  - 修复桌面小组件 `+ 新建` 绕过隐私锁弹窗（`BookshelfTab` 校验 `isAppLocked`，解锁后由 `Index.triggerUnlock()` 补触发）；
  - 修复 `[[#Heading]]` 同文档双链点击失效、标题 slug 不匹配与 `crSetLang` 丢失批注高亮；补齐 OLED 纯黑主题缺失的 12 处深色 CSS 覆盖；修复仅配置 WebDAV 时顶栏「全部同步」误报无 Git 仓；
  - 修复 `importSupportedFiles()` 漏提取 `#标签`、同毫秒 `Date.now()` ID/目录碰撞（改用 `nextUniqueId()`）与 `WebClipperService` URL 解析缺陷；排版滑块改为松手/点击时落盘，消除拖动帧卡顿；补齐 `ReaderPage`/`PdfReaderPage` `disposed` 异步守卫。
- **Ponytail 安全精简（`app/` 净减 `275` 行，`+1227 / -1502`；删除 25 个无用多语言键）**：
  - 清理死代码与透传封装（`getHighlightLanguage`、`importExternalUri`、`importMarkdownFiles`、`shareMarkdownFile`、`getFilesDir`、`extractMarkdownTitle`、`getCurrentLang`、`isMarkdownFileName`、不可达 Gitee 下载分支、冷启动 UTD 探测循环及 4 组只写不读 `AppStorage` / `@StorageProp`）；
  - 合并重复逻辑：`ThemeHelper.ets` 统一 `buildHdsTitleBarStyle()`、`registerKnockShare()`、`syncActiveDocState()`、`syncAllCloudSources()`、`confirmRemoveCloudSource()`；`StorageService` 统一 `ensureParentDir()`、`writeBinaryFile()`、`replaceSourceDocs()`、`mergeById()`；`ExportService` 统一 `showShareRecord()` 与 TaskPool 复制；`reader.js` 抽离 `highlightCodeText()`（避免多行代码块重复高亮 2 次）与 `bindPanZoomGestures()`；`WebDavFormSheet` 抽离 `confirmPlainHttpIfNeeded()`。
- **回归测试、多语言与版本同步（`tests/run_tests.mjs` / `i18n/*.json` / `app.json5`）**：
  - 补齐回滚自身失败保留副本、多键 Preferences 注入失败回滚、合成 ZIP Central Directory 全分支预检、`toHeadingSlug` 与 `[[#Heading]]` 测试，以及原子偏好/Git 事务/Gitee 预算/WebDAV 防丢/隐私锁静态护栏；修复 `stripFunctionSignatures()` 处理箭头函数 `>`；
  - 8 份 `rawfile/i18n/*.json` 新增 6 词条并清理 25 个确认废弃词条（各 **`675`** 键，占位符校验通过）；版本递增至 `v1.12.5 (1000034)`。
- **验证**：
  - `make test`：`ALL TESTS PASSED (i18n=675 keys x 8 locales)`；
  - `make lint`：退出码 `0`，零缺陷（`No defects found in your code.`）；
  - `make build && make sign`：`BUILD SUCCESSFUL in 25 s 6 ms`（总耗时 `0:27.26`，峰值 RSS **`609.9 MiB`**，较 `v1.12.4` 降 `139.7 MiB`），签名调试包 **`6,693,291` B (`6.38 MB`)**（较 `v1.12.4` 减少 `44,011` B）；
  - **真机实测（`8AZUT26815010264`，`1320×2232`，`make run` 原地覆盖 `1.12.0 → 1.12.5`）**：
    - `bm dump` 确认 `versionCode: 1000034 / versionName: "1.12.5"`、`continuable: true` 与 `CloudReadBackupExtension` 注册生效；原有 `midsummer16/MDCloudRead`（66 份文档 / 4 个子目录）与《欢迎使用 MD云阅读》（`7.7 KB`，`已读 77%`）完整保留；
    - 通过：云端同步（API 403 回退直连 zipball 超时后旧 66 份文档无损保留并展示异常提示）、`RepoDetailPage`（HDS 标题栏与目录树）、新建 `QA_1125` → 未保存改动点顶栏「编辑」弹出 **「放弃未保存的修改？」** 确认框 → 保存预览（Frontmatter / `[!NOTE]` / 代码块 / 任务清单）、切换 **OLED纯黑** 对比度（`#5c9eff` Alert + `#000000` 纯黑底）、字号滑块（`17 → 21 px`）与恢复 `暖纸感`、长按删除 `QA_1125`（设置页回核 `67 篇 / 1 仓`、`6.19 MB`）、版本号 `1.12.5` 与 **「隐私声明」**（含 `ztt@njust.edu.cn`）；`hilog` 零 `FATAL/CPP_CRASH/JSERROR` 与安全初始化报错；
    - 待修视觉项：截图发现底部 `HdsTabs` 悬浮毛玻璃胶囊向右偏移（仅包住右侧「设置」，源自 `v1.11.0` 新增的 `.barWidth('100%')` 与 `.barFloatingStyle` 冲突）；另因直连 GitHub 超时未实测远端 zipball `inspectZipCentralDirectory` / `zlib.getOriginalSize` 端到端解压路径。

### `v1.12.4` (`versionCode: 1000033`) — 事务式备份恢复、统一归档预检、WebDAV 导出提醒与异步拖放
- **P1-1 事务式备份恢复与全量资源校验（`BackupTransactionUtil.ts` / `BackupService.ets`）**：
  - 新增零依赖纯 TS 模块 `BackupTransactionUtil.ts`（统一归档配额预设、`checkZipPreExtractSize()`、阶段校验 `verifyStagedRestoreOps()` 与带回滚日志的 `commitFileOpsWithRollback()`）；
  - 备份清单升级至 `schemaVersion: 4`，将 `local_docs/` 全部文件（含内嵌图片）与 `fonts/` 全部纳入 `entrySizes` / `entryChecksums`（SHA-256），并保留 `fileSizes` / `fileChecksums` 向下兼容 v1–v3 旧备份；
  - 恢复改为两阶段：先在临时 `extractDir` 内完成全部待写入文件的存在性、大小与摘要校验（正式目录零改动），校验通过后通过同分区 `renameSync` 事务日志提交；任一文件移动或 Preferences 提交失败均按逆序全量回滚旧文件并清理新增文件。
- **P1-2 解压前预检与 GitHub 统一配额（`ImportService.ets` / `GitHubSyncService.ets` / `BackupService.ets`）**：
  - 在本地文档 ZIP、整库备份 ZIP 与 GitHub 仓库 ZIP 三条解压路径统一接入 `validateZipBeforeExtractAsync()`（调用 API 12+ `zlib.getOriginalSize()` 预检声明解压大小）与解压后 `validateExtractedDirQuotaAsync()` 双重防护；
  - GitHub 仓库使用专属宽松配额（`50 MB` ZIP / `200 MB` 解压 / `10000` 文件 / `20` 层 / `50 MB` 单文件，剪枝后仍限 `1000` 篇可索引文档），并在切入 `repoRoot` 前备份旧缓存，失败自动还原。
- **P1-3 & P2-1 WebDAV 导出提醒与对称容量契约（`BackupService.ets` / `SettingsTab.ets`）**：
  - 导出整库备份前检测 `sourceType === 'webdav' && localModified === true` 文档；若存在未推送修改，弹窗告知数量与风险并要求用户确认后才继续导出；
  - 整库备份导出与导入对称对齐大容量配额（ZIP `<= 200 MB` / 解压 `<= 400 MB` / 文件数 `<= 2000` / 深度 `<= 10` / 单文件 `<= 30 MB`），导出端压缩前校验目录配额、压缩后校验 ZIP 体积，保存成功 Toast 显示实际包体大小。
- **P2-2 书架 UDMF 文件拖放异步化（`BookshelfTab.ets`）**：
  - `handleDropEvent()` 收集 `UniformDataType.FILE` URI 后立即返回 `true` 结束拖拽手势，文件复制改由 `importDroppedUrisAsync()` 逐个调用异步 `ImportService.importExternalUriAsync()`（TaskPool），避免大文件阻塞 UI 线程。
- **回归测试、多语言与版本同步（`tests/run_tests.mjs` / `i18n/*.json` / `app.json5`）**：
  - 升级 `loadTsModule()` 支持 `async function`、函数类型参数与导出常量；新增真实临时目录事务校验/I/O 中断回滚/Preferences 异常回滚测试、配额预检测试以及三条归档路径/WebDAV 提醒/异步拖放静态护栏；
  - 8 份 `rawfile/i18n/*.json` 同步补齐 12 个词条（各 **`694`** 键，占位符校验通过）；版本递增至 `v1.12.4 (1000033)`。
- **验证**：
  - `make test`：`ALL TESTS PASSED (i18n=694 keys x 8 locales)`；
  - `make lint`：零缺陷（`No defects found in your code.`）；
  - `make build && make sign`：`BUILD SUCCESSFUL in 22 s 84 ms`（总耗时 `0:24.39`，峰值 RSS `749.6 MiB`），签名调试包 **`6,737,302` B (`6.43 MB`)**；
  - 真机状态：执行时 `hdc list targets` 为 `[Empty]`，未连接设备，待连机后运行 `make run` 原地覆盖验收。

### `v1.12.3` (`versionCode: 1000032`) — 审查批次 C：HTML 白名单加固、桥接校验、自动化回归测试与 CI
- **P2-6 HTML 严格白名单与桥接隔离（`reader.js` / `ReaderPage.ets`）**：
  - 将 `sanitizeHtmlDocument()` 重构为标签与属性严格白名单（`ALLOWED_HTML_TAGS` / `ALLOWED_HTML_ATTRS` / `DROP_HTML_SUBTREE_TAGS`），自动剥离 `srcset` / `xlink:href` / `poster` / `background` / `ping` / `srcdoc` 与危险 DOM-clobbering `id`；
  - HTML 内嵌 `<svg>` 直接复用 `sanitizeSvgElementTree()`；离线 HTML 默认剥离远程 `http(s)://` / `//` `src`（仅保留本地 `cloudread.local/pkg/` 与安全位图 `data:image/`），并用 `scopeHtmlCss()` 将保留样式限定至 `.html-sandbox-body`；
  - 加固 `CloudReadBridge` 回调参数校验（`copyCode <= 512 KB`、`openImage` 仅限 `cloudread.local/pkg/` 或安全位图 `data:`、`openExternalUrl` 仅限 `http(s) <= 2048`、`openRelativeDoc` 拒 `..`/绝对路径），并在 `handleInterceptAsset()` 中对离线 HTML 的外链请求返回 `403`。
- **P3-3 仓库自动化回归测试与 CI（`tests/run_tests.mjs` / `Makefile` / `.github/workflows/test.yml`）**：沉淀零 SDK 依赖的 Node 回归测试套件（覆盖 `SecurityUtil`、WebDAV 重定向/降级拦截、`ClipboardUtil`、`reader.js` HTML 白名单/SVG/CSS 清洗、ArkWeb 初始化顺序与 manifest 护栏、以及 8 份 `i18n/*.json` 全量键与占位符一致性）；新增 `make test` 与 GitHub Actions CI。
- **多语言与版本同步**：8 份 `rawfile/i18n/*.json` 同步至 **`682`** 键；版本递增至 `v1.12.3 (1000032)`。
- **验证与正式发版产物（`release/v1.12.3/`）**：
  - `make test`：`ALL TESTS PASSED (i18n=682 keys x 8 locales)`；
  - `make lint`：零缺陷（`No defects found in your code.`）；
  - `make build-app && make sign-release`：双项 AGC `verify-app` 校验通过：
    - `MDCloudRead-1.12.3-release-signed.hap`：**`5,263,277` B (`5.02 MB`)**，SHA-256 `3b985599d0fa003ab234fce4294bb7cc1b70ec793feed04e3139f3d335ddd710`
    - `MDCloudRead-1.12.3-release-signed.app`：**`2,465,115` B (`2.35 MB`)**，SHA-256 `753e9f560b754b7f21875c891d89524661cbbdff51cae0b97b27339431eafac2`
  - `make build && make sign`：调试包 **`6,686,147` B (`6.38 MB`)**（`15.5s`，总耗时 `0:17.89`，峰值 RSS `668.5 MiB`）；
  - 真机状态：执行时 `hdc list targets` 为 `[Empty]`，未连接设备，待连机后运行 `make run` 原地覆盖验收。

### `v1.12.2` (`versionCode: 1000031`) — 审查批次 B：归档配额、备份 SHA-256 校验、完整覆盖语义与大文件防溢出
- **P2-1 统一归档配额与迭代遍历（`BackgroundTasks.ets` / `ImportService.ets` / `BackupService.ets`）**：限制压缩包 `<= 50 MB`、解压总字节 `<= 200 MB`、文件数 `<= 1000`、目录深度 `<= 10`、单文件 `<= 30 MB`、`manifest.json <= 5 MB`、`schemaVersion`（`1..10` 整数）与条目数组 `<= 5000`；`scanAndPrunePackageDir()` 改为迭代栈遍历，超限自动清理临时目录并明确报错。
- **P2-3 & P3-2 备份完整性与完整覆盖语义（`BackupService.ets` / `BackgroundTasks.ets` / `StorageService.ets`）**：新增 `copyDirConcurrent()` 返回失败相对路径清单，导出/恢复任一文件复制失败即显式中止报错；导出为每份文档写入长度与 SHA-256（`hash.hash`），恢复时逐项核验；`importBackupSnapshot()` 在「覆盖恢复」时同步覆盖同 ID 的 `repos / webdavs / bookmarks / annotations / folders`（仍保持 `appLockEnabled = false` 且不接触私有凭据），并同步更新确认弹窗文案。
- **P2-2 异步导入与大文件防 OOM（`ImportService.ets` / `EntryAbility.ets` / `StorageService.ets`）**：文件/ZIP/字体/插图复制统一走 TaskPool `copyUriWithLimitConcurrent()`（超限立即删残文件）；`handleIncomingWant()` 改调 `importExternalUriAsync()` 不再阻塞 Ability 生命周期；`readFileTextSmart()` 默认上限 `10 MB`，超限仅读取前 10 MB 并插入截断提示。
- **多语言与版本同步**：8 份 `rawfile/i18n/*.json` 同步补齐 21 个词条（各 **`681`** 键，占位符校验通过）；版本递增至 `v1.12.2 (1000031)`。
- **验证**：`make lint` 零缺陷（`No defects found in your code.`）；`make build` 成功（`22.8s`，总耗时 `0:24.83`，峰值 RSS `710.9 MiB`）；`make sign` 成功，签名包 **`6,679,672` B (`6.37 MB`)**。

### `v1.12.1` (`versionCode: 1000030`) — 审查批次 A：ArkWeb 安全顺序、WebDAV 重定向、接续格式、UDMF 重试与多窗口 Knock Share
- **P1-1 ArkWeb 高级安全模式前移（`EntryAbility.ets`）**：在 `onCreate()` 中将 `deviceInfo.apiAvailable('26.0.0')` → `enableAdvancedSecurityMode()` 移至 `initializeWebEngine()` **之前**，补充 `disableMathML: true` 并记录可观测状态 `webSecurityModeEnabled`（保留 `disableJITCompilation: false` 以兼容离线公式/流程图引擎）。
- **P1-2 WebDAV 明文 HTTP 风险确认与逐跳重定向校验（`WebDavFormSheet.ets` / `WebDavSyncService.ets`）**：连接或保存 `http://` WebDAV 前弹出明文 Basic Auth 风险确认弹窗；`rcpFetch()` 改为 `autoRedirect: false` 并复用 `SecurityUtil` 逐跳处理（最多 5 跳、拒绝 HTTPS→HTTP 降级、跨源剥离 `authorization` / `cookie`）。
- **P2-4 跨设备接续保留原文件名与格式（`StorageService.ets` / `EntryAbility.ets` / `Index.ets`）**：`createLocalDoc()` 新增可选 `rawFileName` / `explicitFormat` 参数；`handleContinuationParams()` 透传原文件名与格式，对端缺失 PDF 或大文件时弹出 Toast 提示而非静默失败。
- **P2-5 UDMF 拖放延迟重试与结果回传（`ThemeHelper.ets` / `BookshelfTab.ets` / `ReaderPage.ets`）**：抽离共享 `extractDropRecordsWithRetry()`（500ms × 3 次），并在成功/失败时显式调用 `event.setResult(DragResult.DRAG_SUCCESSFUL / DRAG_FAILED)`。
- **P3-1 平板多窗口 Knock Share 窗口绑定（`EntryAbility.ets` / `ReaderPage.ets` / `PdfReaderPage.ets`）**：保存 `mainWindowId` 并按 `{ windowId }` 重载注册/注销 `harmonyShare` 监听。
- **多语言与版本同步**：8 份 `rawfile/i18n/*.json` 同步补齐 8 个词条（各 **`660`** 键，占位符校验通过）；版本递增至 `v1.12.1 (1000030)`。
- **验证**：`make lint` 零缺陷（`No defects found in your code.`）；`make build` 成功（`25.6s`，总耗时 `0:27.89`，峰值 RSS `697.4 MiB`）；`make sign` 成功，签名包 **`6,610,382` B (`6.30 MB`)**。

### `v1.12.0` (`versionCode: 1000029`) — 跨应用拖拽、碰一碰分享、跨设备接续、系统备份扩展与正式发版
- **跨应用 UDMF 拖拽（`BookshelfTab.ets` / `ReaderPage.ets`）**：书架支持跨应用拖入文件（`FILE` 导入并直开）、超链接（`HYPERLINK` 自动识别 Git 仓或网页剪藏）与纯文本（`PLAIN_TEXT` 自动识别链接或新建本地 `.md` 笔记）；阅读器编辑区支持直接拖入纯文本并按当前光标位置插入。
- **碰一碰分享（`ReaderPage.ets` / `PdfReaderPage.ets`）**：接入 `harmonyShare.on('knockShare')` 与 `systemShare.SharedData`（按扩展名解析 UTD，PDF 使用 `com.adobe.pdf`）；无文档或文件不可读时调用 `reject(NO_CONTENT_ERROR)`，退出页面自动注销监听。
- **跨设备接续阅读（`module.json5` / `EntryAbility.ets` / `ReaderPage.ets` / `PdfReaderPage.ets`）**：开启 `continuable: true`，实时镜像当前文档元数据与阅读进度至 `AppStorage`；`onContinue()` 回传 `continueDocId / continueTitle / continueRatio` 并为 `<= 512 KB` 非 PDF 文档附带 `continueInlineText`；对端通过 `onWindowStageRestore()` + `handleContinuationParams()` 恢复打开并精确跳转至 `pendingOpenRatio`。
- **系统云/本地备份扩展（`CloudReadBackupExtension.ets` / `backup_config.json` / `module.json5` / 10 份 `string.json`）**：新增 `BackupExtensionAbility`，包含 `files/` 与 `preferences/`（排除 `files/tmp/`）；`onBackup()` 同步刷写索引快照（`AssetStoreKit` 凭据天然隔离），`onRestore()` 自动回补索引并重置 `appLockEnabled = false` 防止换机锁死；全部 10 份 `element/string.json` 补齐 `BackupExtension_desc`。
- **欢迎文档与多语言同步**：同步《欢迎使用 MD云阅读》示例代码版本至 `1.12.0`（保留 `WELCOME_DOC_VERSION = 3`）；8 份 `rawfile/i18n/*.json` 补齐 5 个词条（各 **`652`** 键，占位符校验通过）；版本递增至 `v1.12.0 (1000029)`。
- **验证与正式发版产物（`release/v1.12.0/`）**：
  - `test_tier_b.mjs` (`ALL TESTS PASSED`) + `test_v197.mjs` (`V197 TESTS PASSED`)；
  - `make lint` 零缺陷（`No defects found in your code.`）；
  - `make build && make sign`：调试包 **`6,586,880` B (`6.28 MB`)**（最终复编译 `10.4s`，总耗时 `0:12.71`，峰值 RSS `697.4 MiB`）；
  - `make build-app && make sign-release`：通过双项 AGC `verify-app` 签名校验：
    - `MDCloudRead-1.12.0-release-signed.hap`：**`5,211,896` B (`4.97 MB`)**，SHA-256 `78b66b63163f73ef2f2e799397614d93b787da361fc48251efd03a3b8668b177`
    - `MDCloudRead-1.12.0-release-signed.app`：**`2,443,888` B (`2.33 MB`)**，SHA-256 `1fe78b2e1e323865e00377246c9815a8d31120d2ad9d97d2c339193bbb0758a7`
  - **真机实测（`8AZUT26815010264`，`make run` 原地覆盖）**：`bm dump` 确认 `1000029 / 1.12.0`、`continuable: true` 与 `CloudReadBackupExtension` 注册生效；原有 `midsummer16/MDCloudRead`（66 份文档 / 4 个子目录）完整保留；《欢迎使用 MD云阅读》自动升级至 v3（`7.7 KB`，保留 `已读 77%`）；设置页异步 TaskPool 实测显示 **`67 篇 / 1 仓`、`6.19 MB`** 与 **「隐私声明」** 入口；无首启隐私弹窗，`hilog` 零 `FATAL/CPP_CRASH/JSERROR`。

### `v1.11.0` (`versionCode: 1000028`) — TaskPool 并发卸载、异步首选项、LazyForEach 复用与平板自适应
- **重 I/O 并发卸载（`BackgroundTasks.ets` / `StorageService.ets` / `BackupService.ets` / `SettingsTab.ets` / `BookshelfTab.ets`）**：新增 `@Concurrent` 任务 `computeDirsSizeConcurrent()`（迭代栈统计目录占用）、`scanFullTextConcurrent()`（全文检索与 UTF-8/GB18030 解码）与 `copyFileStreamConcurrent()`（64KB 分块拷贝）；书架全文搜索与自动回退改为异步（带 `searchReqSeq` 防竞态），设置页容量异步统计，备份导出/恢复优先走 TaskPool。
- **高频首选项异步落盘（`StorageService.ets` / `EntryAbility.ets`）**：将 20 处非启动阶段 `prefs.flushSync()` 切换为异步 `flush()`，仅在初始化/回补/欢迎文档种子及 `onBackground()` 调用 `flushSyncNow()` 同步落盘。
- **懒加载与组件复用（`ListDataSource.ets` / `BookshelfTab.ets` / `RepoDetailPage.ets`）**：新增泛型 `ListDataSource<T>`（API 26.0.1+ 传 `onDataReloaded(false)`）；迁移书架文档列表与仓库详情平铺/目录列表至 `LazyForEach` + `.cachedCount(6)`，并拆出 `@Reusable` 复用卡片（`BookshelfDocRow` / `RepoDocRow` / `RepoDirRow` + 静态 `reuseId`）。
- **平板 / 折叠屏自适应布局（`EntryAbility.ets` / `Index.ets` / `module.json5`）**：监听 `windowStatusChange` 并维护 `widthBp`（`sm / md / lg`）；`lg` 大屏自动切换 `HdsNavigation` 为 `NavigationMode.Auto`（`navBarWidth: 380`）与左侧竖排 `HdsTabs` 导航栏；`deviceTypes` 扩展至 `["phone", "tablet"]`。
- **多语言与版本同步**：8 份 `rawfile/i18n/*.json` 同步至 **`647`** 键；版本递增至 `v1.11.0 (1000028)`。
- **验证**：`make lint` 零缺陷（`No defects found in your code.`）；`make build` 成功（`12.5s`，总耗时 `0:14.83`，峰值 RSS `714.1 MiB`）；`make sign` 成功，签名包 **`6,546,951` B (`6.24 MB`)**。

### `v1.10.1` (`versionCode: 1000027`) — HarmonyOS 7 / API 26.0.0–26.0.1 渐进增强
- **智能非 UTF-8 编码探测（`StorageService.ets` / `ImportService.ets`）**：新增 `readFileTextSmart()`，先严格 UTF-8 解码，失败时在 API 26.0.0+ 调用 `i18n.Unicode.detectEncoding()`（置信度 >= 50）自动识别编码，依次回退 `gb18030` 与容错 UTF-8，接入正文读取、全文搜索、反向链接与导入标题提取。
- **原生朗读暂停/续播与倍速播控（`TtsService.ets` / `TtsSessionManager.ets`）**：API 26.0.1+ 启用 `engine.pause()` / `engine.resume()` 无缝续读（旧系统自动回退停播重播）；API 26.0.0+ 调用 `AVSession.setSupportedPlaySpeeds([0.75, 1.0, 1.25, 1.5, 2.0])` 并监听 `setSpeed` 系统播控回调。
- **ArkWeb 高级安全模式（`EntryAbility.ets`）**：API 26.0.0+ 启动时调用 `enableAdvancedSecurityMode()`，禁用 WebAssembly / WebGL / PDFViewer / ServiceWorker / 非代理 UDP（保留 JIT 以确保 KaTeX/Mermaid 流畅渲染）。
- **协同设备解锁（`AppLockService.ets`）**：API 26.0.0+ 将 `userAuth.UserAuthType.COMPANION_DEVICE` 纳入可用认证候选。
- **兼容护栏与多语言**：全部 API 26 调用均置于独立字面量 `if (deviceInfo.apiAvailable('26.0.x'))` + `try/catch` 中；8 份 `rawfile/i18n/*.json` 同步至 **`646`** 键。
- **验证**：`make lint` 零缺陷（`No defects found in your code.`）；`make build` 成功（`21.7s`，总耗时 `0:24.10`，峰值 RSS `741.9 MiB`）；`make sign` 成功，签名包 **`6,473,299` B (`6.17 MB`)**。

### `v1.10.0` (`versionCode: 1000026`) — HarmonyOS 5/6/7 合规收口、分层图标、欢迎文档 v3 与无障碍适配
- **应用市场合规与隐私声明（`EntryAbility.ets` / `SettingsTab.ets` / `docs/PRIVACY_POLICY.md`）**：按已上架 AGC 托管规范，**不添加**自定义首启隐私弹窗；移除未使用的 `refreshClipboardFlag()`；在「设置 → 隐私与安全」新增只读 **「隐私声明」** 弹层（含联系邮箱 `ztt@njust.edu.cn`），新增根目录 `docs/PRIVACY_POLICY.md` 并替换历史版本占位邮箱。
- **全面欢迎文档与编辑测试沙箱（`StorageService.ets`）**：`WELCOME_DOC_VERSION` 升级至 `3`，重写《欢迎使用 MD云阅读》覆盖 YAML Frontmatter、5 类 GitHub Alerts、行内排版、宽表格、TS/JSON 代码高亮、KaTeX 行内/块级公式、Mermaid 流程图与时序图、`<details>` 折叠、双链、脚注及文末 **「编辑测试沙箱」**；支持从 v1 / v2 自动平滑升级。
- **分层图标、深色闪屏与系统配置（`app.json5` / `module.json5` / `layered_image.json` / `configuration.json`）**：将 `app_icon.png` 无损拆分为 `icon_background.png` + `icon_foreground.png` 并配置 `layered_image.json`（删除旧单图）；新增 `dark/element/color.json` 深色冷启动闪屏（`#000000`）；新增 `configuration.json`（`followSystem` / `fontSizeMaxScale: 1.75`）；清理 `module.json5` 重复 `viewData`/`FileOpen` 技能项（保留 18 条 `viewData` 含 `general.text`，拆出独立 `sendData`）。
- **核心体验、安全与无障碍（`EntryAbility.ets` / `AppLockService.ets` / `WidgetCard.ets` / `ReaderPage.ets` / `BookshelfTab.ets` / `GitHubTab.ets` / `RepoDetailPage.ets` / `PdfReaderPage.ets` / `ThemeHelper.ets`）**：启动预加载 `webview.WebviewController.initializeWebEngine()` 并设置 `KeyboardAvoidMode.RESIZE`；`AppLockService` 改用 `cryptoFramework.createRandom()` 生成安全随机 `challenge`；桌面卡片支持 `2×2` 紧凑模式（最多 2 条）与深浅色语义强调色；`ReaderPage` 新增 `.onBackPressed()` 逐层关闭全屏预览 / 批注弹层 / 搜索栏；全应用纯图标按钮补齐 `.accessibilityText(...)` 与 `44–48vp` 触控热区（搜索框与 `PasteButton` 升至 `44vp`）；紧凑标签与底栏文字加 `.maxFontScale(1.3)`；弹窗取消按钮改用 `$r('sys.color.font_secondary')`，剪贴板改用 `setDataSync()`。
- **多语言与版本同步**：8 份 `rawfile/i18n/*.json` 同步补齐 23 个词条（各 **`645`** 键，占位符校验通过）；版本递增至 `v1.10.0 (1000026)`。
- **验证**：`test_tier_b.mjs` + `test_v197.mjs` 全部通过；`make lint` 零缺陷（`No defects found in your code.`）；`make build` 成功（`20.6s`，总耗时 `0:22.94`，峰值 RSS `731.5 MiB`）；`make sign` 成功，签名包 **`6,451,322` B (`6.15 MB`)**。

### `v1.9.7` (`versionCode: 1000025`) — 档位 C 第一组 7 项修复与真机全链路验收
- **多选导入逐项容错（A7，`ImportService.ets` / `Index.ets`）**：新增 `lastImportFailedCount`，循环内逐项 `try/catch` 并在失败时清理残留目录，按成功/失败数弹出精确提示，避免单个 URI 失效连带丢弃已导入文档。
- **备份快照逐键独立回补（A5，`StorageService.ets`）**：`restoreFromBackupIfNeeded()` 改为逐键检查 `docs / repos / webdav / bookmarks / annotations / folders / settings` 是否缺失，仅在单个键丢失时从 `cloudread_index_backup.json` 回补（不复活用户主动清空的 `'[]'` 键）。
- **全文检索与自动回退套用当前筛选（A8，`BookshelfTab.ets`）**：抽离纯函数 `matchesShelfFilters()`（避免循环内读 `@State`），对显式全文搜索与标题无命中回退结果统一应用一级筛选 / 格式 / 分组 / 标签过滤。
- **清除搜索高亮保留嵌套批注（A15，`reader.js`）**：`clearSearchHighlights()` 改用 `DocumentFragment` 迁回 `mark.childNodes` 再 `normalize()`，避免抹平嵌套的 `<mark class="cr-hl">` 用户高亮与点击监听。
- **目录章节书签精确位置与去重（A12，`reader.js` / `ReaderPage.ets`）**：新增 `window.crGetHeadingRatio(headingId)` 获取真实钳制比例；`findNearbyBookmark()` 优先按 `headingId` 精确匹配；长按目录添加书签前检查同 `headingId` 是否已存在（提示「该章节已存在书签」）。
- **TTS 会话与引擎启停防竞态（A21，`TtsSessionManager.ets` / `TtsService.ets`）**：为 `AVSession` 与后台音频任务增加 `opGen` 世代锁并在中途被取消时立即销毁/停用；`startParagraphs()` 与 `resume()` 在 `await ensureEngine()` 前后校验 `speakToken` 并先 `stop()` 在播请求，消除双声道播报与会话泄漏。
- **规范文档对齐（A22，`AGENTS.md`）**：同步修正 README 更新日志章节号指引（「五」→「三」）。
- **多语言与版本同步**：8 份 `rawfile/i18n/*.json` 补齐 3 个词条（各 **`622`** 键，占位符校验通过）；版本递增至 `v1.9.7 (1000025)`，同步更新 `BackupService.ets` 与 `SettingsTab.ets`。
- **验证**：Node 自检（`test_tier_b.mjs` + `test_v197.mjs`）均输出 `ALL TESTS PASSED` / `V197 TESTS PASSED`；`make lint` 零缺陷（`No defects found in your code.`）；`make build` 成功（`19.9s`，总耗时 `0:22.29`，峰值 RSS `750.0 MiB`）；`make sign` 成功，签名包 **`6,412,368` B (`6.12 MB`)**；真机 `8AZUT26815010264` 原地覆盖安装成功（`bm dump` 确认 `1000025 / 1.9.7`，原有 2 个 Git 仓与欢迎文档完整保留）；实测通过设置版本号 `1.9.7`、新建 `QA_197` 进入编辑、放弃未保存修改确认弹窗（`#14`）、保存并预览（`A16`）、长按 TOC 添加书签与重复去重（`A12`，单条卡片含标题+摘要各 1 处 `QA_197`）、搜索防抖与 `收藏` 筛选防泄露（`A8`）、长按删除确认弹窗（`#13`）及清理临时文档，`hilog` 零 `FATAL/CPP_CRASH/JSERROR`。

### `v1.9.6` (`versionCode: 1000024`) — 档位 B 安全加固、数据防丢、隐私锁联动与性能调优
- **新增纯 TS 安全与标识工具（`SecurityUtil.ts`）**：
  - UTF-8 稳定双哈希 `computeStablePathHash()` 与 `buildRemoteDocId()`，彻底消除中文/标点路径（如 `笔记一.md` 与 `笔记二.md`）文档 ID 碰撞（`ImportService.ets` / `WebDavSyncService.ets`）；并在 `replaceRepoDocs()` / `replaceWebDavDocs()` 中为旧版唯一 ID 自动迁移既有书签与批注；
  - 新增 `isSafeEntityId()` / `sanitizeEntityId()` / `normalizeSafeRelPath()`（允许文件名含双点如 `report..final.md`，拒绝 `..` 段与绝对路径）、`isSameOrigin()` / `isHttpsDowngrade()` / `resolveRedirectUrl()` / `resolveSameOriginWebDavHref()`（保留局域网 `http://` NAS/Alist/Gitea）、`redactUrlSecrets()` 与单调递增 `nextUniqueId()`。
- **同步与网络防丢/防泄露（`WebDavSyncService.ets` / `GitHubSyncService.ets` / `WebClipperService.ets` / `RepoFormSheet.ets` / `WebDavFormSheet.ets`）**：
  - WebDAV `<d:href>` 严格同源校验；PROPFIND 要求 `207` 且包含有效 `multistatus`/`response` 防止异常 `200` 页清空索引；为 `rcp` 会话配置 `connectMs/transferMs/inactivityMs` 超时防锁死（网页剪藏亦限制仅 `http(s)` 并加超时）；
  - WebDAV 推送前校验仅忽略 `405/501`，PUT 附带 `If-Match`，`412`/ETag 冲突副本入库本地书架且保留原扩展名；单文件下载失败与 400 文件截断时保留旧版/未覆盖索引并提示；
  - GitHub/Gitee/GitLab/Gitea：重定向解析相对 `Location`、拦截 HTTPS→HTTP 降级、跨源剥离 `authorization`/`private-token`/`x-auth-token`/`cookie`；日志与 `formatSyncError()` 统一脱敏 `access_token` 与认证头；Gitee `tree` 缺失直接保留缓存，`truncated: true` 不冻结 `lastCommitSha`；校验 `subPath` 与仓库 ID 防路径穿越；`304`/同 SHA 短路增加本地缓存存在性检查；编辑仓库/网盘重读最新状态防覆盖后台 SHA，变更源参数时清缓存。
- **数据安全、删除确认与编辑保护（`BackupService.ets` / `StorageService.ets` / `BookshelfTab.ets` / `GitHubTab.ets` / `ReaderPage.ets` / `RepoDetailPage.ets` / `ThemeHelper.ets`）**：
  - `ThemeHelper.ets` 新增 `chooseDialogOption()` / `confirmActionDialog()`（保留 `showActionMenuList` 元组分支适配 ArkTS 严格类型）；
  - 整库 `.zip` 备份恢复先解析 `manifest.json` 并弹出「取消 / 智能合并（保留较新本地文档与当前设置）/ 覆盖恢复」确认，同时修复 `report..final.md` 被误跳过问题，合并重复拷贝函数 `copyFileStream()`；
  - 移除仓库、网盘、同步源与本地文档（长按菜单与左滑）全部增加二次确认；删文档/同步源时级联清理孤儿书签与批注；
  - 修复 `replaceRepoDocs()` / `replaceWebDavDocs()` 覆盖云文档自定义 `folderId` 的回归；
  - 阅读器编辑态拦截双链/相对链接跳转防覆盖另一篇文档，拦截导出读书笔记；退出页面自动保存未提交草稿，点「取消」有改动时弹窗确认；「保存并预览」先清 `previewTimer` 并同步 `editInitText`；`另存为本地可编辑副本` 增加可读性检查；书架取消新建分组时清 `pendingAssignDocId`。
- **阅读器清洗、隐私锁与性能调优（`reader.js` / `EntryAbility.ets` / `Index.ets` / `SettingsTab.ets` / `PdfReaderPage.ets` / `I18n.ets`）**：
  - SVG 清洗禁用 `animate`/`animateTransform`/`animateMotion`/`set`/`foreignObject`/`handler`/`discard`，移除 URL 前剔除控制字符并禁止 `data:image/svg+xml`；新增 `sanitizeCssText()` 解码 CSS 转义并过滤 `@import` / 外链 `url(...)` / `expression()`（不添加会破坏离线引擎的 `script-src 'none'`）；
  - 开启应用隐私锁时桌面卡片隐藏文档标题并提示解锁，锁定时 `onForeground` 暂缓自动同步与待打开文档跳转，解锁后自动补齐；
  - 阅读滚动进度与磁盘快照/全库 `dataRevision` 广播解耦（退出阅读时统一刷新），书架搜索加 300ms 防抖，`SettingsTab.mirrorDraft` 仅在进入时初始化，`PdfReaderPage` 增加 `disposed` 守卫，`ForEach` key 补齐 `name`/`branch`/`title` 等字段，精简 `I18n.ets` 重复语言名映射。
- **多语言与版本同步**：8 份 `rawfile/i18n/*.json` 同步补齐 37 个词条（各 **`619`** 键，占位符校验通过）；版本递增至 `v1.9.6 (1000024)`，同步更新 `BackupService.ets` 与 `SettingsTab.ets`。
- **验证**：Node 单元自检（`SecurityUtil` + `reader.js` 清洗 + `index.html` 核验）打印 `ALL TESTS PASSED`；`make lint` 零缺陷（`No defects found in your code.`）；`make build` 成功（`23.3s`，总耗时 `0:25.61`，峰值 RSS `759.7 MiB`）；`make sign` 成功，签名包 **`6,394,714` B (`6.10 MB`)**；当前未连接真机（`hdc list targets` 为 `[Empty]`），待连接设备后执行 `make run` 原地覆盖验收。

### `v1.9.5` (`versionCode: 1000023`) — 全场景长按交互体系（云同步目录/子目录/文档 + 全应用拓展）
- **抽离复用工具与批量持久化（`Models.ets` / `ThemeHelper.ets` / `StorageService.ets`）**：
  - `RepoNavParam` 新增 `initialViewMode?: 'tree' | 'flat'`；
  - `ThemeHelper.ets` 新增统一 `showActionMenuList()` 与 `copyTextToClipboard()`，消除各页面重复菜单封装；
  - `StorageService.ets` 新增单次写盘批量接口 `setDocsFavorite()` 与 `assignDocsFolder()`。
- **书架云同步目录与全文检索长按（`BookshelfTab.ets`）**：
  - 长按云同步文件夹卡片弹出 **立即同步 / 平铺查看全部文档 / 标记已读 / 移除同步源**；
  - 长按全文检索命中卡片复用 `openDocActionMenu()`。
- **云目录页子目录与文档长按（`RepoDetailPage.ets`）**：
  - **云端文档**（目录树与平铺/搜索视图全覆盖）：长按支持 **直接编辑（WebDAV）/ 另存为本地可编辑副本（Git，自动打开编辑）/ 收藏切换 / 移至分组 / 分享原文件 / 复制路径**；
  - **子目录**：长按支持 **平铺查看此目录文档 / 收藏或取消收藏此目录全部文档 / 全部移至分组 / 复制目录路径**。
- **举一反三拓展全应用长按交互（`GitHubTab.ets` / `ReaderPage.ets` / `PdfReaderPage.ets`）**：
  - **云同步 Tab**：长按 Git 仓库 / WebDAV 卡片支持 **立即同步 / 编辑配置 / 复制仓库或服务器地址 / 标记已读 / 移除**；
  - **Markdown 阅读器**：长按悬浮进度胶囊 `XX% ↑` 支持 **跳至文档末尾 / 添加或取消书签 / 切换沉浸阅读**；长按目录标题可 **在此章节添加书签（精准锚点跳转）/ 复制标题**；长按书签可 **复制摘要 / 删除**；长按批注可 **编辑批注与颜色 / 复制摘录与批注 / 删除高亮**；
  - **PDF 阅读器**：长按悬浮页码胶囊支持 **跳至首页 / 跳至末页 / 添加或取消当前页书签**。
- **多语言与版本同步**：8 份 `rawfile/i18n/*.json` 补齐 40 个新增词条（各 `582` 键，占位符校验通过）；版本递增至 `v1.9.5 (1000023)`，同步更新 `BackupService.ets` 与 `SettingsTab.ets`。
- **验证**：`make lint` 零缺陷（`No defects found in your code.`）；`make build` 成功（`23.8s`，总耗时 `0:26.20`，峰值 RSS `759.8 MiB`）；`make sign` 成功，签名包 **`6,294,086` B (`6.00 MB`)**；真机 `8AZUT26815010264` 原地覆盖安装成功（`bm dump` 确认 `1000023 / 1.9.5`），`hilog` 零崩溃（实时交互验收时因手机正处于导出备份 `选择路径` 系统弹窗中，未强行打断当前操作）。

### `v1.9.4` (`versionCode: 1000022`) — 一键书签、去冗余操作、修复编辑光标跳转与精简 README
- **修复轻量编辑跳回开头与只能文末追加（`EditorUtil.ts` / `ReaderPage.ets`）**：
  - 根因：`TextArea({ text: this.editText })` 绑定 `@State` 后每次拼接字符串都会重置滚动位置并把光标丢回开头，且 `insertMdSnippet` 只在文末追加；
  - 将 `TextArea` 改为初始化一次（`editInitText`）+ `TextAreaController` 增量操作（`deleteText` / `addText` / `caretPosition` / `scrollToVisible`），工具栏按钮加 `.focusable(false)` 保持键盘与焦点不丢失；
  - 新增纯函数 `computeMdInsertEdit()` 支持光标处插入、选区包裹、空选区成对标记居中落点（如 `**|**`）与块级语法自动补换行（7 项 Node 断言自检通过）。
- **阅读顶栏一键添加/取消书签（`ReaderPage.ets` / `PdfReaderPage.ets`）**：
  - 在 Markdown / TXT / HTML / PDF 阅读页右上角紧挨「目录」新增直接可见的书签按钮（空心/实心双态），1 步添加或取消当前位置/页码书签，自动按当前章节标题或页码命名。
- **消除书架多步冗余操作（`BookshelfTab.ets`）**：
  - 文档卡片支持长按快捷菜单：**直接编辑 / 移至分组 / 分享原文件 / 移除文档**；
  - 移至分组支持 **「+ 新建分组并移入」** 并在创建后自动归类；
  - 按标题搜索无匹配时自动回退展示正文全文命中；新建文档标题支持键盘回车直建。
- **精简 `README.md`**：移除开发环境、目录结构、CLI 命令等开发向内容，仅保留应用介绍、核心功能、快捷操作与完整版本更新日志。
- **多语言与版本同步**：8 份 `rawfile/i18n/*.json` 补齐 14 个新增词条（各 `542` 键，占位符校验通过）；版本递增至 `v1.9.4 (1000022)`，同步更新 `BackupService.ets` 与 `SettingsTab.ets`。
- **验证**：`EditorUtil` 7 项自检通过；修复 2 条 CodeLinter 循环内读 `@State` 警告后 `make lint` 零缺陷；低内存编译成功（`16.0s`，峰值 RSS `732.2 MiB`），签名包 **`6,215,425` B (`5.93 MB`)**；真机 `8AZUT26815010264` 原地覆盖安装成功（`1000022 / 1.9.4`）；实测确认：书架卡片长按菜单完整可用、阅读页右上角书签按钮 1 步添加（实心图标 + `已添加书签`）/ 取消（`已取消当前位置书签`）、新建文档回车直达编辑、文中光标处点「加粗」精确生成 `FIRST_****SECOND` 且键盘不收起、继续键入精确落在标记内生成 `FIRST_**HI**SECOND`，临时文档已通过长按菜单清理，`hilog` 零崩溃。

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
