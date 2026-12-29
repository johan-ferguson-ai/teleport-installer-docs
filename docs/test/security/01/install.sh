#!/bin/bash
# Security Kubernetes trial on a verified private server. No client or API is needed.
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
    base='https://johan-ferguson-ai.github.io/teleport-installer-docs/server/0ec7927e8ac4736abfd6476a555c0f3fa2aca27a1cfefb8654b39bee0dc13b0f'
    echo 'Downloading the signed Teleport Security Kubernetes installer.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 60 --max-filesize 524288 "$base/$file" -o "$file"
    done
    printf '%s\n' '0ec7927e8ac4736abfd6476a555c0f3fa2aca27a1cfefb8654b39bee0dc13b0f  base.pyz' 'a827d851edc3feb937e7df62c8667733c382300c9fb7b086b7b9042e97851089  signers' | sha256sum --check --strict --status -
    printf '%s' '0ec7927e8ac4736abfd6476a555c0f3fa2aca27a1cfefb8654b39bee0dc13b0f' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" security
)
install_teleport_base
