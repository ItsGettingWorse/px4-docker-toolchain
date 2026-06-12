# 技术路线 A：主机 Git 仓库 + Docker 编译环境

> **核心思想**：源码在主机上管理，编译工具链交给 Docker 容器。你改代码、你 Git 提交，容器只管编译。

---

## 一、架构图

```
你的 Windows 主机                               Docker 容器
┌─────────────────────────────────┐              ┌──────────────────────────┐
│ D:\code\                         │              │ Ubuntu 22.04              │
│   ├── Px4\                       │              │                           │
│   │   ├── .git/          ← Git 仓库              │  编译工具链：              │
│   │   ├── src/            ← 你在这里改代码        │  - gcc / g++ (11.4)      │
│   │   ├── boards/         ← 飞控配置             │  - arm-none-eabi-gcc     │
│   │   ├── Tools/          ← 工具脚本             │  - cmake / ninja / make  │
│   │   ├── build/          ← 编译产物（自动写回）  │  - Python 3.10           │
│   │   └── ...submodule... ← 子模块               │                           │
│   │                                              │  /root/PX4-Autopilot      │
│   └── DockerPx4\                 │              │    ↑ volume 挂载映射       │
│       ├── Dockerfile              │              └──────────────────────────┘
│       ├── docker-compose.yml      │
│       └── build.ps1               │
└─────────────────────────────────┘
```

**挂载关系**：`D:\code\Px4` ←→ `/root/PX4-Autopilot`（双向同步，编译产物直接写回主机）

---

## 二、适用场景

| 场景 | 适用性 |
|------|--------|
| **日常 PX4 开发**（改代码→编译→调试） | ✅ 最佳 |
| 频繁修改源码并用 Git 管理版本 | ✅ 最佳 |
| 团队协作，代码需要 Git 推送/拉取 | ✅ 最佳 |
| 在 Windows 上用 VS Code 编辑代码 | ✅ 最佳 |
| 只想偶尔编译一次，不开发 | ⚠️ 可以但繁琐 |
| CI/CD 自动化构建 | ❌ 不适合 |

---

## 三、搭建步骤

### 3.1 前置条件

- Windows 10/11 + Docker Desktop（**确保 Docker Desktop 正在运行**，任务栏图标为绿色）
- 主机已安装 Git（用于管理 PX4 源码）

### 3.2 克隆 PX4 源码到主机

```powershell
mkdir D:\code\Px4
cd D:\code\Px4
git clone --depth 1 -b v1.14.0 https://github.com/PX4/PX4-Autopilot.git .
git submodule update --init --recursive --depth 1
```

> 源码约 200MB + submodule 约 1GB，一次性下载。

### 3.3 构建 Docker 编译镜像

```powershell
cd D:\code\DockerPx4
.\build.ps1 build
```

**Dockerfile 核心逻辑**（3 层架构）：

| 层 | 内容 | 缓存策略 |
|----|------|---------|
| Layer 1 | `apt install` 基础包 | 几乎永久缓存 |
| Layer 2 | `wget` 下载 `ubuntu.sh` + `requirements.txt` 并执行 | 仅改 PX4 版本号时重建 |
| Layer 3 | 清理临时文件 | 修改清理逻辑时重建 |

> 镜像大小约 3.4GB。与旧方案（git clone 整个 PX4 仓库到镜像）相比，**下载量从 200MB 降至 20KB**。

### 3.4 固化镜像

```powershell
.\build.ps1 image
```

生成 `px4-toolchain:v1.14.0` 标签，后续启动秒开。

### 3.5 进入环境编译

```powershell
.\build.ps1 run
```

进入容器后在 `/root/PX4-Autopilot` 目录下直接 `make`：

```bash
make px4_fmu-v5_default      # 编译 Pixhawk 4
make px4_sitl_default         # 编译 SITL 仿真
make list_config_targets      # 查看所有目标
```

---

## 四、工作流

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
4. `exit` 退出，固件在 `D:\code\Px4\build\` 中
5. `git commit` 提交修改

---

## 五、优势

| 优势 | 说明 |
|------|------|
| **源码在本地** | 直接用 Windows 工具（VS Code、Git GUI）管理代码 |
| **Git 操作方便** | commit、branch、diff 都在 Windows 上完成 |
| **镜像轻量** | 不含 PX4 源码，仅工具链（3.4GB vs 5GB+） |
| **增量编译** | 只改代码不改工具链时，`make` 只编译变更文件 |
| **多项目复用** | 同一个镜像可挂载不同的 PX4 版本目录 |
| **环境隔离** | 工具链在容器内，不污染主机环境 |

---

## 六、注意事项

### 编译清理策略

```bash
# 1. 增量编译（最快，日常使用）
make px4_fmu-v5_default

# 2. 清理中间产物（改了头文件后）
make clean && make px4_fmu-v5_default

# 3. 彻底重建（cmake 缓存损坏时）
rm -rf build/px4_fmu-v5_default && make px4_fmu-v5_default

# ❌ 不要用 make distclean —— 会删除所有 submodule！
```

### Submodule 管理

| 操作 | 命令 | 位置 |
|------|------|------|
| 首次下载 | `git submodule update --init --recursive` | 主机 |
| 更新 submodule | `git submodule update --recursive` | 主机 |
| PX4 升级版本 | 主机 git pull 后重新 submodule update | 主机 |

> submodule 在主机（`D:\code\Px4`）管理，不要通过容器 `make distclean` 处理。

### 修改挂载路径

默认情况下，容器通过 volume 将主机的 PX4 目录挂载到容器内 `/root/PX4-Autopilot`。如需更换主机上的 PX4 仓库路径，只需修改 `docker-compose.yml` 中的 `volumes` 配置项：

```yaml
# docker-compose.yml
volumes:
  - ../Px4:/root/PX4-Autopilot       # 默认：D:\code\Px4
  # 修改为例：D:\code\Px4_Test
  # - ../Px4_Test:/root/PX4-Autopilot
```

**路径规则**：
- `../Px4` 是相对于 `docker-compose.yml` 所在目录（`D:\code\DockerPx4`）的相对路径，即映射到 `D:\code\Px4`
- `../Px4_Test` 映射到 `D:\code\Px4_Test`
- 也可以用 Windows 绝对路径：`D:/code/MyPx4:/root/PX4-Autopilot`（注意用正斜杠 `/`）

**示例**：从默认路径切换到 `D:\code\Px4_Test`

```powershell
# 1. 确保新路径下已有 PX4 源码（否则先 clone）
# 2. 编辑 docker-compose.yml，修改 volumes 行
#    ../Px4:/root/PX4-Autopilot  →  ../Px4_Test:/root/PX4-Autopilot
# 3. 重新进入容器
docker compose run --rm px4-dev
```

> 修改 `volumes` 后**无需重新构建镜像**，容器启动时会自动挂载新路径。

---

## 七、文件结构

```
D:\code\DockerPx4\
├── Dockerfile              # 镜像构建定义
├── docker-compose.yml      # 容器配置（挂载、端口、共享内存）
├── build.ps1               # 一键脚本（build/run/shell/image）
├── README.md               # 小白说明书
└── docs/
    ├── route-a-host-repo-docker-build.md   ← 本文档
    └── route-b-full-docker.md              # 技术路线 B
```

---

## 八、首次编译常见问题与解决

### 8.1 问题一：`bash\r: No such file or directory`

**原因**：Windows 主机 clone PX4 时，Git 默认 `core.autocrlf=true` 会将换行符转为 CRLF（`\r\n`）。通过 volume 挂载到 Linux 容器后，shell 脚本中的 `\r` 导致 bash 解析失败。

**解决**：在容器内用 `dos2unix` 批量修复：

```bash
# 进入容器后执行
find /root/PX4-Autopilot -type f \( -name '*.sh' -o -name '*.mk' -o -name '*.py' -o -name '*.cmake' -o -name 'Makefile' -o -name '*.bash' \) -exec dos2unix -q {} \;
```

> `dos2unix` 已内置在 Dockerfile Layer 1 中。执行后即生效，无需重启容器。

### 8.2 问题二：`IndexError: list index out of range`（NuttX 版本标签缺失）

**报错位置**：`src/lib/version/px_update_git_header.py` 第 153 行

**原因**：`git clone --depth 1` 浅克隆不会下载 git tags。该脚本需要 NuttX 子模块中的 `nuttx-X.Y.Z` 标签来确定版本号。

**解决**：在主机端为 NuttX 子模块拉取 tags：

```powershell
cd D:\code\Px4\platforms\nuttx\NuttX\nuttx
git fetch --tags
```

### 8.3 问题三：ARM GCC 不在 PATH 中

**原因**：PX4 的 `ubuntu.sh` 脚本将 ARM GCC 安装到 `/opt/gcc-arm-none-eabi-9-2020-q2-update/bin/`，但通过 `RUN` 指令执行的 `export PATH` 不会持久化到最终镜像。

**解决**：已在 Dockerfile Layer 3 中通过 `ENV PATH` 显式设置，无需手动处理。

### 8.4 问题四：PowerShell 脚本执行被禁止

**现象**：运行 `.\build.ps1 build` 时报错：
```
无法加载文件 D:\code\DockerPx4\build.ps1，因为在此系统上禁止运行脚本。
```

**原因**：Windows 默认 PowerShell 执行策略为 `Restricted`，禁止运行任何 `.ps1` 脚本。

**解决**（三选一）：

```powershell
# 方案 A：临时绕过（仅当前会话有效）
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\build.ps1 build

# 方案 B：直接用 docker 命令替代
docker compose build        # 等同于 .\build.ps1 build
docker compose run --rm px4-dev   # 等同于 .\build.ps1 run

# 方案 C：永久修改（推荐开发者）
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

### 8.5 问题五：Docker 守护进程未运行

**现象**：`docker compose build` 报错：
```
failed to connect to the docker API at npipe:////./pipe/dockerDesktopLinuxEngine
```

**原因**：Docker Desktop 虽然已安装，但未启动（任务栏图标为灰色/红色）。

**解决**：从开始菜单或任务栏启动 Docker Desktop，等待图标变为绿色后再执行构建命令。

### 8.6 完整「从零到编译成功」流程

```powershell
# 1. 克隆 PX4 源码
mkdir D:\code\Px4
cd D:\code\Px4
git clone --depth 1 -b v1.14.0 https://github.com/PX4/PX4-Autopilot.git .
git submodule update --init --recursive --depth 1

# 2. 拉取 NuttX 子模块 tags（浅克隆缺失）
cd platforms\nuttx\NuttX\nuttx
git fetch --tags
cd D:\code\Px4

# 3. 构建 Docker 镜像
cd D:\code\DockerPx4
.\build.ps1 build

# 4. 进入容器
.\build.ps1 run

# 5. 在容器内修复 CRLF + 编译
find /root/PX4-Autopilot -type f \( -name '*.sh' -o -name '*.mk' -o -name '*.py' -o -name '*.cmake' -o -name 'Makefile' -o -name '*.bash' \) -exec dos2unix -q {} \;
make px4_fmu-v5_default
```

> 编译产物自动写入 `D:\code\Px4\build\px4_fmu-v5_default\`。
