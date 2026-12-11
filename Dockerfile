# 运行时基础镜像：默认 gcr.io 的 distroless static。国内网络拉不动 gcr.io 时改用镜像代理：
#   --build-arg RUNTIME_IMAGE=m.daocloud.io/gcr.io/distroless/static-debian13
# 该代理只在国内可用（海外出口会 503），CI 在 GitHub Actions 上跑，不用覆盖。
ARG RUNTIME_IMAGE=gcr.io/distroless/static-debian13

# ==========================================
# 第一阶段：构建前端
# ==========================================
FROM --platform=$BUILDPLATFORM node:26.15.0-alpine AS frontend

# 与 frontend/package.json 的 packageManager、CI 里的 pnpm 版本保持一致
RUN npm install -g pnpm@12.28.0

WORKDIR /build/frontend

COPY frontend/package.json frontend/pnpm-lock.yaml ./
RUN pnpm install --frozen-lockfile

COPY frontend/ ./
RUN pnpm build

# ==========================================
# 第二阶段：构建 Go 二进制
# ==========================================
FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine AS builder

ARG TARGETOS
ARG TARGETARCH
# 构建时注入的版本号，启动日志里可见；不传时是 dev
ARG VERSION=dev

# CGO_ENABLED=0：纯静态链接，运行时不需要 libc
ENV CGO_ENABLED=0

# Go 模块代理：默认走国内镜像（海外构建可用 --build-arg GOPROXY=https://proxy.golang.org,direct 覆盖）
ARG GOPROXY=https://goproxy.cn,direct
ENV GOPROXY=${GOPROXY}

WORKDIR /build

COPY go.* ./
RUN go mod download

COPY . .
COPY --from=frontend /build/frontend/dist ./frontend/dist

# -ldflags="-w -s"：移除调试信息与符号表，明显减小二进制
# -trimpath 从编译后的可执行文件中移除所有本地文件系统路径，以生成可复现的构建结果
RUN GOOS=${TARGETOS} GOARCH=${TARGETARCH} \
    go build -ldflags="-w -s -X main.version=${VERSION}" -trimpath -o app.bin .

# ==========================================
# 第三阶段：运行
# ==========================================
# distroless static（Debian 13）：只含运行所需的 ca-certificates、tzdata 与 passwd，
# 没有 shell、包管理器与调试工具；根文件系统只读时也能跑。
# 镜像不声明 USER：运行身份（uid/gid）统一由编排层决定 —— k8s 用 securityContext
# 的 runAsUser / runAsGroup，rootless Quadlet 由 podman 把容器内 root 映射成宿主非特权用户。
FROM ${RUNTIME_IMAGE}

WORKDIR /app

# 运行时只有这一个二进制：前端产物已经 go:embed 进去，frontend/ 整个不进最终镜像
COPY --from=builder /build/app.bin .

EXPOSE 8080

ENTRYPOINT ["./app.bin"]
