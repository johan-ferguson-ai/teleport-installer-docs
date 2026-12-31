#!/bin/bash
setup_access() {
    [[ $# == 2 && $1 =~ ^[a-zA-Z0-9-]+/[a-zA-Z0-9_-]+$ ]] || { echo "Expected a GitHub owner/repository." >&2; exit 2; }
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
    if ! git ls-remote --exit-code $remote refs/heads/main >/dev/null 2>&1; then
        python3 -I -B - "$2" <<'REDEEM' || git ls-remote --exit-code "$remote" refs/heads/main >/dev/null 2>&1 || exit 1
"""Run locally from the access helper. Keep the one-use code off argv, stdin and disk."""
import base64
import getpass
import hashlib
import hmac
import http.client
import json
from pathlib import Path
import re
import subprocess
import sys
import time
import warnings


def claim(code, key, host):
    if not re.fullmatch(r"TI1\.[A-Za-z0-9_-]{43}", code):
        raise ValueError("code")
    if not re.fullmatch(r"ssh-ed25519 [A-Za-z0-9+/]{68}", key):
        raise ValueError("key")
    raw = base64.b64decode(host.split()[1], validate=True)
    if len(raw) != 51 or not raw.startswith(b"\0\0\0\x0bssh-ed25519\0\0\0\x20"):
        raise ValueError("host")
    pin = "SHA256:" + base64.b64encode(hashlib.sha256(raw).digest()).decode("ascii").rstrip("=")
    proof = ("teleport-apt-v1\n" + key + "\n" + pin).encode("ascii")
    return dict(claim=hashlib.sha256(("claim:" + code).encode("ascii")).hexdigest(),
                proof=hmac.digest(code.encode("ascii"), proof, "sha256").hex(), key=key, pin=pin)


def send(hostname, body):
    link = http.client.HTTPSConnection(hostname, timeout=25)
    try:
        link.request("POST", "/v1/redeem", json.dumps(body).encode("ascii"), {"Content-Type": "application/json"})
        response = link.getresponse()
        if response.status == 403:
            sys.exit("Check the installation code and registered IP in Teleport.")
        if response.status != 200 or json.loads(response.read(512)) != {"state": "registered"}:
            raise OSError("registration")
    finally:
        link.close()


def main(hostname):
    if not re.fullmatch(r"(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}", hostname):
        sys.exit("Invalid registration host.")
    warnings.simplefilter("error", getpass.GetPassWarning)
    host = Path("/etc/ssh/ssh_host_ed25519_key.pub").read_text("ascii")
    key = subprocess.check_output(["ssh-keygen", "-y", "-f", "read"],
                                  stdin=subprocess.DEVNULL, timeout=5).decode("ascii")
    code = getpass.getpass("Installation code: ").strip()
    body = claim(code, " ".join(key.split()[:2]), host)
    del code
    for attempt in range(3):
        try:
            send(hostname, body)
            return
        except (OSError, http.client.HTTPException):
            if attempt == 2:
                sys.exit("Registration unavailable. Rerun this command to resume.")
            time.sleep(3)


if __name__ == "__main__":
    try:
        main(sys.argv[1])
    except (ValueError, IndexError):
        sys.exit("Check the installation code and SSH keys.")
    except (OSError, EOFError, getpass.GetPassWarning, subprocess.SubprocessError):
        sys.exit("Run from the server's root SSH terminal.")
REDEEM
        timeout 90 bash -c "until git ls-remote --exit-code $remote refs/heads/main >/dev/null 2>&1; do sleep 10; done"; fi
    timeout 180 git --git-dir=feed fetch -q --depth=1 --no-tags $remote refs/heads/main
    git --git-dir=feed cat-file blob FETCH_HEAD:source.sh >setup
    echo "4c0d0622d53ac746fcf770e8a33ae85eb963ca73ceef03a0f44673bd34ac7165  setup" | sha256sum --check --strict --status -
    bash "$PWD/setup" setup
}
setup_access "$@" </dev/null
