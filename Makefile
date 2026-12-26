SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

.PHONY: help check setup udev test lint build build-release build-app gen-csr gen-release-csr udid sign sign-release run run-wifi log clean

help:
	@echo "HarmonyOS 5/6 (4GB RAM Linux CLI) 开发快捷命令:"
	@echo "  make check                    系统内存/zram/工具链/真机/签名全项体检"
	@echo "  make setup [ZIP=path]         解压官方 Command Line Tools 并同步 SDK 版本"
	@echo "  make udev                     配置 USB 真机 udev 规则（需要 sudo；Wi-Fi 调试可跳过）"
	@echo "  make test                     运行仓库 Node 逻辑/安全/i18n 回归测试"
	@echo "  make lint                     运行 ArkTS 静态检查 (codelinter)"
	@echo "  make build                    4GB 低内存模式编译 debug HAP (--no-daemon --no-parallel)"
	@echo "  make build-release            4GB 低内存模式编译 release HAP"
	@echo "  make build-app                4GB 低内存模式编译 release HAP 与上架用 .app 包"
	@echo "  make gen-csr                  本地生成调试 ECC 密钥库 (.p12) 与证书请求 (.csr)"
	@echo "  make gen-release-csr          本地生成上架发布密钥库 (release.p12) 与 CSR (release.csr)"
	@echo "  make udid                     读取已连接真机的 64 位 UDID（用于 AGC 注册）"
	@echo "  make sign                     使用 hap-sign-tool.jar 离线调试签名 HAP"
	@echo "  make sign-release             使用 AGC 发布证书/Profile 签名 release .hap 与 .app"
	@echo "  make run                      通过 USB 真机安装并启动 EntryAbility"
	@echo "  make run-wifi ADDR=IP:PORT    通过 Wi-Fi 无线调试安装并启动 EntryAbility"
	@echo "  make log                      过滤查看真机 HiLog 实时日志"
	@echo "  make clean                    清理构建产物与缓存并停止 hvigor daemon"

check:
	@./scripts/check-env.sh

setup:
	@./scripts/setup-clt.sh $(if $(ZIP),"$(ZIP)",)

udev:
	@./scripts/setup-udev.sh

test:
	@node tests/run_tests.mjs

lint:
	@source ./scripts/env.sh && \
	if ! command -v codelinter >/dev/null 2>&1; then \
		echo "[错误] 未找到 codelinter，请先运行 make setup。" >&2; \
		exit 1; \
	fi && \
	cd app && codelinter

build:
	@./scripts/build.sh --mode debug

build-release:
	@./scripts/build.sh --mode release

build-app:
	@./scripts/build.sh --mode release --target all

gen-csr:
	@./scripts/gen-csr.sh

gen-release-csr:
	@./scripts/gen-release-csr.sh

udid:
	@./scripts/deploy.sh --udid

sign:
	@./scripts/sign.sh

sign-release:
	@./scripts/sign-release.sh

run:
	@./scripts/deploy.sh

run-wifi:
	@if [ -z "$(ADDR)" ]; then \
		echo "[用法错误] 请传入手机无线调试地址，例如: make run-wifi ADDR=192.168.1.100:37211" >&2; \
		exit 1; \
	fi
	@./scripts/deploy.sh --wifi "$(ADDR)"

log:
	@./scripts/deploy.sh --only-log

clean:
	@source ./scripts/env.sh || true; \
	if command -v hvigorw >/dev/null 2>&1; then \
		(cd app && hvigorw --stop-daemon >/dev/null 2>&1 || true); \
	fi; \
	rm -rf app/build app/entry/build app/.hvigor; \
	echo "==> 已清理 app/build、app/entry/build 与 app/.hvigor。"
