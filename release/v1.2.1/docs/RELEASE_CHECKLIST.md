# MD云阅读 (`v1.2.1`) 华为应用市场 (AGC) 上架发布清单

> 当前工程版本：**`1.2.1`**（`versionCode: 1000006`，`bundleName: "com.ztt.CloudRead"`）  
> 目标兼容系统：**HarmonyOS `6.1.0(23)`+**，设备类型：`phone`

---

## 一、本机已准备就绪的文件清单

### 1. 构建产物与校验信息 (`/home/ztt/AI/huawei/release/v1.2.1/`)
- [MDCloudRead-1.2.1-release-unsigned.hap](file:///home/ztt/AI/huawei/release/v1.2.1/MDCloudRead-1.2.1-release-unsigned.hap) — 纯净 release 版 `.hap`（已自动剔除 `sourceMaps.map`，未压缩净载 4,156,432 B）
- [MDCloudRead-1.2.1-release-unsigned.app](file:///home/ztt/AI/huawei/release/v1.2.1/MDCloudRead-1.2.1-release-unsigned.app) — 未签名 release `.app` 原始构建包
- [MDCloudRead-1.2.1-release-debugsigned.hap](file:///home/ztt/AI/huawei/release/v1.2.1/MDCloudRead-1.2.1-release-debugsigned.hap) — 用本地调试证书签名的 release `.hap`（**仅限当前已注册 UDID 的测试手机装机验证 release 行为，不可用于上架**）
- [SHA256SUMS.txt](file:///home/ztt/AI/huawei/release/v1.2.1/SHA256SUMS.txt) — 上述包体 SHA-256 校验值

### 2. 上架规范图标 (`/home/ztt/AI/huawei/release/v1.2.1/assets/`)
- [icon_512x512.png](file:///home/ztt/AI/huawei/release/v1.2.1/assets/icon_512x512.png) — 华为应用市场主图标（`512×512` 8-bit RGB PNG，全出血无圆角）
- [icon_1024x1024.png](file:///home/ztt/AI/huawei/release/v1.2.1/assets/icon_1024x1024.png) — 高清留档主图（`1024×1024` 8-bit RGB PNG）
- [icon_216x216.png](file:///home/ztt/AI/huawei/release/v1.2.1/assets/icon_216x216.png) — 备用标准小图标（`216×216` 8-bit RGB PNG）

### 3. 上架文案、隐私政策与合规文档 (`/home/ztt/AI/huawei/release/v1.2.1/docs/`)
- [STORE_LISTING.md](file:///home/ztt/AI/huawei/release/v1.2.1/docs/STORE_LISTING.md) — 应用简介、功能描述、`v1.2.1` 更新说明、权限说明、审核备注及真机截图指南
- [PRIVACY_POLICY.md](file:///home/ztt/AI/huawei/release/v1.2.1/docs/PRIVACY_POLICY.md) & [privacy-policy.html](file:///home/ztt/AI/huawei/release/v1.2.1/docs/privacy-policy.html) — 隐私政策原文与可直接托管的单页 HTML

### 4. 发布证书与自动打包签名脚本
- [gen-release-csr.sh](file:///home/ztt/AI/huawei/scripts/gen-release-csr.sh) (`make gen-release-csr`) — 本地生成发布密钥库 `.signing/release.p12`（别名 `releasekey`）与证书请求 `.signing/release.csr`
- [sign-release.sh](file:///home/ztt/AI/huawei/scripts/sign-release.sh) (`make sign-release`) — 自动签发并校验正式上架包 `MDCloudRead-1.2.1-release-signed.app` 与 `MDCloudRead-1.2.1-release-signed.hap`

---

## 二、需您在线完成的上架前动作（按顺序）

### 步骤 1：生成发布密钥与向 AGC 申请「发布证书 + 发布 Profile」
> [!IMPORTANT]
> **切勿复用调试证书上架**，且 `.signing/release.p12` 与密码请务必离线妥善备份——未来应用每次发新版升级都必须使用同一发布证书，丢失将导致老用户无法覆盖升级。

1. 在 `/home/ztt/AI/huawei` 执行并按提示输入发布密码（至少 8 位）：
   ```bash
   make gen-release-csr
   ```
   将生成 `.signing/release.p12`、`.signing/release.csr` 以及 `.signing/.signing-release.env`。
2. 打开华为 AppGallery Connect（AGC）：`https://developer.huawei.com/consumer/cn/service/josp/agc/index.html`
3. 进入 **用户与访问 -> 证书管理 -> 新增证书**：
   - 证书类型选择 **发布证书**，上传 `.signing/release.csr`；
   - 下载生成的证书并保存为 `/home/ztt/AI/huawei/.signing/release.cer`。
4. 进入 **我的项目 -> MD云阅读 (`com.ztt.CloudRead`) -> HarmonyOS 应用 -> HAP Provision Profile 管理 -> 添加**：
   - 类型选择 **发布 (Release)**，关联上一步创建的发布证书（发布 Profile 无需绑定设备 UDID）；
   - 下载生成的 Profile 并保存为 `/home/ztt/AI/huawei/.signing/release.p7b`。

### 步骤 2：一键输出已签名且经过校验的正式上架 `.app` 包
```bash
cd /home/ztt/AI/huawei
make sign-release
```
执行完成后，将在 `/home/ztt/AI/huawei/release/v1.2.1/` 生成并自动通过 `hap-sign-tool verify-app` 校验：
- **`MDCloudRead-1.2.1-release-signed.app`**（直接上传至 AGC 后台“软件包管理”）
- **`MDCloudRead-1.2.1-release-signed.hap`**

### 步骤 3：准备隐私政策网址（HTTPS）
1. 编辑 [privacy-policy.html](file:///home/ztt/AI/huawei/release/v1.2.1/docs/privacy-policy.html)，将末尾的 `[请替换为开发者联系邮箱]` 替换为您的真实联系邮箱。
2. 将该 HTML 上传至 GitHub Pages、Gitee Pages 或个人域名站点，获得可公网 HTTPS 访问的链接，填入 AGC 后台隐私政策网址栏。

### 步骤 4：补采真机应用截图（3~5 张）
参考 [STORE_LISTING.md](file:///home/ztt/AI/huawei/release/v1.2.1/docs/STORE_LISTING.md) 第六节，在连接真机后采集 3~5 张应用核心页面截图。

### 步骤 5：完成中国大陆工信部 APP 备案与资质审核
1. **APP 备案（必选）**：在接入手续合规页面完成工信部 APP 备案并回填备案号至 AGC。
2. **版权资质（按个人/企业发布指引准备）**：如需上传软件著作权登记证书或电子版权认证，提前准备好对应扫描件/证明。

### 步骤 6：在 AGC 提交版本审核
1. 上传 `MDCloudRead-1.2.1-release-signed.app`；
2. 上传 [icon_512x512.png](file:///home/ztt/AI/huawei/release/v1.2.1/assets/icon_512x512.png) 与 3~5 张手机截图；
3. 复制 [STORE_LISTING.md](file:///home/ztt/AI/huawei/release/v1.2.1/docs/STORE_LISTING.md) 中的介绍文案、更新说明、权限说明与审核备注，勾选隐私政策并提交审核。
