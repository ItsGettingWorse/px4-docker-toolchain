# 技术路线 B：仓库和编译全在 Docker 环境

> **核心思想**：PX4 源码也在 Docker 镜像内部，真正的一键启动、开箱即用。主机不需要安装 Git，不需要管理 submodule。

---

## 一、架构图

```
你的 Windows 主机                            Docker 容器
┌─────────────────────────┐                  ┌──────────────────────────────┐
│ D:\code\DockerPx4\       │                  │ Ubuntu 22.04                  │
│   ├── Dockerfile          │                  │                               │
│   ├── docker-compose.yml  │                  │ /root/PX4-Autopilot/          │
│   └── build.ps1           │                  │   ├── .git/       ← Git 仓库   │
│                           │                  │   ├── src/        ← 源码       │
│   (主机只放 Docker 配置)   │                  │   ├── boards/     ← 飞控配置   │
│                           │                  │   ├── build/      ← 编译产物   │
│   编译产物通过 volume       │                  │   └── ...submodule...        │
│   或 docker cp 导出        │                  │                               │
└─────────────────────────┘                  │  编译工具链（同路线A）：          │
                                              │  - gcc / arm-none-eabi-gcc     │
                                              │  - cmake / ninja / make        │
                                              │  - Python 3.10                 │
                                              └──────────────────────────────┘
```

**关键区别**：PX4 源码在镜像构建时通过 `git clone` 写入，不再依赖主机目录。

---

## 二、适用场景

| 场景 | 适用性 |
|------|--------|
| **CI/CD 自动化构建** | ✅ 最佳 |
| 一次编译不需要改代码 | ✅ 最佳 |
| Docker 新手，不想折腾主机环境 | ✅ 最佳 |
| 批量编译不同 PX4 版本 | ✅ 最佳 |
| **日常 PX4 开发**（频繁改代码） | ❌ 不适合 |
| 需要 Git 管理代码版本 | ❌ 不适合 |
| 团队协作开发 | ❌ 不适合 |

---

## 三、搭建步骤

### 3.1 前置条件

- Windows 10/11 + Docker Desktop
- **不需要**主机安装 Git

### 3.2 Dockerfile（路线 B 版本）

```dockerfile
FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV LANG=C.UTF-8
ENV TZ=Asia/Shanghai

# ===== Layer 1: 基础工具 =====
RUN apt-get update && apt-get install -y --no-install-recommends \
    git wget sudo ca-certificates make \
    && rm -rf /var/lib/apt/lists/*

# ===== Layer 2: 克隆 PX4 源码 =====
WORKDIR /root
RUN git clone --depth 1 -b v1.14.0 \
        https://github.com/PX4/PX4-Autopilot.git /root/PX4-Autopilot \
    && cd /root/PX4-Autopilot \
    && git submodule update --init --recursive

# ===== Layer 3: 安装编译工具链 =====
WORKDIR /root/PX4-Autopilot
RUN bash ./Tools/setup/ubuntu.sh --no-sim-tools \
    && rm -rf /var/lib/apt/lists/*

# ===== Layer 4: 清理 =====
RUN apt-get clean && rm -rf /tmp/* /var/tmp/*

WORKDIR /root/PX4-Autopilot
CMD ["/bin/bash"]
```

**分层说明**：

| 层 | 内容 | 大小估算 | 缓存策略 |
|----|------|---------|---------|
| Layer 1 | apt 基础包 | ~200MB | 几乎永久缓存 |
| Layer 2 | git clone PX4 + submodule | ~2GB | 改版本号时重建 |
| Layer 3 | 运行 ubuntu.sh 安装工具链 | ~2GB | 前两层变化时重建 |
| Layer 4 | 清理 | — | 修改清理逻辑时重建 |

> 镜像总大小约 **4.5~5GB**，比路线 A 大约 1~1.5GB（多了源码和 submodule）。

### 3.3 docker-compose.yml（简化版）

```yaml
services:
  px4-dev:
    build:
      context: .
      dockerfile: Dockerfile
    image: px4-full:v1.14.0
    container_name: px4-dev
    stdin_open: true
    tty: true
    shm_size: '4g'
    # 不需要 volume 挂载源码！
    # 如需导出编译产物，挂载 build 目录：
    volumes:
      - ./output:/root/PX4-Autopilot/build
    working_dir: /root/PX4-Autopilot
```

### 3.4 构建镜像

```powershell
cd D:\code\DockerPx4
docker compose build
docker tag px4-full:latest px4-full:v1.14.0
```

> ⏱ 首次构建约 30~60 分钟（需下载 PX4 源码 + submodule + 工具链）。

### 3.5 编译

```powershell
# 方式一：执行单次编译
docker compose run --rm px4-dev make px4_fmu-v5_default

# 方式二：进入交互式环境
docker compose run --rm px4-dev bash
# 然后在容器内：
make px4_sitl_default
make px4_fmu-v5_default
```

---

## 四、工作流

```
┌──────────┐     ┌──────────┐     ┌──────────┐
│ 构建镜像   │ ──→ │ 进容器    │ ──→ │ make     │
│ (一次性)   │     │          │     │          │
└──────────┘     └──────────┘     └──────────┘
                                          │
                                    ┌─────┴─────┐
                                    │ 导出产物    │
                                    │ (volume /  │
                                    │  cp)       │
                                    └───────────┘
```

**如果需要修改代码**：
1. 在容器内 `vim` 或 `nano` 修改（体验差）
2. 或者把源码目录挂载出来编辑（那就变成路线 A 了）
3. 修改后 `git commit` 也在容器内操作

---

## 五、两者对比

| 维度 | 路线 A（主机仓库） | 路线 B（全 Docker） |
|------|-------------------|---------------------|
| **源码位置** | 主机 `D:\code\Px4` | 容器内 `/root/PX4-Autopilot` |
| **镜像大小** | ~3.4GB | ~5GB |
| **首次构建时间** | ~15 分钟 | ~30-60 分钟 |
| **主机依赖** | 需要 Git | 不需要 Git |
| **代码编辑** | VS Code（丝滑） | vim/nano（容器内） |
| **Git 操作** | 主机（方便） | 容器内（不便） |
| **增量编译** | ✅ 代码变化只重编变更 | ✅ 同上 |
| **重装系统后** | 源码在主机，直接复用 | 镜像包含源码，docker save 备份 |
| **CI/CD 集成** | 需要先 git clone | 镜像自包含，即拉即用 |
| **多版本管理** | 主机多目录 | 多镜像 TAG |
| **团队共享** | 共享 Dockerfile，各自 clone | 共享镜像，直接 docker pull |
| **submodule 管理** | 主机上手动管理 | 镜像构建时自动处理 |

---

## 六、选择建议

```
你主要做什么？
│
├── 日常开发，频繁改代码 ───→ 路线 A ★ 推荐
│   （用 VS Code 编辑，Git 管理版本）
│
├── CI/CD 自动化构建 ────────→ 路线 B ★ 推荐
│   （自包含镜像，无外部依赖）
│
├── 只想编译一次拿固件 ──────→ 路线 B
│   （省去主机上 clone 的步骤）
│
└── 需要编译多个 PX4 版本 ──→ 路线 A 或 B 均可
    （A：多目录挂载；B：多镜像 TAG）
```

---

## 七、路线 B 的注意事项

### 7.1 编译产物导出

```bash
# 方式一：volume 挂载（推荐）
# 在 docker-compose.yml 中配置：
volumes:
  - ./output:/root/PX4-Autopilot/build

# 方式二：docker cp
docker cp px4-dev:/root/PX4-Autopilot/build/px4_fmu-v5_default/px4_fmu-v5_default.px4 .

# 方式三：在容器内用 Git
# 如果容器挂载了主机目录，可以 git push 到远程
```

### 7.2 更新 PX4 版本

```bash
# 修改 Dockerfile 中的版本号，重新构建
# Layer 1 命中缓存，Layer 2+ 重建
docker compose build --no-cache
docker tag px4-full:latest px4-full:v1.15.0
```

### 7.3 镜像备份

```bash
# 导出镜像（跨机器迁移）
docker save px4-full:v1.14.0 | gzip > px4-full-v1.14.0.tar.gz

# 导入镜像
docker load < px4-full-v1.14.0.tar.gz
```

---

## 八、文件结构（路线 B 版）

```
D:\code\DockerPx4\
├── Dockerfile              # 含 git clone PX4 的版本
├── docker-compose.yml      # 无需 volume 挂载源码
├── build.ps1               # 构建脚本
├── output/                 # 编译产物（volume 挂载）
├── README.md
└── docs/
    ├── route-a-host-repo-docker-build.md
    └── route-b-full-docker.md      ← 本文档
```
