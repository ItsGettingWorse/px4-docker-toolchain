FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=UTC
ENV PATH=/root/.local/bin:/usr/lib/ccache:$PATH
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

# ===== Layer 3: 清理临时文件（减小镜像体积）=====
RUN rm -rf /tmp/px4-tools && rm -rf /var/lib/apt/lists/*

WORKDIR /root/PX4-Autopilot

CMD ["bash"]
