# FLIPSIDE dedicated server image.
# Build from the repository root:
#   docker build -f server/deploy/Dockerfile -t flipside-server .
FROM debian:bookworm-slim

ARG GODOT_VERSION=4.5.1
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates wget unzip libfontconfig1 \
 && wget -q https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip -O /tmp/godot.zip \
 && unzip -q /tmp/godot.zip -d /opt/godot && rm /tmp/godot.zip \
 && ln -s /opt/godot/Godot_v${GODOT_VERSION}-stable_linux.x86_64 /usr/local/bin/godot \
 && apt-get purge -y wget unzip && apt-get autoremove -y && rm -rf /var/lib/apt/lists/*

RUN useradd -m -u 1000 flipside
WORKDIR /app
COPY --chown=flipside:flipside . /app
RUN mkdir -p /data && chown flipside:flipside /data
USER flipside
# Build the import cache once so the server starts instantly.
RUN godot --headless --path /app --import || true

EXPOSE 8910
VOLUME ["/data"]
# $PORT (set by free hosts such as Render) overrides 8910 automatically.
ENTRYPOINT ["godot", "--headless", "--path", "/app", "res://server/server_main.tscn", "--", "--data=/data"]
