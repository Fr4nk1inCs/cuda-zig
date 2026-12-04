FROM nvidia/cuda:12.8.1-devel-ubuntu24.04

ARG ZIG_VERSION=0.17.0
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        python3 \
        python3-pip \
        python3-venv \
        xz-utils \
    && rm -rf /var/lib/apt/lists/*

# Install Zig 0.17.0 (x86_64-linux) manually
RUN curl -fsSL "https://ziglang.org/download/${ZIG_VERSION}/zig-x86_64-linux-${ZIG_VERSION}.tar.xz" \
        -o /tmp/zig.tar.xz \
    && mkdir -p /opt/zig \
    && tar -xJf /tmp/zig.tar.xz -C /opt/zig --strip-components=1 \
    && ln -s /opt/zig/zig /usr/local/bin/zig \
    && rm -f /tmp/zig.tar.xz \
    && zig version

# Install minimal Python + PyTorch (cu128) verification environment
RUN python3 -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir --upgrade pip \
    && /opt/venv/bin/pip install --no-cache-dir torch --index-url https://download.pytorch.org/whl/cu128

ENV PATH="/opt/venv/bin:/opt/zig:/usr/local/cuda/bin:${PATH}"
ENV ZIG_GLOBAL_CACHE_DIR="/tmp/zig-cache"

WORKDIR /workspace
