# dv-page

Daveny 的个人主页。交付物是一个静态二进制：前端产物 `go:embed` 进去，名字与头像由接口给，运行时不写任何文件。

![封面：简体中文](docs/screen-hero-zh.png)

![封面：英文](docs/screen-hero-en.png)

![第二屏：备案信息](docs/screen-details.png)

需要 Go 1.27.5、Node 26.15.0、pnpm 12.28.0（Vue 3 + Vite + TypeScript，后端纯标准库、无 CGO）。

## 快速开始

```bash
pnpm --dir frontend install --frozen-lockfile
pnpm --dir frontend build
go run .                      # 默认监听 0.0.0.0:8080，Ctrl+C 停止
```

Windows PowerShell 把赋值写成 `$env:HOST = '127.0.0.1'; go run .`。前端开发：一个终端 `pnpm --dir frontend dev`，另一个终端 `mkdir -p frontend/dist && touch frontend/dist/STUB && go run .`（接口照常，页面 404、`/readyz` 503）。

构建产物在 `dist/`（不入库），前端产物在 `frontend/dist/`（编译时才被 `go:embed` 嵌进二进制）：

```bash
CGO_ENABLED=0 GOOS=linux   GOARCH=amd64 go build -ldflags="-w -s" -trimpath -o dist/app-linux-amd64 .
CGO_ENABLED=0 GOOS=linux   GOARCH=arm64 go build -ldflags="-w -s" -trimpath -o dist/app-linux-arm64 .
CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -ldflags="-w -s" -trimpath -o dist/app-windows-amd64.exe .
CGO_ENABLED=0 GOOS=windows GOARCH=arm64 go build -ldflags="-w -s" -trimpath -o dist/app-windows-arm64.exe .
```

## 接口

| 方法 | 路径           | 说明                                                                           |
| ---- | -------------- | ------------------------------------------------------------------------------ |
| GET  | `/api/profile` | `{name, site:{icp, icpUrl, copyrightYear}, lang}`；ETag 长缓存，一次拿全页数据  |
| GET  | `/api/avatar`  | 头像原图（二进制流）；ETag 与 `Accept-Ranges`，支持 304 与 Range                 |
| GET  | `/livez`       | 进程存活，不查依赖、不记日志                                                   |
| GET  | `/readyz`      | 就绪（内嵌前端产物在不在）；设了 `READYZ_TOKEN` 就必须带 `?token=`，否则 401     |
| GET  | `/*`           | 前端静态文件；`assets/` 长缓存，其余 `no-cache`，无扩展名路径回退入口           |

错误响应统一是 `{"code": "…", "detail": "…"}`（`ServeContent` 的 304/206/412/416 例外），`detail` 按 `Accept-Language` 渲染，语言标识固定 `zh-cn` / `en-us`。头像走二进制流而不是 JSON 字段（base64 会把 483 KiB 撑成 645 KiB）；`SITE_ICP` 这类配置不是构建期变量，后端启动时读、页面运行时从 `/api/profile` 取。

## 环境变量

| 变量名                   | 默认值                            | 说明                                          |
| ------------------------ | --------------------------------- | --------------------------------------------- |
| `HOST` / `PORT`          | `0.0.0.0` / `8080`                | 监听地址（必须是合法 IP）与端口（1–65535）     |
| `MAX_API_CONCURRENCY`    | `128`                             | 业务接口 `/api/*` 在途上限（`/livez` 不设闸，`/readyz` 固定 4） |
| `MAX_STATIC_CONCURRENCY` | `64`                              | 静态文件在途上限，与 API 使用独立槽位          |
| `READYZ_TOKEN`           | 空                                | 非空时必须是 16–64 位字母 / 数字 / 下划线；Secret 放 `~/.env.dv-page` |
| `TRUSTED_PROXIES`        | `127.0.0.1/32,::1/128`            | 可信反代段，决定是否采信 `X-Forwarded-For`    |
| `TZ`                     | 空（运行环境时区）                | 设了必须是可加载的 IANA 地名，否则拒绝启动；容器里不设就是 UTC |
| `GOMEMLIMIT`             | 空（`~/.env.dv-page` 里给 `48MiB`） | Go 运行时直接读取，应用不解析               |
| `MY_NAME`                | `Daveny`                          | 主页展示的名字（也用作版权署名）              |
| `AVATAR_FILE`            | 空（用内置 `builtin/avatar.jpg`） | 头像文件路径，启动时读进内存                  |
| `SITE_ICP`               | `蜀ICP备2026015939号-1`           | 备案号                                        |
| `SITE_ICP_URL`           | `https://beian.miit.gov.cn/`      | 备案号链接，必须是绝对 http(s) URL            |
| `SITE_COPYRIGHT_YEAR`    | 当年                              | 版权年份，1970–9999                           |

配置在启动时一次性校验，不合法直接起不来（`AVATAR_FILE` 读不到、并发上限 < 1 也是）。应用不写文件、没有 `DATA_DIR`。页面与接口的设计见 [DESIGN.md](DESIGN.md)。

## 测试

```bash
go test ./... -count=1        # 覆盖率合计 75.4%
go vet ./...
gofmt -l .                    # 无输出即通过
pnpm --dir frontend typecheck
pnpm --dir frontend lint
pnpm --dir frontend format:check
```

前端改动后用 `shot.mjs` 实跑浏览器截图并转发控制台错误（无头 Chrome 默认 `en-US`，验中文要显式设 `localStorage.lang`）；页面有 `window.__app` 调试入口。

## 发版与部署

版本号 `vYYYY.MM.DD-x`（`x` 是当日第几次），打 tag 推送即发版：

```bash
git tag -a v2026.12.11-1 -m "release v2026.12.11-1"
git push origin v2026.12.11-1
git push local v2026.12.11-1
```

CI 跑测试 → 4 个二进制（linux / windows × amd64 / arm64）+ 多架构镜像（版本 tag 与 `latest`，推 GHCR 与 ACR）→ GitHub Release 附二进制；日常 push 到 main 只跑测试。

部署单元是 [dv-page.container](dv-page.container)（Quadlet），普通变量与 Secret 都从 `~/.env.dv-page` 读：

```bash
cp dv-page.container ~/.config/containers/systemd/
systemctl --user daemon-reload && systemctl --user start dv-page
```

镜像不声明运行用户（身份由编排层指定）、根文件系统只读；内存硬顶 64 MB，名额内实测峰值约 33 MB（压测口径见 [DESIGN.md](DESIGN.md)）。
