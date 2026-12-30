#!/bin/bash
# Teleport Standard Recovery + Backup on a fresh Ubuntu server. No client or API is needed.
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
    base='https://raw.githubusercontent.com/johan-ferguson-ai/teleport-installer-docs/main/docs/server/e8873cc7efe349c35ec08573b5e5e2ac8bde6a93be4910d91fcb3fe6426f80c4'
    echo 'Downloading the signed Teleport Standard Recovery + Backup server installer.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 600 --max-filesize 88080384 "$base/$file" -o "$file"
    done
    printf '%s\n' 'e8873cc7efe349c35ec08573b5e5e2ac8bde6a93be4910d91fcb3fe6426f80c4  base.pyz' 'aead0de57a768828b282da870028cb9f7ac89cc8d44b069384f4786229279eaf  signers' | sha256sum --check --strict --status -
    printf '%s' 'e8873cc7efe349c35ec08573b5e5e2ac8bde6a93be4910d91fcb3fe6426f80c4' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" recoveryBackup
)
install_teleport_base
