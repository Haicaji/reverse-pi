---
name: manage-delamain
description: 安装、启动、停止、检查、更新并使用 delamain（headless JADX MCP 服务器），用于 Android APK/DEX 逆向分析。当 Pi 需要 Android 反编译、代码或资源搜索、交叉引用、Frida hook 生成，或 8651 端口上的 Delamain MCP 不可用时使用本 Skill。
license: MIT
metadata:
  author: Haicaji
  version: "1.1"
---

# delamain（JADX MCP）

delamain 是单 Docker 容器部署的 headless JADX MCP 服务器。**每个 Pi workdir 使用自己的容器、端口和状态目录**，因此切换 `./pi -w` 不需要重建容器。

持久化状态位于当前 workdir 的 `.delamain/`（`.env`、token、`indices/`、`output/`、`config/`、`logs/`）。APK/DEX 从同一 workdir 的 `apks/` 挂载到容器内 `/apks`。

## 规则

- 未安装 delamain 的 workdir 不会在会话里注册 `Delamain` MCP 服务器；需要时先执行 `install-delamain.sh`，再 `/reload`。
- 使用本 Skill 自带的脚本，不要手动拼装 `docker run` 或 `docker compose` 命令。
- 目标 APK/DEX 必须在容器 `/apks` 的挂载目录内（即当前 workdir 的 `apks/`）。如果 `check-delamain.sh` 报 `DELAMAIN_APK_DIR_STALE`，在当前 workdir 运行 `scripts/start-delamain.sh` 重建容器后直接加载原文件；**不要把 APK 复制到旧挂载目录**。
- 查看容器日志：`docker logs reverse-pi-delamain-<workdir slug> --tail 200`（需要跟随输出时加 `-f`），slug 由 `check-delamain.sh` 输出的 `container=` 给出，不需要额外的脚本封装。
- 镜像跟随上游 `ghcr.io/xjoker/delamain:latest`。升级前先运行 `scripts/check-update-delamain.sh` 检查更新；需要临时固定版本时用 `DELAMAIN_IMAGE` 覆盖，不要修改脚本内置默认值，也不要用其他来源的镜像。
- 不要启动、停止或删除用户自己拥有的容器。本 Skill 只管理名为 `reverse-pi-delamain-<slug>` 的容器。
- 不要打印、回显或粘贴 MCP bearer token。
- 除非用户明确要求调试或修改本 Skill，否则不要改动自带脚本。

## 检查运行

安装或启动前先运行：`scripts/check-delamain.sh`

退出码：

- `0`：容器运行中，`/health` 正常，MCP `tools/list` 可调用。
- `1`：容器、健康检查或 MCP 异常（查看脚本打印的日志路径）。
- `10`：Docker 守护进程不可访问。

## 安装或更新

执行 `scripts/install-delamain.sh [APK_DIR]`

`APK_DIR` 默认为当前 workdir 下的 `apks/`；显式传入 `APK_DIR` 或 `--apk-dir` 后该路径会在 `.delamain/.env` 中固定。脚本会：

- 检查 Docker/Compose；守护进程不可访问时直接拒绝执行；
- 创建 `<workdir>/.delamain/` 和 APK 目录；
- 生成或复用 MCP bearer token；
- 以 `0600` 权限写入 `<workdir>/.delamain/.env` 与 `<workdir>/.delamain/delamain.auth`；
- 生成该 workdir 专用的 MCP 配置 `.pi/mcp.d/<slug>.json`（基于仓库 `.pi/mcp.json`，由脚本写入 `Delamain` 条目；之后每次 `./pi` 启动都会按 `<workdir>/.delamain/.env` 的端口与 `delamain.auth` 重新注入该条目）；仓库 `.pi/mcp.json` 只作为共享模板（仅含 IDA/BurpSuite 等共享服务器），不要手工写入 delamain 条目；
- 拉取 `latest` 镜像并启动容器，镜像有更新时重建容器；
- 等待 `/health`，确认未认证的 `/mcp` 返回 `401`，并验证认证后的 `tools/list`。

端口从 `8651` 起自动选择空闲端口（已被其它 workdir 的 delamain 容器或本机进程占用则跳过），并持久化到 `<workdir>/.delamain/.env`；可用 `DELAMAIN_PORT` 覆盖。

可用选项：`--apk-dir DIR`、`--rotate-token`、`--no-pull`、`--force`。

### 检查更新

执行 `scripts/check-update-delamain.sh`

退出码：

- `0`：本地镜像与上游 `latest` 一致，且容器正在使用该镜像。
- `20`：有可更新的镜像（本地未安装、上游有新版本，或容器仍运行旧镜像）。
- `1`：检查失败（通常是无法访问镜像仓库）。
- `10`：Docker 守护进程不可访问。

有更新时重新运行 `scripts/install-delamain.sh` 即可升级：脚本会拉取 `latest` 并重建使用旧镜像的容器，token、APK 目录和索引都会保留。

## 启动、停止与更新检查

```text
scripts/start-delamain.sh
scripts/stop-delamain.sh
scripts/check-update-delamain.sh [--quiet]
```

## 调用分析

1. 将目标 APK/DEX 放入当前 workdir 的 `apks/`（例如 `workdir/apks/`、`workdir_popo/apks/`）。每个 workdir 有独立容器，直接在该 workdir 的 Pi 会话里运行 `start-delamain.sh` 即可，不要跨目录复制大文件。
2. 通过 Delamain MCP 调用 `list_available_files_tool` 查看可用文件，也可以直接调用 `load_file_tool`。
3. 调用 `load_file_tool(path="app.apk")` 加载目标。路径相对于容器内 `/apks`，因此只需填写文件名或当前 workdir 的 `apks/` 下的子目录。
4. 轮询 `get_decompile_status()` 直到就绪。大 APK 在进行重度搜索前还应检查 `get_warmup_status()`。
5. 按需使用 `search_classes_by_keyword`、`get_class_source`、`get_xrefs`、资源工具以及 Frida/安全分析工具。
6. 通过 MCP 调用 `get_jadx_guide(verbose=True)`，获取当前版本权威的工作流和工具列表。delamain 的工具名和参数可能随版本变化。

如果工具返回内容被截断，或 `decompile_quality` 信号较低，应缩小查询范围或回退到 smali/反编译诊断，不要盲目重复调用。

## 故障处理

delamain 使用过程中遇到问题, 直接停止任何操作, 向用户反馈问题, 让用户判断解决