# Multi-stage Dockerfile for the FastAPI backend + optional KataGo (Eigen CPU)

# ------------------------------------------------------------------------------
# Stage 1: Build KataGo (cross-arch: linux/amd64 and linux/arm64) & fetch model
# ------------------------------------------------------------------------------
FROM python:3.12-slim-bookworm AS katago-builder

ARG INSTALL_KATAGO=true
ARG KATAGO_VERSION=v1.19.0
ARG KATAGO_USE_AVX2=0
ARG KATAGO_MODEL_URL=https://katagoarchive.org/g170/neuralnets/g170-b6c96-s175395328-d26788732.bin.gz

RUN mkdir -p /opt/katago/bin /opt/katago/models \
    && if [ "$INSTALL_KATAGO" = "true" ]; then \
        set -eux; \
        apt-get update && apt-get install -y --no-install-recommends \
            build-essential \
            ca-certificates \
            cmake \
            curl \
            g++ \
            git \
            libeigen3-dev \
            libzip-dev \
            zlib1g-dev; \
        git clone --depth 1 --branch "${KATAGO_VERSION}" \
            https://github.com/lightvector/KataGo.git /tmp/katago; \
        cd /tmp/katago/cpp; \
        CMAKE_ARGS="-DUSE_BACKEND=EIGEN"; \
        if [ "$KATAGO_USE_AVX2" = "1" ]; then \
            CMAKE_ARGS="$CMAKE_ARGS -DUSE_AVX2=1"; \
        fi; \
        cmake . $CMAKE_ARGS; \
        make -j"$(nproc)"; \
        mv katago /opt/katago/bin/katago; \
        chmod +x /opt/katago/bin/katago; \
        curl -fsSL "${KATAGO_MODEL_URL}" -o /opt/katago/models/net_b6c96.bin.gz; \
        rm -rf /tmp/katago /var/lib/apt/lists/*; \
    fi

# ------------------------------------------------------------------------------
# Stage 2: Python runtime base
# ------------------------------------------------------------------------------
FROM python:3.12-slim-bookworm AS base

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /app

# Runtime shared libraries required by KataGo (Eigen backend)
RUN apt-get update && apt-get install -y --no-install-recommends \
        libgomp1 \
        libstdc++6 \
        libzip4 \
        zlib1g \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Copy KataGo binary & neural network outside /app so bind mounts don't shadow them
COPY --from=katago-builder /opt/katago /opt/katago

# ------------------------------------------------------------------------------
# Stage 3: Development image (hot reload via uvicorn)
# ------------------------------------------------------------------------------
FROM base AS dev

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

COPY . .

EXPOSE 8000

ENTRYPOINT ["entrypoint.sh"]
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--reload"]
