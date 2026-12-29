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
    base='https://johan-ferguson-ai.github.io/teleport-installer-docs/server/8a0c6d8762b49cfc1d4e8da1c642c3128e8525d388d3df8fd0e356063008e920'
    echo 'Downloading the signed Teleport Base server installer.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 60 --max-filesize 524288 "$base/$file" -o "$file"
    done
    printf '%s\n' '8a0c6d8762b49cfc1d4e8da1c642c3128e8525d388d3df8fd0e356063008e920  base.pyz' 'd3eec003d87ff5e4ecaac713524a2503c3222512c58a966b20f5afd1d14f9e45  signers' | sha256sum --check --strict --status -
    printf '%s' '8a0c6d8762b49cfc1d4e8da1c642c3128e8525d388d3df8fd0e356063008e920' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" install
)
install_teleport_base
