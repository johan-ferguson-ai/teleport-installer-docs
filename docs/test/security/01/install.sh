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
    for tool in python3 curl sha256sum ssh-keygen; do
        command -v "$tool" >/dev/null || { echo "Missing tool $tool" >&2; exit 1; }
    done
    dir=$(mktemp -d /run/teleport-linux.XXXXXXXX)
    trap 'rm -f -- "$dir/base.pyz" "$dir/signers" "$dir/base.sha256.sig"; rmdir -- "$dir"' EXIT
    cd "$dir"
    base='https://johan-ferguson-ai.github.io/teleport-installer-docs/server/3d07faca0490980ad5c2f85833834401c0abf6451790d1e6c2b249551e001516'
    echo 'Downloading the signed Teleport Security Kubernetes installer.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 60 --max-filesize 524288 "$base/$file" -o "$file"
    done
    printf '%s\n' '3d07faca0490980ad5c2f85833834401c0abf6451790d1e6c2b249551e001516  base.pyz' '3e18b33e58132a6bed2ea018ec5a8144052b140b51af77b25ad108ffa0667c81  signers' | sha256sum --check --strict --status -
    printf '%s' '3d07faca0490980ad5c2f85833834401c0abf6451790d1e6c2b249551e001516' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" security
)
install_teleport_base
