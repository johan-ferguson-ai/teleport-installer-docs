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
    base='https://johan-ferguson-ai.github.io/teleport-installer-docs/server/048d19cdcab26f79ae48b61a05f83aa64fab26facbf99e6bcfdcf1619a780a89'
    echo 'Downloading the signed Teleport Security Kubernetes installer.'
    for file in base.pyz signers base.sha256.sig; do
        curl -q -fsS --proto '=https' --max-time 60 --max-filesize 524288 "$base/$file" -o "$file"
    done
    printf '%s\n' '048d19cdcab26f79ae48b61a05f83aa64fab26facbf99e6bcfdcf1619a780a89  base.pyz' '60376e79eb4bd63fb23cebf66379e91913bc8d61e20e83cdca1516211db577e4  signers' | sha256sum --check --strict --status -
    printf '%s' '048d19cdcab26f79ae48b61a05f83aa64fab26facbf99e6bcfdcf1619a780a89' | ssh-keygen -Y verify -f signers -I teleport-base -n teleport-base-v1 -s base.sha256.sig
    /usr/bin/python3 -I -B "$dir/base.pyz" security
)
install_teleport_base
