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
    base='https://raw.githubusercontent.com/johan-ferguson-ai/teleport-installer-docs/main/docs/server/3aeb85fbc7a522d555d799bd541ae769a38068c86089c79286f361928845c08a'
    echo 'Downloading the signed Teleport Recovery Transit repair.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 60 --max-filesize 786432 "$base/$file" -o "$file"
    done
    printf '%s\n' '3aeb85fbc7a522d555d799bd541ae769a38068c86089c79286f361928845c08a  base.pyz' '603916b198ffe6e699df0a8021e40e4a2676a3708975f255499f3ff20d75726b  signers' | sha256sum --check --strict --status -
    printf '%s' '3aeb85fbc7a522d555d799bd541ae769a38068c86089c79286f361928845c08a' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" repair-transit
)
install_teleport_base
