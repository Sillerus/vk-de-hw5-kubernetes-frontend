#!/usr/bin/env bash
cd "$(dirname "$0")/.." && mkdir -p bin
curl -fsSL -o /tmp/rustfs.zip https://github.com/rustfs/rustfs/releases/download/1.0.1/rustfs-linux-x86_64-musl-latest.zip
unzip -o -q /tmp/rustfs.zip rustfs -d bin && chmod +x bin/rustfs && bin/rustfs --version | head -1
