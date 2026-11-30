# Reverse Pi

基于 [Pi Agent](https://github.com/earendil-works/pi) 定制的个人逆向工程 Agent

## 快速开始

1. 在 Linux 上安装 Pi（仅支持 Linux）。
2. 为 `./pi` 脚本添加可执行权限：`chmod +x ./pi`。
3. 运行 `./pi`（默认使用 `workdir/`），或指定其他目录 `./pi -w workdir_popo`

## 运行逻辑

- `--workdir`/`-w` 在 `--` 之前的任意位置都会被启动器识别，其余参数原样传给 Pi。
- 每个 workdir 使用独立会话目录 `.pi/sessions/--<绝对路径转义>--/`（命名规则与 Pi 按 cwd 的默认会话目录一致），互不干扰。
- 启动器会导出 `PI_WORKDIR`，Skill 脚本据此把默认数据目录定位到当前 workdir（例如 delamain 的 `apks/`）。
- delamain 为每个 workdir 使用独立容器（`reverse-pi-delamain-<slug>`）、独立端口（`8651` 起自动分配）和独立状态目录 `<workdir>/.delamain/`；切换 `-w` 无需重建容器。
- 启动器每次启动都会按当前状态重写 `.pi/mcp.d/<slug>.json`（基于共享模板 `.pi/mcp.json`：已安装 delamain 时由启动器整体注入 `Delamain` 条目——地址取该 workdir 的端口、鉴权读 `<workdir>/.delamain/delamain.auth`；未安装或 token 缺失则移除该条目，避免注册连不上的服务器），并把它作为该会话的 MCP 配置。

## 集成工具 & MCP

- https://github.com/ibotpeaches/apktool
- https://github.com/xjoker/delamain
- https://github.com/HexRaysSA/ida-mcp
- android-sdk
