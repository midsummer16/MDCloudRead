# HarmonyOS 5/6 (4GB RAM + Linux) 轻量级开发环境

本工作区面向 **Ubuntu 24.04 (`x86_64`) + 4GB 物理内存 + 无 KVM 虚拟化** 机器定制，采用 **Command Line Tools for Linux + 低内存 Hvigor 构建 + Antigravity IDE 轻量化 ArkTS 插件 + 真机 HDC（USB / Wi-Fi）直连** 方案，无需安装笨重的模拟器和额外 IDE 即可完成原生 HarmonyOS 5/6（Stage 模型 + ArkTS）应用开发、编译、离线签名与真机调试。

---

## 一、快速上手

### 1. 准备官方 Command Line Tools for Linux
华为官网下载需登录实名华为开发者账号，无法免登录直链下载：
1. 浏览器访问 [华为开发者联盟下载中心 - Command Line Tools](https://developer.huawei.com/consumer/cn/download/command-line-tools-for-hmos)
2. 下载最新 **Command Line Tools for Linux (`x86_64`)**（如 `commandline-tools-linux-x64-26.x.x.zip` / `5.x.x.zip`）
3. 将压缩包放入 `/home/ztt/AI/huawei/downloads/`

### 2. 一键初始化工具链与版本同步
```bash
make setup
# 如需在所有新终端中自动加载环境变量，可执行：
./scripts/setup-clt.sh --bashrc
```
`make setup` 会自动解压工具链到 `.toolchain/command-line-tools/`、修复可执行权限、配置官方 `ohpm` 镜像源，并自动探测实际 SDK/Hvigor 版本同步到 `app/` 工程与 `.vscode/settings.json`。

### 3. 检查环境与低内存编译
```bash
make check    # 体检内存、zram、JDK、Node、工具链与真机状态
make lint     # 运行 codelinter 静态检查
make build    # 低内存编译 debug HAP（禁用 daemon 与并行，监控耗时与峰值 RSS）
```

---

## 二、常用命令速查 (`Makefile`)

| 命令 | 说明 |
| :--- | :--- |
| `make check` | 全面体检系统内存、zram、Swap、运行时、CLT 工具链、HDC 与签名文件 |
| `make setup [ZIP=路径]` | 解压安装 Command Line Tools，修复权限并同步工程 SDK 版本 |
| `make udev` | 写入华为 USB 调试 `udev` 规则（需 `sudo`，仅 USB 连真机需要） |
| `make lint` | 运行 `codelinter` 检查 ArkTS 源码规范 |
| `make build` | 4GB 低内存模式编译 `debug` 版未签名 `.hap` |
| `make build-release` | 4GB 低内存模式编译 `release` 版未签名 `.hap` |
| `make gen-csr` | 本地生成 ECC 密钥库 `.signing/debug.p12` 与 `.signing/debug.csr` |
| `make udid` | 读取已连接鸿蒙真机的 64 位 UDID |
| `make sign` | 使用 `hap-sign-tool.jar` 离线签名生成 `*-signed.hap` |
| `make run` | 通过 USB 连接真机安装并启动 `EntryAbility` |
| `make run-wifi ADDR=IP:PORT` | 通过 Wi-Fi 无线调试连接真机、安装并启动应用（免 `sudo`） |
| `make log` | 过滤输出 `HarmonyDemo` 与应用包名相关的实时 `HiLog` |
| `make clean` | 停止残留 `hvigor` 守护进程并清理构建缓存目录 |

---

## 三、4GB 内存专项优化与避坑指南

本机硬件配置为 `3.7 GiB RAM + 3.7G zram0 (zstd) + 3.7G /swap.img`，项目已默认实施以下四层内存控制：

1. **运行时内存上限**（`scripts/env.sh`）：
   - `NODE_OPTIONS="--max-old-space-size=1536"`（防止 Node/Hvigor 堆内存撑爆物理内存）
   - `HAP_SIGN_JVM_OPTS="-Xmx384m"`（限制离线签名 JVM 内存）
   - 优先使用 CLT 内置 `tool/node`（如 `v24.14.1`）与 `tool/jre`（Temurin 21），未内置时按 CLT 版本自动回退本机 JDK 17（`< 26.0`）或 JDK 21（`>= 26.0`）
   - 适配 API 26+ 点分制版本规范：`targetSdkVersion` 使用 `"26.0.1"`（不带括号），同时保留 `compatibleSdkVersion: "5.0.0(12)"` 兼容鸿蒙 5/6/26 真机
2. **Hvigor 构建省内存配置**（`app/hvigor/hvigor-config.json5`）：
   - `execution.daemon: false`：编译结束立即退出后台常驻进程，归还 400–800 MB 内存
   - `execution.parallel: false` + `execution.incremental: true`：关闭多任务并行，保留磁盘增量编译
   - `hvigor.pool.maxSize: 2`、`ohos.arkCompile.maxSize: 1`：将最耗内存的 ArkTS 编译限制为单线程
   - `hvigor.enableMemoryCache: false`、`hvigor.pool.cache.capacity: 0`：禁用构建内存缓存
3. **Antigravity IDE 轻量配置**（`.vscode/settings.json` & `.vscode/extensions.json`）：
   - 仅推荐安装社区轻量插件 **ArkTS Support**（`NailyZero.vscode-naily-ets`）
   - `typescript.tsserver.maxTsServerMemory: 512` 限制语言服务内存上限
   - 排除 `.toolchain/`、`downloads/`、`oh_modules/`、`.hvigor/`、`build/` 的文件监听和索引
4. **日常操作建议**：
   - 编译前运行 `make check`，若可用内存低于 `600 MiB`，建议先关闭占用较大的浏览器标签页
   - 可选安装系统级防假死守护进程：`sudo apt install earlyoom`

---

## 四、真机调试与离线签名流程

### 1. 连接真机（二选一）
- **方案 A：Wi-Fi 无线调试（推荐，无需 `sudo`）**
  1. 手机打开 **设置 -> 关于手机**，连续点击版本号 7 次开启开发者模式
  2. 进入 **系统与更新 -> 开发人员选项**，开启 **无线调试**，查看 `IP:端口`
  3. 保持手机与电脑同一局域网，执行：`make run-wifi ADDR=192.168.x.x:xxxxx`（或先 `make udid` 前先运行 `hdc tconn <IP>:<Port>`）
- **方案 B：USB 数据线调试**
  1. 首次使用运行 `make udev`（写入 `/etc/udev/rules.d/99-harmonyos.rules` 并加入 `plugdev` 组）
  2. 手机开启 **USB 调试** 后插线并点击“信任此计算机”

### 2. AGC 调试证书与离线签名闭环
HarmonyOS 5/6 真机强制校验签名，但密码与证书无需写入工程源码：
1. **获取真机 UDID**：`make udid`（无线调试时先 `source scripts/env.sh && hdc tconn <IP>:<Port>`）
2. **本地生成密钥库与 CSR**：`make gen-csr`（生成 `.signing/debug.p12`、`.signing/debug.csr` 与 `.signing/.signing.env`）
3. **AGC 网页申请文件**：登录 [AppGallery Connect](https://developer.huawei.com/consumer/cn/service/josp/agc/index.html)：
   - **证书管理**：上传 `.signing/debug.csr` 申请**调试证书**，下载保存为 `.signing/debug.cer`
   - **设备管理**：添加第 1 步获取的 64 位真机 UDID
   - **HAP Provision Profile**：申请调试 Profile（关联上述证书、设备与包名 `com.example.harmonyapp`），下载保存为 `.signing/debug.p7b`
4. **离线签名与真机运行**：
   ```bash
   make sign
   make run        # USB 模式
   # 或
   make run-wifi ADDR=192.168.x.x:xxxxx
   make log        # 查看 EntryAbility 实时日志
   ```
