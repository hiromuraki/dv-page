# dv-page

Daveny 的个人主页。交付物是一个静态二进制：前端产物 `go:embed` 进去，名字与头像由接口给（头像启动时读进内存），运行时不写任何文件。

![封面：简体中文](docs/screen-hero-zh.png)

![封面：英文](docs/screen-hero-en.png)

![第二屏：备案信息](docs/screen-details.png)

| 技术栈 | 版本                       |
| ------ | -------------------------- |
| Go     | 1.27.5（纯标准库，无 CGO） |
| Node   | 26.15.0                    |
| pnpm   | 12.28.0                    |
| Vue    | 3 + Vite + TypeScript      |

## 快速开始

需要 Go 1.27.5、Node 26.15.0、pnpm 12.28.0。

```bash
# 前端产物（go:embed 需要）
pnpm --dir frontend install --frozen-lockfile
pnpm --dir frontend build

# 本机跑起来，默认监听 0.0.0.0:8080
go run .
```

Windows PowerShell 把赋值写成 `$env:HOST = '127.0.0.1'; go run .`（其余环境变量同理）。打开 <http://127.0.0.1:8080>，Ctrl+C 停止服务。

前端开发：一个终端 `pnpm --dir frontend dev`，另一个终端 `mkdir -p frontend/dist && touch frontend/dist/STUB && go run .`（接口由 Go 提供，Vite 把 `/api` 代理到 `127.0.0.1:8080`）。占位 dist 只够把接口跑起来：页面 404、`/readyz` 503；要看整页就先构建前端再 `go run .`。

构建产物在 `dist/`（不入库），前端产物在 `frontend/dist/`（编译时才被 `go:embed` 嵌进二进制）：

```bash
CGO_ENABLED=0 GOOS=linux   GOARCH=amd64 go build -ldflags="-w -s" -trimpath -o dist/app-linux-amd64 .
CGO_ENABLED=0 GOOS=linux   GOARCH=arm64 go build -ldflags="-w -s" -trimpath -o dist/app-linux-arm64 .
CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -ldflags="-w -s" -trimpath -o dist/app-windows-amd64.exe .
CGO_ENABLED=0 GOOS=windows GOARCH=arm64 go build -ldflags="-w -s" -trimpath -o dist/app-windows-arm64.exe .
```

## 接口

| 方法 | 路径           | 说明                                                                                 |
| ---- | -------------- | ------------------------------------------------------------------------------------ |
| GET  | `/api/profile` | `{name, site:{icp, icpUrl, copyrightYear}, lang}`；带 ETag 的长缓存，一次拿全页数据   |
| GET  | `/api/avatar`  | 头像原图（二进制流）；带 ETag 与 `Accept-Ranges`，支持 304 与 Range                    |
| GET  | `/livez`       | 进程存活，不查依赖、不记日志                                                         |
| GET  | `/readyz`      | 就绪（内嵌前端产物在不在）；设了 `READYZ_TOKEN` 就必须带 `?token=`，否则 401；失败细节只进日志 |
| GET  | `/*`           | 前端静态文件；`assets/` 长缓存，其余 `no-cache`，无扩展名路径回退入口                 |

```bash
curl -s localhost:8080/api/profile | head -c 120
# {"name":"Daveny","site":{"icp":"蜀ICP备2026015939号-1","icpUrl":"https://beian.miit.gov.cn/",...
curl -sD- -o /dev/null localhost:8080/api/avatar
# Content-Type: image/jpeg / Content-Length: 483348 / ETag: "03899f23…" / Accept-Ranges: bytes
```

头像不塞进 JSON：base64 会把 483 KiB 撑成 645 KiB，还要在服务端多一次编码。分成二进制资源后，页面就是普通的 `<img src="/api/avatar">`，浏览器按图片缓存（ETag + `max-age=86400`），服务端只做一次 `ServeContent`（顺带白拿 Range 与 304）。

应用层错误响应统一是 `{"code": "…", "detail": "…"}`（`ServeContent` 自行产生的 304/206/412/416 例外）：`code` 是业务错误码，`detail` 按 `Accept-Language` 渲染，响应头带 `Content-Language` 与 `Vary: Accept-Language`；文案键只进日志，不随响应发出去。语言标识固定为 `zh-cn` / `en-us`，前后端文案分别放在 `i18n/*.lang` 与 `frontend/i18n/*.lang`。所有响应默认带 `X-Content-Type-Options: nosniff`、`Referrer-Policy: no-referrer`、`X-Frame-Options: DENY` 与一条收紧的 `Content-Security-Policy`。

`SITE_ICP` 这类配置**不是构建期变量**：前端产物是静态的（Vite 只打包，不做环境替换），后端启动时读环境变量，页面运行时从 `/api/profile` 拿到 `site.icp` 再渲染到页脚。

头像在启动时读进内存：`MY_NAME` 定名字，`AVATAR_FILE` 指头像文件（留空就用 `builtin/avatar.jpg` 那张内置图）。应用无状态、不写文件，换头像只要挂一个只读文件重启，不用重建镜像：

```bash
podman run -e MY_NAME=Daveny -e AVATAR_FILE=/etc/dv-page/avatar.png -v ./avatar.png:/etc/dv-page/avatar.png:ro dv-page
```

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

配置在启动时一次性校验，不合法就直接起不来（`AVATAR_FILE` 读不到、并发上限 < 1 也是）。应用本身不写任何文件，没有 `DATA_DIR` 这类目录。页面与接口的设计写在 [DESIGN.md](DESIGN.md)。

## 测试与覆盖率

```bash
go test ./... -count=1
go vet ./...
gofmt -l .                      # 无输出即通过
pnpm --dir frontend typecheck
pnpm --dir frontend lint
pnpm --dir frontend format:check
```

实测覆盖率（`go test ./... -count=1 -cover`）：

| 包                  | 覆盖率 |
| ------------------- | ------ |
| `dv-page`（接线）   | 37.8%  |
| `dv-page/api`       | 96.5%  |
| `dv-page/app`       | 95.8%  |
| `dv-page/core`      | 97.6%  |
| `dv-page/httpx`     | 92.9%  |
| `dv-page/i18n`      | 95.0%  |
| 全模块合计          | 75.4%  |

前端改动后用技能自带的 `shot.mjs` 实跑浏览器截图并转发控制台错误（脚本不落在项目里；无头 Chrome 默认 `en-US`，验中文要显式设 `localStorage.lang`）：

```bash
go run . &
node ~/.dsh/skills/create-lite-go-web-app/scripts/shot.mjs --url http://127.0.0.1:8080/ \
  --out .shots/hero.png --wait 4500 --pre-eval "localStorage.setItem('lang','zh-cn')" --console
```

页面里有调试入口 `window.__app`，可用 CDP 直接读 `state()`。

## 资源占用

实测环境：8 vCPU / 12 GiB 的容器、loopback 回环、压测端与被测进程同机（吞吐只作数量级参考）；峰值均在 `GOMEMLIMIT=48MiB` 下测得，与部署配置一致。压测脚本与微基准是一次性的，放在 `.shots/`（`measure.sh` / `flood.sh` / `flood2.sh` / `load/` / `alloc/`），不入库。

| 项目 | 实测 |
| ---- | ---- |
| 二进制 | `linux/amd64` 9.04 MiB、`linux/arm64` 8.56 MiB（内嵌 `bg.jpg` 1.77 MiB、头像 0.46 MiB、JS 70 KiB、CSS 7.6 KiB） |
| 启动 | 5–10 ms 到 `/livez` 可应答 |
| 空闲 | RSS 7.7–8.0 MB（`VmHWM` = `VmRSS`） |
| 峰值 RSS | `/api/profile`（134 B JSON）c=128 → 18.5 MB；`/api/avatar`（483 KB）c=32 → 16.2 MB、c=128 → 24.9 MB；1.7 MB 静态图 c=32 → 19.0 MB |
| 页面级洪峰 | 头像 c=96 + 档案 c=32（API 名额 128 用满）+ 背景图 c=64（静态名额用满）同时打 → 峰值 **33 MB**，0 个 503；把并发抬到 512 / 256 / 128（越过两组名额）→ 峰值 **53 MB**，15900 个 503，槽位仍互不挤占 |
| CPU | `/livez` 33 µs/请求；`/api/profile` 44 µs；`/api/avatar` 0.33 ms；`/readyz`（带审计日志）89 µs |
| 单次访问流量 | 首访 2.24 MiB（背景图 1.77 MiB + 头像 483 KiB + JS 70 KiB + CSS 7.6 KiB）；24 h 内重访约 1 KB（`/api/profile` 与 `/api/avatar` 命中 ETag 回 304，`assets/` 是 immutable 长缓存） |

峰值由三部分决定：8 MB 底噪 + 在途请求数 × 单响应开销 + 连接数。把头像从 JSON 里拆成 `/api/avatar` 之后，单响应开销基本消失（`/api/profile` 只剩 134 B，头像是 `ServeContent` 的 32 KB 拷贝缓冲），所以**在两组名额允许的范围内**（API 128 + 静态 64）页面级洪峰只到 33 MB —— 这正是 `Memory=64M` / `GOMEMLIMIT=48MiB` 这份配置的依据（阈值留四分之一给堆外开销）。

超出名额的部分不受信号量保护：连接数本身每个要 40–75 KB。把并发抬到 512 / 256 / 128 时峰值 53 MB，其中大头是连接本身，而不是在途请求；也就是说 64 MB 的预算是按「最多约 192 个在途请求 + 一小把连接」算的，连接数打到四位数仍会超——那属于反代该做的连接数限制。

上限是硬顶，超出的请求立刻 503（带 `Retry-After`），槽位互不挤占：把并发抬到 512 / 256 / 128 时 `/api/avatar`、静态图、`/api/profile` 合计 15900 个 503，而在名额内的请求照常拿到完整响应（静态图 1.7 MB 未被打断）。`/livez` 不设闸（恒 200），`/readyz` 有独立闸门（容量 4），所以业务接口被打满时探针照常应答。

## 发版

版本号格式 `vYYYY.MM.DD-x`，`x` 是当日第 x 次发版。发版就是打 tag 并推送：

```bash
git tag -a v2026.12.11-1 -m "release v2026.12.11-1"
git push origin v2026.12.11-1
git push local v2026.12.11-1
```

CI 依次跑测试 → 构建 4 个二进制（linux / windows × amd64 / arm64）与多架构镜像（版本 tag + `latest`，推 GHCR 与 ACR）→ 创建 GitHub Release 并附上二进制。补发用「手动运行 Release 工作流 + 填版本号」，已存在的 Release 只覆盖同名资产；二进制文件名、镜像 tag 与内嵌版本号统一用 `vYYYY.MM.DD-x`，启动日志的 `version` 字段可见。日常 push 到 main 只跑测试，不构建二进制与镜像。

## 部署

镜像由 CI 双架构构建并推送（`ghcr.io/<owner>/dv-page`，版本 tag `vYYYY.MM.DD-x` 与 `latest`）。部署单元是 [dv-page.container](dv-page.container)（Quadlet Container）：

```bash
cp dv-page.container ~/.config/containers/systemd/
systemctl --user daemon-reload && systemctl --user start dv-page
```

普通变量与 Secret 一律从 `~/.env.dv-page`（`EnvironmentFile`）读取，单元里只硬写与反代拓扑绑定的 `TRUSTED_PROXIES`；镜像以 `nobody` 运行，根文件系统只读、丢弃全部 capabilities；应用无状态，不挂任何卷，健康检查打 `/livez`。

## 目录

| 路径                  | 说明                                                       |
| --------------------- | ---------------------------------------------------------- |
| `main.go`             | 入口：读环境变量 → 建应用容器 → 挂路由 → 监听              |
| `web.go`              | `go:embed frontend/dist`，把前端产物编进二进制             |
| `api/`                | HTTP 层：路由、中间件、语言协商、探针、画像 / 站点接口、静态托管 |
| `app/`                | 用例层：启动校验、加载头像、就绪判据                       |
| `core/`               | 纯逻辑：画像与站点校验、头像读取、恒定时间比较              |
| `httpx/`              | HTTP 小工具：JSON / 错误响应、真实客户端 IP                |
| `i18n/`               | 后端语言文件（`*.lang`）与语言协商                         |
| `builtin/`            | 随二进制发布的内置资源（默认头像）                         |
| `frontend/`           | 前端工程（pnpm + Vite + Vue + TS），产物 `frontend/dist`   |
| `internal/testenv/`   | 测试脚手架：假前端产物、假头像、现成路由                   |
| `dv-page.container`   | Quadlet Container 单元（变量从 `~/.env.dv-page` 读）       |
| `dist/`               | 四端交叉编译产物（不入库）                                 |
| `AGENTS.md`           | 项目约定：与 DESIGN 的优先级、工程习惯                     |
| `docs/`               | README 引用的截图                                          |
| `.ref/` `.prototype/` | 本地参考：模板 clone、重写前的静态页（都不入库）           |
