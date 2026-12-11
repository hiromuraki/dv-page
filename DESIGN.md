# DESIGN

Daveny 的个人主页：一屏封面 + 一屏备案信息。后端托管前端产物，并提供「人」（名字 + 头像）与「站点」（备案、版权、语言）两组事实。

## 1. 页面

单页两屏，整屏平移切换（滚轮 / 方向键 / 触屏上下滑 / 点提示按钮）：

| 屏 | 内容                                                                     |
| -- | ------------------------------------------------------------------------ |
| 1  | 背景图 + 遮罩 + 头像 + 轴线 + 名字逐字打出（打字光标常驻闪烁）；右上角语言切换 |
| 2  | 浅色渐变面板（预留内容位）+ 底部备案条（ICP 链接 / 版权）                |

- 首屏入场顺序：遮罩淡入 → 轴线展开 → 头像与身份错峰进入 → 玻璃层泛起 → 名字逐字打出；语言按钮与底部提示同一套玻璃质感，稍晚一点淡入。
- 语言按钮上的文字是**当前语言**（`中文` / `English`），配一个小地球图标表示它可点；点击切到另一种并记进 `localStorage.lang`，只有悬停提示与 `aria-label` 才写「切到另一种语言」这个动作。
- 两种语言名叠在同一格 grid 里、只显示当前那份，所以按钮宽度按最长的那份定死（桌面 100.39px、移动 91.84px），行高也取字号本身：切换语言时按钮的宽高与位置零抖动。
- 切屏有约 0.9s 过渡锁，避免连续滚动跳过一整屏。
- `prefers-reduced-motion: reduce` 时关掉全部动画与过渡，直接给出终态。
- 页面文案（标题、头像 alt、提示语、语言按钮、备案条）走前端语言文件 `frontend/i18n/*.lang`，不硬编码；名字、备案与版权年份来自 `/api/profile`，头像来自 `/api/avatar`。

## 2. 接口

| 方法 | 路径           | 说明                                                                            |
| ---- | -------------- | ------------------------------------------------------------------------------- |
| GET  | `/api/profile` | 主页的事实：`{name, site:{icp, icpUrl, copyrightYear}, lang}`（约 134 B）        |
| GET  | `/api/avatar`  | 头像原图（二进制流），带 `Content-Type` / `ETag` / `Accept-Ranges`               |
| GET  | `/livez`       | 进程存活；不查依赖、不记日志                                                    |
| GET  | `/readyz`      | 就绪；支持 `?token=`，每次调用记一条审计日志                                    |
| GET  | `/*`           | 前端静态文件；带内容哈希的 `assets/` 长缓存，其余 `no-cache`                    |

- `SITE_ICP` 这类配置没有构建期替换：前端产物是 Vite 打出来的静态文件，后端启动时读环境变量、放进档案，页面运行时从 `/api/profile` 取 `site.icp` 渲染页脚。
- 头像在启动时读进内存一次（`AVATAR_FILE`，不设置就用随二进制发布的内置图），内容是原始字节 + 启动时嗅探的 `Content-Type` + 内容摘要算出的 ETag。
- 头像做成二进制资源而不是 JSON 字段：base64 会把 483 KiB 撑成 645 KiB，还要让每个在途响应各持一块 `encoding/json` 的编码缓冲。拆开之后页面就是普通的 `<img src="/api/avatar">`，服务端只做一次 `http.ServeContent`（顺带白拿 Range 与 304）。
- 两个接口各有各的缓存：`/api/profile` 的 ETag 覆盖名字与站点事实，`/api/avatar` 的 ETag 覆盖图片内容，都是 `Cache-Control: public, max-age=86400`；换图不会让档案缓存失效，改备案也不会让图片重下。
- 语言协商：`?lang=` 优先，其次 `Accept-Language`（按 q 值），都不认识就用 `zh-cn`；两种语言标识固定为 `zh-cn` 与 `en-us`。
- 应用层错误响应统一为 `{"code": "…", "detail": "…"}`（`ServeContent` 自行产生的 304/206/412/416 例外）：`code` 是业务错误码（`NOT_FOUND` / `METHOD_NOT_ALLOWED` / `TOO_MANY_REQUESTS` / `UNAUTHORIZED` / `UNAVAILABLE` / `INTERNAL`），`detail` 按 `Accept-Language` 渲染；响应头带 `Content-Language` 与 `Vary: Accept-Language`；文案键只进日志，不随响应发出。
- 非 GET/HEAD 一律 405（带 `Allow: GET, HEAD`）；`/readyz` 的 token 不匹配 401（带 `WWW-Authenticate: Bearer`）；在途请求超过所属分组的上限时 503（带 `Retry-After`）；未就绪 503，原因只进日志。
- 看起来像导航的路径（无扩展名）回退到 `index.html`；缺的静态资源与 `/api/` 下不存在的路径都是 404 JSON —— 老客户端不会拿到入口 HTML 当接口成功。
- 前端产物只有占位（干净检出、本机只调接口）时：接口照常，页面 404、`/readyz` 503 —— 起不来的是页面，不是进程。

## 3. 环境变量

| 变量名                   | 默认值                       | 说明                                       |
| ------------------------ | ---------------------------- | ------------------------------------------ |
| `HOST`                   | `0.0.0.0`                    | 监听地址，必须是合法 IP                    |
| `PORT`                   | `8080`                       | 监听端口，1–65535                          |
| `MAX_API_CONCURRENCY`    | `128`                        | 业务接口 `/api/*` 在途上限，1–4096          |
| `MAX_STATIC_CONCURRENCY` | `64`                         | 静态文件在途上限，1–4096                    |
| `READYZ_TOKEN`           | 空                           | 非空时必须是 16–64 位字母 / 数字 / 下划线；Secret 放 `~/.env.dv-page` |
| `TRUSTED_PROXIES`        | `127.0.0.1/32,::1/128`       | 可信反代段，决定是否采信 `X-Forwarded-For` |
| `TZ`                     | 空（运行环境时区）           | 设了必须是可加载的 IANA 地名，否则拒绝启动 |
| `GOMEMLIMIT`             | 空（`~/.env.dv-page` 里给 `48MiB`） | Go 运行时直接读取，应用不解析       |
| `MY_NAME`                | `Daveny`                     | 主页展示的名字（也用作版权署名）           |
| `AVATAR_FILE`            | 空（用内置头像）             | 头像文件路径，启动时读进内存               |
| `SITE_ICP`               | `蜀ICP备2026015939号-1`      | 备案号                                     |
| `SITE_ICP_URL`           | `https://beian.miit.gov.cn/` | 备案号链接，必须是绝对 http(s) URL         |
| `SITE_COPYRIGHT_YEAR`    | 当年                         | 版权年份，必须在 1970–9999 之间            |

配置在启动时一次性校验（fast fail）：名字非空、头像非空且确实是图片（按内容嗅探）、备案号非空、链接合法、年份在 1970–9999、并发上限在 1–4096、`HOST` 是合法 IP、`PORT` 在 1–65535、`TZ` 设了就必须可加载、`READYZ_TOKEN` 符合长度与字符集；`AVATAR_FILE` 指了文件却读不到就直接起不来，不静默降级成内置图。

## 4. 安全模型

- 应用不做 TLS、限流、鉴权，交给反代；只做输入上限与校验（请求体上限 1 MiB、在途请求上限、路径规范化后交给 `fs.FS`）。
- 在途请求上限分成三组独立信号量：业务接口 `/api/*` 默认 `MAX_API_CONCURRENCY=128`，静态文件默认 `MAX_STATIC_CONCURRENCY=64`，`/readyz` 容量固定为 4（它只检查内嵌前端入口，但只给内部探针用）。三组槽位互不挤占——静态文件那 1.7 MB 的背景图刷起来，不会把接口和探针一起挤掉；反过来接口被打满，页面资源与探针照常出。
- 满了立刻 503 + `Retry-After`，不排队：排队只是把内存压力换成延迟，还会把连接堆在网关里。上限的意义是把「内存 ≈ 底噪 + 在途数 × 单响应开销」里的在途数变成常数：头像拆成二进制流之后单响应开销只剩几 KB 的拷贝缓冲，两组名额以内同时打满时的实测峰值约 33 MB，这就是 `Memory=64M` 与 `GOMEMLIMIT=48MiB` 的依据。
- 预算没覆盖的是**连接数**：信号量管的是在途请求，不管连接，每条连接本身要 40–75 KB（压到 1024 条连接时实测 75–95 MB）。连接数限制按分工归反代。
- `/livez` 不设闸：它只是个「进程还在」的廉价应答，必须恒 200；`/readyz` 有独立闸门，被打满时只影响它自己。
- 访问日志一条请求一行 JSON 到 stdout，含 `client_ip`、`timestamp`（RFC 3339，按运行环境时区）、方法、路径（**只记 path，不带 query**，避免 `?token=` 落到日志）、状态码、字节数、耗时、语言；`/livez` 由探针定时打，不记日志。
- 客户端 IP 只在直连对端属于 `TRUSTED_PROXIES` 时才看 `X-Forwarded-For`，并从右往左取第一个不可信的跳，防伪造；没有 XFF 时回退 `X-Real-IP`（同样只在直连对端可信时采信）。
- 所有响应默认带 `X-Content-Type-Options: nosniff`、`Referrer-Policy: no-referrer`、`X-Frame-Options: DENY`，以及一条收紧的 `Content-Security-Policy`（入口 HTML 无内联脚本、无外部引用，脚本与样式都是同源产物）。
- `/readyz` 的 token 用恒定时间比较；`READYZ_TOKEN` 读进内存后立刻从进程环境里抹掉，免得子进程继承这份凭据。
- 应用不写任何文件、不需要卷：读头像用只读 `os.ReadFile`，容器因此可以只读根文件系统并丢弃全部 capabilities；镜像不声明运行用户，身份由编排层指定（k3s 的 `runAsUser` / rootless podman 的容器内 root 映射）。
- 运行时镜像只放一个静态二进制与 `ca-certificates`/`tzdata`。

## 5. 数据

应用没有状态：没有数据库、没有数据目录、没有缓存文件。名字与站点事实来自环境变量，头像来自 `AVATAR_FILE` 或二进制内嵌的那一张，进程起来之后全程只读。三者的变更方式都只是「改配置 → 重启」，无需考虑兼容或迁移。

启动时算好、之后每个请求直接复用的东西只有几份：头像原始字节、嗅探出来的 `Content-Type`、两个 ETag（档案一份、头像一份）。请求路径上没有磁盘 IO，也没有把大对象重新编码一遍。

`/readyz` 因此只断言一件事：内嵌的前端产物里确实有入口文件。本机用占位 dist 只跑接口时，它会如实报未就绪。

换头像有两种方式：挂一个只读文件并把 `AVATAR_FILE` 指过去（重启生效，不用重建镜像），或者替换 `builtin/avatar.jpg` 重新构建（换默认图）。

## 6. 部署

`dv-page.container` 是 Quadlet 单元：普通变量与 Secret 一律从 `~/.env.dv-page`（`EnvironmentFile`）读取，单元里只硬写与反代拓扑绑定的 `TRUSTED_PROXIES`。容器以只读根文件系统、`NoNewPrivileges=true`、丢弃全部 capabilities 运行；运行时镜像是 distroless，没有 wget 这类命令，容器内不放健康检查，探针由编排层用 HTTP 打（k3s 的 liveness 打 `/livez`、readiness 打 `/readyz`）。应用无状态，不挂任何卷。

内存硬顶 64 MB（`Memory=64M`），`~/.env.dv-page` 里的 `GOMEMLIMIT=48MiB` 给 Go 堆一个更低的软顶 —— 留四分之一给栈、GC 元数据这些堆外开销，避免堆打满时 RSS 反而越过硬限被 OOM。

## 7. 构建、测试与发版

- 工具链按精确版本固定：Go 1.27.5（`go.mod` 与镜像）、Node 26.15.0、pnpm 12.28.0（`package.json` 的 `packageManager`、镜像与 CI 三处一致）。
- 前端：`pnpm --dir frontend install --frozen-lockfile` 后 `pnpm --dir frontend build`，产物 `frontend/dist/` 由 `go:embed` 嵌进二进制；镜像在 Node 阶段构建前端，`COPY --from` 交给 Go 阶段，最终镜像里没有 `frontend/`。
- 运行时镜像：`gcr.io/distroless/static-debian13`，只含 `ca-certificates`、`tzdata` 与 `passwd`，没有 shell、包管理器与调试工具；国内网络可用 `--build-arg RUNTIME_IMAGE=m.daocloud.io/gcr.io/distroless/static-debian13` 换镜像源（该代理在海外出口会 503，CI 直接走 gcr.io）。镜像不声明 `USER`，运行身份由编排层指定：k3s 用 `securityContext` 的 `runAsUser: 65534` / `runAsGroup: 65534`，rootless Quadlet 由 podman 把容器内 root 映射成宿主非特权用户。
- 四端交叉编译（`CGO_ENABLED=0`，纯静态）：`dist/app-<os>-<arch>`，`os` 取 linux / windows，`arch` 取 amd64 / arm64；Windows 产物带 `.exe`。
- 时区：应用不预定 `TZ`。为空时沿用运行环境时区（容器里没有 `/etc/localtime` 就是 UTC，Windows 跟随系统时区），非空时启动校验必须是合法 IANA 地名；日志与启动 / 停机时间戳都按运行环境时区输出。
- 版本号：`vYYYY.MM.DD-x`（`x` = 当日第 x 次发版），取自 tag 名或手动输入；构建时以 `-X main.version` 注入，启动日志的 `version` 字段可见，本地直接构建是 `dev`。
- CI：push 到 main 只跑测试（Go 的 gofmt / vet / test 与前端 typecheck / lint / format:check），不构建二进制与镜像。
- 发版：tag 推送触发 Release —— 测试 → 4 个平台 / 架构二进制 + 多架构镜像（版本 tag 与 `latest`，推 GHCR 与 ACR）→ 创建 GitHub Release；补发用工作流手填版本号，只覆盖同名资产。
