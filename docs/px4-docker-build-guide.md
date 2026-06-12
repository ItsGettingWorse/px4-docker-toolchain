# PX4 Docker 编译环境 — 技术说明

> **项目定位**：在 Windows 上通过 Docker 容器编译 PX4 无人机固件。源码存于主机，编译工具链运行于容器，两者通过 volume 挂载双向同步。

---

## 一、架构设计

```
你的 Windows 主机                             Docker 容器 (Ubuntu 22.04)
┌─────────────────────────────────┐          ┌──────────────────────────────┐
│ D:\code\                         │          │                              │
│   ├── Px4\                       │  volume  │  /root/PX4-Autopilot         │
│   │   ├── .git/          ← 仓库   │ ←─────→ │    ↑ 编译产物自动写回主机     │
│   │   ├── src/            ← 源码  │          │                              │
│   │   ├── boards/         ← 配置  │          │  工具链：                     │
│   │   ├── build/          ← 产物  │          │  - gcc/g++ 11.4              │
│   │   └── platforms/      ← 子模块│          │  - arm-none-eabi-gcc 9-2020  │
│   │                               │          │  - cmake / ninja / make       │
│   └── DockerPx4\                 │          │  - Python 3.10                │
│       ├── Dockerfile              │          │                              │
│       ├── docker-compose.yml      │          └──────────────────────────────┘
│       └── build.ps1               │
└─────────────────────────────────┘
```

**核心原则**：

| 在哪 | 做什么 |
|------|--------|
| **主机**（Windows） | Git 管理、VS Code 编辑代码、commit/push |
| **容器**（Ubuntu） | 仅编译，不存源码，不含 Git 仓库 |
| **挂载** | `D:\code\Px4` ↔ `/root/PX4-Autopilot`，双向同步 |

---

## 二、环境要求

| 项目 | 要求 |
|------|------|
| 操作系统 | Windows 10 / 11 |
| Docker | Docker Desktop（**需保持运行**，任务栏图标为绿色） |
| Git | 已安装，用于管理 PX4 源码 |
| 内存 | ≥ 8GB（编译 PX4 较吃内存） |
| 磁盘 | ≥ 30GB 空闲空间 |
| 网络 | 能正常访问 GitHub（首次需下载约 1.2GB） |

---

## 三、快速开始

### 3.1 安装 Docker Desktop

1. 从 <https://www.docker.com/products/docker-desktop/> 下载安装程序
2. 默认选项安装，完成后**重启电脑**
3. 启动 Docker Desktop，等待左下角状态变为绿色的 **"Engine running"**
4. 弹出登录页面可直接关闭，无需注册

### 3.2 克隆 PX4 源码

```powershell
mkdir D:\code\Px4
cd D:\code\Px4
git clone --depth 1 -b v1.14.0 https://github.com/PX4/PX4-Autopilot.git .
git submodule update --init --recursive --depth 1
```

> 源码约 200MB + submodule 约 1GB，预计 10-20 分钟。

### 3.3 拉取 NuttX 子模块 Tags

`--depth 1` 浅克隆不含 git tags，NuttX 子模块需要 tags 来确定版本号：

```powershell
cd D:\code\Px4\platforms\nuttx\NuttX\nuttx
git fetch --tags
cd D:\code\Px4
```

> 如果遇到 `IndexError: list index out of range` 编译错误，说明此步骤被遗漏。

### 3.4 构建 Docker 编译镜像

```powershell
cd D:\code\DockerPx4
.\build.ps1 build
```

> 首次构建约 15-30 分钟，镜像大小约 3.4GB。如果 PowerShell 禁止执行脚本，直接用 `docker compose build` 替代。

**Dockerfile 分层架构**（3 层，每层独立缓存）：

| 层 | 内容 | 重建条件 |
|----|------|---------|
| Layer 1 | `apt install` 基础包（git、sudo、wget、dos2unix 等） | 几乎从不重建 |
| Layer 2 | `wget` 下载 `ubuntu.sh` + `requirements.txt` 并安装工具链 | 仅改 PX4 版本号时 |
| Layer 3 | 修复 ARM GCC PATH + 清理临时文件 | 修改清理逻辑时 |

> 不含 PX4 源码，下载量约 20KB（仅两个脚本），相比把整个仓库打进镜像的方案减少了 200MB+ 的传输量。

### 3.5 固化镜像（推荐）

构建成功后，将镜像打上版本标签，后续启动秒开：

```powershell
.\build.ps1 image
```

然后编辑 `docker-compose.yml`：注释掉 `build:` 段，取消注释 `image: px4-toolchain:v1.14.0`。

```yaml
# 方案一：首次构建时使用
# build:
#   context: .
#   dockerfile: Dockerfile

# 方案二：固化后日常使用（秒启动）
image: px4-toolchain:v1.14.0
```

### 3.6 首次编译

```powershell
.\build.ps1 run
```

进入容器后，先修复 Windows 换行符问题，再编译：

```bash
# 修复 CRLF 换行符（Windows Git 默认行为导致）
find /root/PX4-Autopilot -type f \( -name '*.sh' -o -name '*.mk' -o -name '*.py' -o -name '*.cmake' -o -name 'Makefile' -o -name '*.bash' \) -exec dos2unix -q {} \;

# 编译 Pixhawk 4 固件
make px4_fmu-v5_default
```

编译产物自动写入 `D:\code\Px4\build\px4_fmu-v5_default\px4_fmu-v5_default.px4`。

---

## 四、日常工作流

```
┌──────────┐     ┌──────────┐     ┌──────────┐     ┌──────────┐
│ 改代码    │ ──→ │ 进容器    │ ──→ │ make     │ ──→ │ 拿产物    │
│ (VS Code) │     │ (ps1 run) │     │ (容器内)  │     │ (build/) │
└──────────┘     └──────────┘     └──────────┘     └──────────┘
     ↑                                                  │
     └──────────── Git commit / push ←─────────────────┘
```

**日常循环**：

1. 在 VS Code 中修改 `D:\code\Px4\src\...`
2. `.\build.ps1 run` 进入容器
3. `make px4_fmu-v5_default` 编译
4. `exit` 退出容器，固件在 `D:\code\Px4\build\` 中
5. `git commit` 提交修改

> 容器支持增量编译，只改代码不改工具链时，`make` 仅编译变更文件。

---

## 五、编译目标参考

```bash
make px4_fmu-v5_default       # Pixhawk 4 / Pixhawk 4 Mini
make px4_fmu-v5x_default      # Pixhawk 5X
make px4_sitl_default          # SITL 仿真（本机测试）
make cuav_x7pro_default        # CUAV V5+
make list_config_targets       # 查看所有支持的目标
```

编译产物路径：`build/<目标名>/<目标名>.px4`

---

## 六、编译清理策略

```bash
# 1. 增量编译（最快，日常使用）
make px4_fmu-v5_default

# 2. 清理中间产物（改了头文件或大量文件时）
make clean && make px4_fmu-v5_default

# 3. 彻底重建（cmake 缓存损坏时）
rm -rf build/px4_fmu-v5_default && make px4_fmu-v5_default

# ❌ 不要用 make distclean —— 会删除所有 submodule！
```

| 类比 | 命令 | 效果 |
|------|------|------|
| 扫地 | `make clean` | 清中间产物，保留 cmake 缓存 |
| 拆了重建 | `rm -rf build/` | 清整个构建目录 |
| 拆房还拔树 | `make distclean` | 连 submodule 一起删，**不要用** |

---

## 七、配置说明

### 7.1 修改挂载路径

如需更换主机上的 PX4 仓库路径，只需修改 `docker-compose.yml` 中的 `volumes` 配置项：

```yaml
# docker-compose.yml
volumes:
  - ../Px4:/root/PX4-Autopilot       # 默认：D:\code\Px4
  # 切换到其他路径：
  # - ../Px4_Test:/root/PX4-Autopilot      # D:\code\Px4_Test
  # - D:/code/MyPx4:/root/PX4-Autopilot    # 绝对路径（注意正斜杠）
```

> 修改 `volumes` 后**无需重新构建镜像**，容器启动时自动挂载新路径。

### 7.2 build.ps1 命令

| 命令 | 等价于 | 作用 |
|------|--------|------|
| `.\build.ps1 build` | `docker compose build` | 从 Dockerfile 构建环境 |
| `.\build.ps1 image` | `docker compose build` + `docker tag` | 构建并固化镜像 |
| `.\build.ps1 run` | `docker compose run --rm px4-dev` | 进入编译环境 |
| `.\build.ps1 shell` | `docker exec -it px4-dev bash` | 连接已在运行的容器 |

### 7.3 项目文件结构

```
D:\code\DockerPx4\
├── Dockerfile              # 镜像构建定义（3 层分层缓存）
├── docker-compose.yml      # 容器配置（挂载、共享内存、镜像引用）
├── build.ps1               # 一键脚本（build/run/shell/image）
├── README.md               # 入门说明书
└── docs/
    ├── px4-docker-build-guide.md          ← 本文档（技术说明）
    ├── route-a-host-repo-docker-build.md  # 技术路线 A 详细文档
    └── route-b-full-docker.md             # 技术路线 B
```

---

## 八、Submodule 管理

| 操作 | 命令 | 位置 |
|------|------|------|
| 首次下载 | `git submodule update --init --recursive` | 主机 |
| 更新 submodule | `git submodule update --recursive` | 主机 |
| PX4 升级版本 | 主机 `git pull` 后重新 `submodule update` | 主机 |

> submodule 在主机管理，不要通过容器内的 `make distclean` 处理。

---

## 九、常见问题

### 9.1 编译报错 `bash\r: No such file or directory`

**原因**：Windows 主机 clone PX4 时，Git 默认将换行符转为 CRLF（`\r\n`）。挂载到 Linux 容器后，shell 脚本中的 `\r` 导致 bash 解析失败。

**解决**：在容器内执行：
```bash
find /root/PX4-Autopilot -type f \( -name '*.sh' -o -name '*.mk' -o -name '*.py' -o -name '*.cmake' -o -name 'Makefile' -o -name '*.bash' \) -exec dos2unix -q {} \;
```

### 9.2 编译报错 `IndexError: list index out of range`

**报错位置**：`src/lib/version/px_update_git_header.py`

**原因**：浅克隆不含 git tags，NuttX 子模块缺少版本标签。

**解决**：
```powershell
cd D:\code\Px4\platforms\nuttx\NuttX\nuttx
git fetch --tags
```

### 9.3 编译报错 `ninja: error: ... missing and no known rule to make it`

**原因**：cmake 构建缓存损坏。

**解决**：在容器内清除 build 目录后重新编译：
```bash
rm -rf build/px4_fmu-v5_default
make px4_fmu-v5_default
```

### 9.4 PowerShell 脚本执行被禁止

**现象**：`无法加载文件 build.ps1，因为在此系统上禁止运行脚本。`

**解决**（三选一）：
```powershell
# 方案 A：临时绕过（仅当前会话有效）
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass

# 方案 B：直接用 docker 命令替代
docker compose build
docker compose run --rm px4-dev

# 方案 C：永久修改（推荐）
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

### 9.5 Docker 守护进程未运行

**现象**：`failed to connect to the docker API at npipe://...`

**解决**：启动 Docker Desktop，等待任务栏图标变为绿色。

### 9.6 编译到一半被 Killed / 内存不足

Docker Desktop 分配内存不足。在 Docker Desktop 设置中将内存调整为 ≥ 4GB。

### 9.7 网络下载慢 / 超时

国内访问 GitHub 不稳定，属正常现象。科学上网后重试即可，Docker 构建支持断点续传。

### 9.8 子模块克隆失败

```powershell
cd D:\code\Px4
git submodule update --init --recursive    # 整体重试
# 或单独重试某个子模块：
git submodule update --init -- platforms/nuttx/NuttX/nuttx
```

### 9.9 磁盘空间不足

```powershell
docker system prune -a    # 清理所有不用的镜像和缓存
```

---

## 附录：速查表

| 操作 | 命令 |
|------|------|
| 首次构建环境 | `docker compose build` |
| 构建并固化镜像 | `.\build.ps1 image` |
| 进入编译环境 | `.\build.ps1 run` |
| 连接运行中的容器 | `docker exec -it px4-dev bash` |
| 编译 Pixhawk 4 | `make px4_fmu-v5_default` |
| 编译 SITL 仿真 | `make px4_sitl_default` |
| 查看所有飞控型号 | `make list_config_targets` |
| 增量编译 | `make px4_fmu-v5_default` |
| 清理后重编译 | `make clean && make px4_fmu-v5_default` |
| 彻底重建 | `rm -rf build/目标名 && make 目标名` |
| 退出容器 | `exit` |
| 清理 Docker 空间 | `docker system prune -a` |
| 重新构建（无缓存） | `docker compose build --no-cache` |
