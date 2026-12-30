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
    base='https://johan-ferguson-ai.github.io/teleport-installer-docs/server/f161683014e3bbf616beeec0e83c5bafb1b4c42991d24eab8959ee2489ddeb0c'
    echo 'Downloading the signed Teleport Base server installer.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 60 --max-filesize 524288 "$base/$file" -o "$file"
    done
    printf '%s\n' 'f161683014e3bbf616beeec0e83c5bafb1b4c42991d24eab8959ee2489ddeb0c  base.pyz' 'ebe8a9ae52a944ffb70d2453c79265937f4b132f8f3c016889729d907751add4  signers' | sha256sum --check --strict --status -
    printf '%s' 'f161683014e3bbf616beeec0e83c5bafb1b4c42991d24eab8959ee2489ddeb0c' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" install
)
install_teleport_base
