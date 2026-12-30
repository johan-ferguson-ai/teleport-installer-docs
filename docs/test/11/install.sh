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
    base='https://johan-ferguson-ai.github.io/teleport-installer-docs/server/b0e1e05738f962d7c5e4fd6811a2a04895297c88a683c00db08abb6be3910b71'
    echo 'Downloading the signed Teleport Base server installer.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 60 --max-filesize 524288 "$base/$file" -o "$file"
    done
    printf '%s\n' 'b0e1e05738f962d7c5e4fd6811a2a04895297c88a683c00db08abb6be3910b71  base.pyz' '8dfdfe3b5439318d35310a98733134200ea9f23cbca49ee3bc2e853170fb4446  signers' | sha256sum --check --strict --status -
    printf '%s' 'b0e1e05738f962d7c5e4fd6811a2a04895297c88a683c00db08abb6be3910b71' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" install
)
install_teleport_base
