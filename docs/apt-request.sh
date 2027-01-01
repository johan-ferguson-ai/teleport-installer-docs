#!/bin/bash
setup_access() {
    [[ $# == 2 && $1 =~ ^[a-zA-Z0-9-]+/[a-zA-Z0-9_-]+$ ]] || { echo "Expected a GitHub owner/repository." >&2; exit 2; }
    [[ $2 == resume || $2 =~ ^[a-f0-9]{64}$ ]] || { echo "Use the setup command from Teleport."; exit 2; }
    local remote="git@github.com:$1.git"
    set -euo pipefail
    export PATH=/usr/sbin:/usr/bin:/sbin:/bin
    . /etc/os-release
    [[ $EUID == 0 && $ID == ubuntu && $VERSION_ID == 26.04 && $(dpkg --print-architecture) == amd64 ]] || { echo "Use root on Ubuntu 26.04 amd64."; exit 1; }
    if [[ -e /run/reboot-required ]]; then echo "Ubuntu needs a reboot. Preparing private APT access only."; fi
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
    echo "Checking private package access."
    if ! git ls-remote --exit-code $remote refs/heads/main >/dev/null 2>&1; then
        [[ $2 != resume ]] || { echo "Package key unavailable. Check this server in Teleport."; exit 1; }
        python3 -I -B - "$2" <<'REQUEST'
"""The public helper signs a local package request. No GitHub credential is needed on the VM."""
import base64
import re
import subprocess
import sys


def request(challenge, keyfile="read", host="/etc/ssh/ssh_host_ed25519_key"):
    if not re.fullmatch("[a-f0-9]{64}", challenge):
        raise ValueError()
    public = subprocess.check_output(["ssh-keygen", "-y", "-f", keyfile],
                                     stdin=subprocess.DEVNULL, timeout=5).split()
    if public[0] != b"ssh-ed25519":
        raise ValueError()
    key = base64.b64decode(public[1], validate=True)
    if len(key) != 51 or not key.startswith(b"\0\0\0\x0bssh-ed25519\0\0\0\x20"):
        raise ValueError()
    signed = subprocess.run(["ssh-keygen", "-Y", "sign", "-q", "-n", "teleport-apt-v1", "-f", host],
                            input=bytes.fromhex(challenge) + key, check=True, capture_output=True, timeout=10)
    proof = base64.b64decode(b"".join(signed.stdout.splitlines()[1:-1]), validate=True)
    if len(proof) != 185 or not proof.startswith(b"SSHSIG") or proof[14:65] == key:
        raise ValueError()
    return "TR1." + base64.urlsafe_b64encode(key[-32:] + proof).decode("ascii").rstrip("=")


if __name__ == "__main__":
    try:
        print("Paste this request in Teleport and select Allow read-only access.", flush=True)
        print(request(sys.argv[1]), flush=True)
    except (OSError, ValueError, IndexError, subprocess.SubprocessError):
        sys.exit("Could not sign the package request. Check the setup command and server SSH keys.")
REQUEST
        timeout 900 bash -c "until git ls-remote --exit-code $remote refs/heads/main >/dev/null 2>&1; do sleep 10; done" || { echo "Access timed out. Start APT setup again in Teleport."; exit 1; }; fi
    echo "Downloading and verifying the signed packages. Wait for APT setup to finish."
    timeout 180 git --git-dir=feed fetch -q --depth=1 --no-tags $remote refs/heads/main
    git --git-dir=feed cat-file blob FETCH_HEAD:source.sh >setup
    echo "4c0d0622d53ac746fcf770e8a33ae85eb963ca73ceef03a0f44673bd34ac7165  setup" | sha256sum --check --strict --status -
    bash "$PWD/setup" setup
    if [[ -e /run/reboot-required ]]; then echo "Reboot now, reconnect as root, then run the apt install command from Teleport."; fi
}
setup_access "$@" </dev/null
