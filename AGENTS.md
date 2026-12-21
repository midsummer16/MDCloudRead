# MD云阅读 (`com.ztt.CloudRead`) 工作区开发规范

在本工作区（`/home/ztt/AI/huawei`）进行任何功能开发、缺陷修复、配置变更或版本发布时，必须遵守以下规则：

## 1. README 版本更新日志强制追加
- 每次完成功能新增、问题修复、配置调整或版本迭代并验证通过后，**必须**同步在根目录 [README.md](./README.md) 的 **「五、版本更新日志（Changelog）」顶部**（倒序，最新在前）追加本次修改记录，注明：
  - 版本号与 `versionCode`（例如 `v1.4.1 (1000009)`）；
  - 核心变更摘要与涉及的主要模块；
  - 关键验证结果（`make lint` / `make build` / `make sign` / 真机状态与包体变化）。
- 若本次修改新增或改变了核心功能、命令、目录结构或 SDK 基线，同步更新 `README.md` 正文对应章节，避免文档与代码漂移。

## 2. Git 规范化管理
- 每次验证通过后及时整理并提交变更，使用 Conventional Commits 格式（`feat:`、`fix:`、`docs:`、`refactor:`、`chore:`）。
- 提交前必须检查 `git status` 与 `git diff --cached --name-only`，**严禁提交**以下内容：
  - `.signing/`、`*.p12`、`*.cer`、`*.p7b`、`*.csr`、`*.pem`、`*.key`、`.signing*.env`；
  - `.toolchain/`、`downloads/*.zip`、`oh_modules/`、`.hvigor/`、`app/build/`、`app/entry/build/`、`*.hap`、`*.app`。
- 每次递增 `app/AppScope/app.json5` 中的 `versionCode` / `versionName` 正式发版时，必须在对应提交上创建附注标签（`git tag -a vX.Y.Z -m "..."`）。
- 仅在用户明确要求时执行 `git push`。

## 3. HarmonyOS 工程红线
- **升级禁卸载**：真机更新严禁执行 `hdc uninstall`；须保持 `bundleName: "com.ztt.CloudRead"` 与沙箱/Preferences 键位不变，递增 `versionCode` 后使用 `make run`（`hdc install -r`）原地覆盖。
- **4GB 低内存构建**：始终通过 `make build` / `make build-release` / `make build-app` 编译，禁止开启 Hvigor daemon 或并行编译。
- **交付门禁**：代码交付前须通过 `make lint`（`No defects found in your code.`）与对应编译/签名验证，严禁打印或泄露 `.signing/` 凭据。
