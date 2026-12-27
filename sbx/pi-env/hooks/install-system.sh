#!/bin/sh
set -eu

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y --no-install-recommends \
  python3 python3-venv python3-pip python3-dev \
  pkg-config libffi-dev libssl-dev \
  pipx uv xz-utils build-essential curl unzip

mkdir -p /home/agent/.pi/agent
chown agent:agent /home/agent/.pi /home/agent/.pi/agent
