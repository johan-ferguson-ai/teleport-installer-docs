#!/bin/bash
setup_access() {
    [[ $# == 1 && $1 =~ ^[a-zA-Z0-9-]+/[a-zA-Z0-9_-]+$ ]] || { echo "Expected a GitHub owner/repository." >&2; exit 2; }
    local remote="git@github.com:$1.git"
    set -euo pipefail
    export PATH=/usr/sbin:/usr/bin:/sbin:/bin
    . /etc/os-release
    [[ $EUID == 0 && $ID == ubuntu && $VERSION_ID == 26.04 && $(dpkg --print-architecture) == amd64 ]] || { echo "Use root on Ubuntu 26.04 amd64."; exit 1; }
    export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l
    if ! (command -v git && command -v setfacl && command -v gpgv) >/dev/null; then apt-get -o APT::Update::Error-Mode=any update; apt-get -o DPkg::Lock::Timeout=180 -y --no-remove --no-install-recommends install git acl gpgv; fi
    umask 077
    d=/var/lib/teleport-packages/access
    [[ ! -L $d && ! -L ${d%/*} ]]
    if [[ ! -d ${d%/*} ]]; then install -d -m 0700 "${d%/*}"; fi
    [[ $(stat -c %u "${d%/*}") == 0 ]]
    install -d -m 0700 "$d"
    cd "$d"
    exec 9>bootstrap.lock
    flock -n 9
    [[ -f read ]] || ssh-keygen -q -t ed25519 -N "" -C teleport-apt -f read
    echo "github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" >hosts
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0
    export GIT_SSH_COMMAND="ssh -F /dev/null -oBatchMode=yes -oIdentitiesOnly=yes -oIdentityAgent=none -oStrictHostKeyChecking=yes -oGlobalKnownHostsFile=/dev/null -oUserKnownHostsFile=/var/lib/teleport-packages/access/hosts -oHostKeyAlgorithms=ssh-ed25519 -oConnectTimeout=8 -i /var/lib/teleport-packages/access/read"
    git init --bare -q feed
    if ! git ls-remote --exit-code $remote refs/heads/main >/dev/null 2>&1; then echo "Register this public key for read-only package access. Waiting up to 15 minutes."; ssh-keygen -y -f read; timeout 900 bash -c "until git ls-remote --exit-code $remote refs/heads/main >/dev/null 2>&1; do sleep 10; done"; fi
    timeout 180 git --git-dir=feed fetch -q --depth=1 --no-tags $remote refs/heads/main
    git --git-dir=feed cat-file blob FETCH_HEAD:source.sh >setup
    echo "4c0d0622d53ac746fcf770e8a33ae85eb963ca73ceef03a0f44673bd34ac7165  setup" | sha256sum --check --strict --status -
    bash "$PWD/setup" setup
}
setup_access "$@" </dev/null
