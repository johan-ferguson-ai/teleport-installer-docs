#!/bin/bash
# Teleport Base on a fresh Ubuntu server. No client or API is needed.
set -euo pipefail
install_teleport_base() (
    umask 077
    export PATH=/usr/sbin:/usr/bin:/sbin:/bin
    if [[ $(id -u) != 0 || -z ${SSH_CONNECTION:-} ]]; then
        echo 'Use a trusted root SSH session.' >&2
        exit 1
    fi
    for tool in python3 curl sha256sum ssh-keygen; do
        command -v "$tool" >/dev/null || { echo "Missing tool $tool" >&2; exit 1; }
    done
    dir=$(mktemp -d /run/teleport-linux.XXXXXXXX)
    trap 'rm -f -- "$dir/base.pyz" "$dir/signers" "$dir/base.sha256.sig"; rmdir -- "$dir"' EXIT
    cd "$dir"
    base='https://johan-ferguson-ai.github.io/teleport-installer-docs/server/f212ee019c9d2ab760d3e5be420e4611c6c1f160c7d2825377036e7eda6795ef'
    echo 'Downloading the signed Teleport Base server installer.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 60 --max-filesize 524288 "$base/$file" -o "$file"
    done
    printf '%s\n' 'f212ee019c9d2ab760d3e5be420e4611c6c1f160c7d2825377036e7eda6795ef  base.pyz' '8ed7d2cd5f655b8f348a27c8b84ec9406d6a8917c86b8f50b1ec1894de1c288c  signers' | sha256sum --check --strict --status -
    printf '%s' 'f212ee019c9d2ab760d3e5be420e4611c6c1f160c7d2825377036e7eda6795ef' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" install
)
install_teleport_base
