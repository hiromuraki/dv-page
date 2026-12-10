# AGENTS.md

本文件是 dv-page 的项目级约定。与通用规范冲突时，优先级为 `DESIGN.md` > 本文件 > 通用技能规范
（`create-lite-go-web-app`）；通用规范里没被 `DESIGN.md` 覆盖的部分仍然有效。

## 1. 与通用技能规范的有意差异

以下取舍已写进 `DESIGN.md`，是本项目的既定设计，不要按通用规范「纠正」：

- 应用无状态：没有数据库、数据目录与卷；头像启动时读进内存，运行时不写任何文件。
- `TZ` 不预定，默认空（容器里没有 `/etc/localtime` 就是 UTC，Windows 跟随系统时区）；需要本地时间由部署方自己设，名字写错在启动时报错。
- 头像走 `/api/avatar` 二进制流而不是 JSON 字段（base64 会把 483 KiB 撑成 645 KiB）。
- 部署用 Quadlet 单容器 `dv-page.container`；运行时是 distroless，没有容器内健康检查命令，探针由编排层用 HTTP 打。
- 版本号由 CI 以 `-X main.version=` 注入，本地直接构建是 `dev`。

## 2. 工程约定

- 提交前 gofmt 检查 + `go vet` + `go test` + 前端 `pnpm typecheck` / `pnpm lint` / `pnpm format:check` 必须全绿；改到二进制时再交叉编译（linux / windows × amd64 / arm64，静态链接）。
- 行为变更要同步 `DESIGN.md` 与 `README.md`；界面变更后用无头 Chromium 重拍 `docs/screen-*.png`，并确认控制台无错误。
- 提交信息一行一个正交改动，只写做了什么，不写细节与原因。
- 推送同时覆盖两个远端：`git push origin main` 与 `git push local main`。
- 仓库里不提交真实凭据：`dv-page.container` 与示例环境变量一律用占位值。
