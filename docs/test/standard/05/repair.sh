#!/bin/bash
# Repair an installed Standard pair. No client or API is needed.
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
    base='https://raw.githubusercontent.com/johan-ferguson-ai/teleport-installer-docs/main/docs/server/1f0fa37a52a5f9a33db2fa69bdbfa022d83df915de95117007741629bb4351f2'
    echo 'Downloading the signed Teleport Standard startup repair.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 60 --max-filesize 786432 "$base/$file" -o "$file"
    done
    printf '%s\n' '1f0fa37a52a5f9a33db2fa69bdbfa022d83df915de95117007741629bb4351f2  base.pyz' 'b5596a9c609bf1572f8db819df8561ad61ce9c20c85806fa01064ce68592bc15  signers' | sha256sum --check --strict --status -
    printf '%s' '1f0fa37a52a5f9a33db2fa69bdbfa022d83df915de95117007741629bb4351f2' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" repair-standard
)
install_teleport_base
