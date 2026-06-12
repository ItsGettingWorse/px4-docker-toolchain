FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=UTC
ENV CCACHE_UMASK=000

# ===== Layer 1: 基础系统包（几乎不变，缓存极稳定）=====
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        git \
        ca-certificates \
        sudo \
        lsb-release \
        gnupg \
        wget \
        dos2unix \
    && rm -rf /var/lib/apt/lists/*

# ===== Layer 2: 下载并运行 ubuntu.sh 安装工具链（仅版本号变化时才重建）=====
RUN mkdir -p /tmp/px4-tools \
    && wget -q -O /tmp/px4-tools/ubuntu.sh \
        https://raw.githubusercontent.com/PX4/PX4-Autopilot/v1.14.0/Tools/setup/ubuntu.sh \
    && wget -q -O /tmp/px4-tools/requirements.txt \
        https://raw.githubusercontent.com/PX4/PX4-Autopilot/v1.14.0/Tools/setup/requirements.txt \
    && chmod +x /tmp/px4-tools/ubuntu.sh \
    && sed -i 's/matplotlib>=3\.0\.\*/matplotlib>=3.0/' /tmp/px4-tools/requirements.txt \
    && sed -i 's/empy>=3\.3/empy>=3.3,<4/' /tmp/px4-tools/requirements.txt \
    && for i in 1 2 3; do \
           bash /tmp/px4-tools/ubuntu.sh --no-sim-tools && break || sleep 10; \
       done \
    && if ! command -v make > /dev/null; then \
           echo "ERROR: ubuntu.sh failed to install build tools after 3 attempts"; \
           exit 1; \
       fi

# ===== Layer 3: ARM GCC PATH 修复 + 完整性验证 =====
# ubuntu.sh 安装 ARM GCC 到 /opt/，但 RUN 中 export 的 PATH 不持久化到最终镜像
# 必须通过 ENV 显式设置。PX4 v1.14.0 固定使用 gcc-arm-none-eabi-9-2020-q2-update
RUN ARM_DIR=$(find /opt -maxdepth 1 -type d -name "gcc-arm-none-eabi*" | head -1) \
    && if [ -z "$ARM_DIR" ]; then \
           echo "ERROR: ARM GCC not found in /opt/ after ubuntu.sh"; \
           exit 1; \
       fi \
    && echo "Found ARM GCC: $ARM_DIR" \
    && $ARM_DIR/bin/arm-none-eabi-gcc --version \
    && echo "$ARM_DIR/bin" > /tmp/arm_gcc_path.txt \
    && cat /tmp/arm_gcc_path.txt

# 从 build 时写入的文件中读取 ARM GCC 路径，设置最终 ENV PATH
# （Dockerfile ENV 无法使用 RUN 的输出，故用此两步法）
RUN ARM_PATH=$(cat /tmp/arm_gcc_path.txt) \
    && echo "export PATH=$ARM_PATH:\$PATH" >> /etc/profile.d/px4-toolchain.sh

ENV PATH=/opt/gcc-arm-none-eabi-9-2020-q2-update/bin:/root/.local/bin:/usr/lib/ccache:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# ===== Layer 4: 清理临时文件（减小镜像体积）=====
RUN rm -rf /tmp/px4-tools /tmp/arm_gcc_path.txt && rm -rf /var/lib/apt/lists/*

WORKDIR /root/PX4-Autopilot

CMD ["bash"]
