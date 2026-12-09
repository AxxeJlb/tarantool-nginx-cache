FROM tarantool/tarantool:2.11
RUN if command -v apk >/dev/null 2>&1; then \
        apk add --no-cache git cmake make gcc g++ musl-dev unzip ca-certificates; \
    else \
        apt-get update && apt-get install -y --no-install-recommends \
            git cmake make gcc g++ unzip ca-certificates \
        && rm -rf /var/lib/apt/lists/*; \
    fi
WORKDIR /opt/tarantool
RUN tarantoolctl rocks install http
COPY app.lua /opt/tarantool/app.lua
CMD ["tarantool", "/opt/tarantool/app.lua"]
