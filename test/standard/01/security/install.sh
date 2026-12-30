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
    base='https://johan-ferguson-ai.github.io/teleport-installer-docs/server/562e8c2bfef2165d9d7979f0452e2153e104b3b2a2507e971c435b9601d290bc'
    echo 'Downloading the signed Teleport Standard Security server installer.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 600 --max-filesize 88080384 "$base/$file" -o "$file"
    done
    printf '%s\n' '562e8c2bfef2165d9d7979f0452e2153e104b3b2a2507e971c435b9601d290bc  base.pyz' '457b7e254714686e3295c3404ae7cd36b55d42b093f419762ec17b72e11ab672  signers' | sha256sum --check --strict --status -
    printf '%s' '562e8c2bfef2165d9d7979f0452e2153e104b3b2a2507e971c435b9601d290bc' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" security
)
install_teleport_base
