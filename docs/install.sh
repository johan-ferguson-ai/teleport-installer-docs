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
    base='https://johan-ferguson-ai.github.io/teleport-installer-docs/server/82e57fcece4a5877f7646f661a64bd603a6323fd61ff4dfbf35be93806b2d185'
    echo 'Downloading the signed Teleport Base server installer.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 60 --max-filesize 524288 "$base/$file" -o "$file"
    done
    printf '%s\n' '82e57fcece4a5877f7646f661a64bd603a6323fd61ff4dfbf35be93806b2d185  base.pyz' '9582dbc4eba279f3a7a33895d9aa4a554123ebb276fefdee36cdbd477e9ba9df  signers' | sha256sum --check --strict --status -
    printf '%s' '82e57fcece4a5877f7646f661a64bd603a6323fd61ff4dfbf35be93806b2d185' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" install
)
install_teleport_base
