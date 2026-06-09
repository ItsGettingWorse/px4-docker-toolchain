# PX4 Docker 编译环境 — 小白说明书

> **一句话说明**：这个项目让你不用折腾 Linux 环境，一键就能编译 PX4 无人机固件。

> 📄 **进阶阅读**：
> - [技术路线 A：主机仓库 + Docker 编译](docs/route-a-host-repo-docker-build.md)（当前方案，适合日常开发）
> - [技术路线 B：全 Docker 环境](docs/route-b-full-docker.md)（仓库也在镜像内，适合 CI/CD）

---

## 一、你需要什么

- 一台 **Windows 电脑**（Windows 10 或 11 均可）
- **8GB 以上内存**（编译 PX4 比较吃内存）
- **30GB 以上空闲磁盘空间**
- **能正常上网**（因为要从网络下载东西）

---

## 二、安装 Docker Desktop

> **什么是 Docker？** 你可以把它理解成一个"轻量级虚拟机"，它能在你的 Windows 上运行一个 Linux 系统，我们在里面编译 PX4。

### 步骤 1：下载

打开浏览器，访问：**https://www.docker.com/products/docker-desktop/**

点击页面上的 **Download for Windows** 按钮，下载安装程序（约 600MB）。

### 步骤 2：安装

1. 双击下载的 `Docker Desktop Installer.exe`
2. 一路点 **"下一步"**，全部保持默认选项即可
3. 安装完成后，**重启电脑**（这一步很重要，不要跳过！）

### 步骤 3：启动

1. 重启后，在桌面或开始菜单找到 **Docker Desktop** 图标，双击打开
2. 首次启动会有一个服务协议，点 **Accept** 同意
3. 等待左下角状态变成绿色的 **"Engine running"**
4. 如果弹出一个推荐登录的页面，直接关掉就行，不需要注册账号


---

## 三、架构说明（先看这个！）

```
你的 Windows 硬盘                         Docker 容器
┌──────────────────────────┐              ┌──────────────────┐
│ D:\code\                 │              │ Ubuntu 22.04     │
│   ├── Px4\               │              │                  │
│   │   (PX4 源码)          │ ←── 映射 ──→ │ 编译工具链       │
│   │   你在这里改代码       │              │ gcc/arm-gcc/...  │
│   │                       │              │                  │
│   └── DockerPx4\          │              └──────────────────┘
│       (Docker 配置文件)    │
└──────────────────────────┘

源码和编译环境是两个独立目录：
- 你在 D:\code\Px4\ 改代码（用 VS Code 或任何编辑器）
- 在 D:\code\DockerPx4\ 执行编译命令
- 容器里编译产物自动写回 D:\code\Px4\build\
```

> **核心思想**：源码和编译环境彻底分离。源码在你硬盘上，你随便改；容器只提供编译工具链，不含源码。

---

## 四、编译 PX4

### 步骤 1：克隆 PX4 源码到本地

按键盘 **`Win + R`**，输入 **`powershell`**，然后：

```powershell
mkdir D:\code\Px4
cd D:\code\Px4
git clone --depth 1 -b v1.14.0 https://github.com/PX4/PX4-Autopilot.git .
git submodule update --init --recursive
```

> **⏱ 下载约 200MB + 子模块约 1GB，10-20 分钟。** 克隆完后 `D:\code\Px4\` 里就是完整 PX4 源码，以后改代码就在这里改。

### 步骤 2：构建编译环境

```powershell
cd D:\code\DockerPx4
.\build.ps1 build
```

这会自动在 Docker 里安装编译工具链（apt 包、Python 依赖、ARM 交叉编译器），**不会把源码放进镜像**。

> **⏱ 约 15-30 分钟，仅首次需要。** Dockerfile 已按分层缓存优化，后续修改配置时只需重建变化的层。

### 步骤 3：构建成功后固化镜像（推荐）

首次构建成功后，用以下命令将镜像保存为可复用的 tag：

```powershell
.\build.ps1 image
```

然后编辑 `docker-compose.yml`：
- **注释掉** `build:` 段（3 行）
- **取消注释** `# image: px4-toolchain:v1.14.0`

之后每次启动都是**秒启动、零下载**！

### 步骤 4：进入环境并编译

```powershell
.\build.ps1 run
```

进入后你会发现已经在 `~/PX4-Autopilot` 目录下，这就是你 Windows 上的 `D:\code\Px4\` 目录。直接编译：

```bash
make px4_fmu-v5_default
```

编译产物会写回你 Windows 的 `D:\code\Px4\build\` 目录。

---

## 五、如何修改源码

源码在 `D:\code\Px4\` 目录下，用你喜欢的编辑器（VS Code、Notepad++ 等）直接打开修改即可。

修改后在容器里重新 `make`，容器会自动检测变更并增量编译，只会编译改动过的文件，速度很快。

**常见修改场景：**

```bash
# 修改了 src/modules/commander/ 下的代码
# 在容器里直接 make，只编译变更的文件
make px4_fmu-v5_default

# 改了头文件或大量文件时，先 clean 再编译（清理中间产物，保留 cmake 缓存）
make clean
make px4_fmu-v5_default

# ⚠️ 如果 make clean 后编译仍报错（如 ninja: missing rule 等）
# 说明 cmake 缓存已损坏，需要彻底清除 build 目录后重新编译：
rm -rf build/px4_sitl_default
make px4_fmu-v5_default
# 注意：不要用 make distclean，它会删除已下载的 submodule！
```

---

## 六、编译你自己的固件

进入容器后，输入以下命令即可编译：

```bash
# 编译 Pixhawk 4 / Pixhawk 4 Mini 固件
make px4_fmu-v5_default

# 编译 Pixhawk 5X 固件
make px4_fmu-v5x_default

# 编译 CUAV V5+ 固件
make cuav_x7pro_default

# 查看所有支持的飞控型号
make list_config_targets
```

编译产物在 `build/` 目录下。比如编译 `px4_fmu-v5_default` 后，固件文件在：

```
build/px4_fmu-v5_default/px4_fmu-v5_default.px4
```

---

## 七、日常使用

### 固化后每次编译（推荐）

```powershell
# 1. 打开 PowerShell，进入 Docker 配置目录
cd D:\code\DockerPx4

# 2. 直接进入环境（秒启动！）
.\build.ps1 run

# 3. 在容器里编译
make px4_fmu-v5_default
```

### 如果需要重新构建

```powershell
# 1. 恢复 docker-compose.yml 中的 build: 段
#    注释掉 image: px4-toolchain:v1.14.0
#    取消注释 build: 段

# 2. 重新构建
.\build.ps1 build

# 3. 构建成功后再次固化
.\build.ps1 image
```

### 退出环境

在容器里输入 `exit` 回车即可回到 Windows。

### build.ps1 四个命令

项目自带的 `build.ps1` 封装了四个常用操作：

| 命令 | 等价于 | 作用 |
|------|--------|------|
| `.\build.ps1 build` | `docker compose build` | 从 Dockerfile 构建环境 |
| `.\build.ps1 image` | `docker compose build` + `docker tag` | 构建并固化镜像|
| `.\build.ps1 run` | `docker compose run --rm px4-dev` | 进入编译环境 |
| `.\build.ps1 shell` | `docker exec -it px4-dev bash` | 连接到**已在运行**的容器|

---

## 八、Docker 分层缓存说明

Dockerfile 已拆分为 3 个独立层，每层独立缓存：

| 层 | 内容 | 重建条件 |
|----|------|---------|
| Layer 1 | apt 基础包（git, sudo 等） | 几乎从不重建 |
| Layer 2 | wget 下载 ubuntu.sh + requirements.txt 并运行安装工具链 | 仅改版本号时重建 |
| Layer 3 | 清理临时文件 | 修改清理逻辑时重建 |

> **好处**：修改 Dockerfile 配置项时，只有真正变化的层才会重新下载，大幅节省流量和时间。

---

## 九、常见问题

### Q1：提示 "docker: command not found" 或 "不是内部或外部命令"

Docker Desktop 没启动或没装好。确认：
1. 桌面右下角任务栏有没有 Docker 图标
2. 点开 Docker Desktop，确认左下角显示绿色的 **"Engine running"**

### Q2：编译到一半提示 "Killed" 或内存错误

内存设置太小了。关闭当前终端，检查内存设置是否 ≥ 4GB。

### Q3：下载很慢 / 网络错误

这是国内网络访问国外服务器慢导致的，属于正常现象。进行科学上网后，重试 `docker compose build` 即可，Docker 会从上次失败的地方继续，不用从头开始。

### Q4：子模块（submodule）克隆失败

GitHub 网络不稳定时，部分子模块可能无法下载。重试即可：

```powershell
cd D:\code\Px4
git submodule update --init --recursive
```

如果某个子模块多次失败，可以单独重试：

```powershell
git submodule update --init -- platforms/nuttx/NuttX/nuttx
```

### Q5：想彻底重来

```powershell
docker compose build --no-cache
```

### Q6：编译报错 "ninja: error: ... missing and no known rule to make it"

这是因为 cmake 构建缓存损坏导致的（常见于 `make clean` 不够彻底的情况）。解决方法：

```bash
# 在容器内执行，清除整个 build 目录后重新编译
rm -rf build/px4_sitl_default
make px4_fmu-v5_default
```

> ⚠️ **不要用 `make distclean`**。distclean 在彻底清理的同时会**删除所有 submodule**，导致之后每次编译都要重新拉取，浪费时间。

**通俗版**：`make clean` 是"扫地"，`rm -rf build/` 是"拆了重建"，`make distclean` 是"拆了重建还把你院子里种的树（submodule）拔了"——一般用前两个就够了，别用第三个。

### Q7：磁盘空间不够了

```powershell
# 清理 Docker 占用空间
docker system prune -a
```

会删除所有不用的镜像和缓存。

---

## 十、速查表

| 想做什么 | Docker 命令 | 脚本快捷方式 |
|-----------|------------|-------------|
| 首次构建环境 | `docker compose build` | `.\build.ps1 build` |
| 构建并固化镜像 | `docker compose build` + `docker tag` | `.\build.ps1 image` |
| 进入编译环境 | `docker compose run --rm px4-dev` | `.\build.ps1 run` |
| 连接运行中的容器 | `docker exec -it px4-dev bash` | `.\build.ps1 shell` |
| 编译 Pixhawk 4 固件 | `make px4_fmu-v5_default` | — |
| 看有哪些飞控型号 | `make list_config_targets` | — |
| 退出环境 | `exit` | — |
| 清理磁盘 | `docker system prune -a` | — |

---

> **还有问题？** 直接联系 瞿子文
