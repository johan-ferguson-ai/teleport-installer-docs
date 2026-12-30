#!/bin/bash
# Renew a waiting Security invitation. No client or API is needed.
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
    base='https://raw.githubusercontent.com/johan-ferguson-ai/teleport-installer-docs/main/docs/server/ea58397336c0d564c30acf449892db19beccb9e6a7b8052f56dad9ea49b7c8f4'
    echo 'Downloading the signed Teleport Security invitation helper.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 60 --max-filesize 524288 "$base/$file" -o "$file"
    done
    printf '%s\n' 'ea58397336c0d564c30acf449892db19beccb9e6a7b8052f56dad9ea49b7c8f4  base.pyz' '7c8755d5bd71f4caaab60f6b78572235a32fa602c615fc61abce94316375e228  signers' | sha256sum --check --strict --status -
    printf '%s' 'ea58397336c0d564c30acf449892db19beccb9e6a7b8052f56dad9ea49b7c8f4' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" renew-security
)
install_teleport_base
