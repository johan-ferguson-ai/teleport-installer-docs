#!/bin/bash
# Teleport Standard Security on a fresh Ubuntu server. No client or API is needed.
set -euo pipefail
install_teleport_base() (
    umask 077
    export PATH=/usr/sbin:/usr/bin:/sbin:/bin
    if [[ $(id -u) != 0 || -z ${SSH_CONNECTION:-} ]]; then
        echo 'Use a trusted root SSH session.' >&2
        exit 1
    fi
    for tool in python3 curl sha256sum ssh-keygen find; do
        command -v "$tool" >/dev/null || { echo "Missing tool $tool" >&2; exit 1; }
    done
    dir=$(mktemp -d /run/teleport-linux.XXXXXXXX)
    readonly dir
    cd -- "$dir"
    cleanup() {
        local result=$?
        trap - EXIT
        # Tools can leave caches here. Stay inside the original private directory.
        if [[ "$dir" == /run/teleport-linux.???????? && ! -L "$dir" && -O . && . -ef "$dir" ]] &&
           find -P . -xdev -depth -mindepth 1 -delete && cd / && rmdir -- "$dir"; then
            exit "$result"
        fi
        echo "Temporary files remain in $dir." >&2
        exit "$result"
    }
    trap cleanup EXIT
    base='https://raw.githubusercontent.com/johan-ferguson-ai/teleport-installer-docs/main/docs/server/509b5177a211d98ada26c4af9ca658b25a56eb692ddfae0c57e4eda38c6cebb2'
    echo 'Downloading the signed Teleport Standard Security server installer.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 600 --max-filesize 88080384 "$base/$file" -o "$file"
    done
    printf '%s\n' '509b5177a211d98ada26c4af9ca658b25a56eb692ddfae0c57e4eda38c6cebb2  base.pyz' 'ae7d3b3e306010488473064a4e35fa226a083a2b842c19b83772f2b7f809d66b  signers' | sha256sum --check --strict --status -
    printf '%s' '509b5177a211d98ada26c4af9ca658b25a56eb692ddfae0c57e4eda38c6cebb2' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" security
)
install_teleport_base
