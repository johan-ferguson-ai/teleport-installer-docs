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
    base='https://johan-ferguson-ai.github.io/teleport-installer-docs/server/74024bfb4a394ae687ca9927dbaba39b11b68e47eb4cace9953b90a97f738ec1'
    echo 'Downloading the signed Teleport Standard Recovery + Backup server installer.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 600 --max-filesize 88080384 "$base/$file" -o "$file"
    done
    printf '%s\n' '74024bfb4a394ae687ca9927dbaba39b11b68e47eb4cace9953b90a97f738ec1  base.pyz' '889ef7cd30d4c998f84b222b9124c5b09f6735312849cd677f692bd4fa5c49b1  signers' | sha256sum --check --strict --status -
    printf '%s' '74024bfb4a394ae687ca9927dbaba39b11b68e47eb4cace9953b90a97f738ec1' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" recoveryBackup
)
install_teleport_base
