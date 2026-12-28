"""One-shot Teleport Base transfer. Run from a trusted root SSH session."""
import base64
from contextlib import contextmanager
from datetime import datetime, timezone
import hashlib
import ipaddress
import json
import os
from pathlib import Path
import platform
import re
import socket
import struct
import subprocess
import sys
import tempfile
import time

ACCOUNT = "teleport-transfer"
MAX_PACKET = 512 * 1024
APPROVED_RELEASE = "19a7b3f6ec7ebdc44675a6a11c5da0657d6f9b951e6450f69f188a0711db2073"
APPROVED_SIGNERS = "23ec9b0ab0df56eeff5b2407c125c0fc8043f9379856d439e1e41b31c9c46a91"
KEY_HEADER = b"\0\0\0\x0bssh-ed25519\0\0\0\x20"
ENV = {"PATH": "/usr/sbin:/usr/bin:/sbin:/bin", "LC_ALL": "C"}
RELAY = b"""import os, socket, sys
from pathlib import Path
if os.environ.get("SSH_ORIGINAL_COMMAND") != "teleport-transfer-v1":
    sys.exit(1)
with socket.socket(socket.AF_UNIX) as sock:
    sock.settimeout(660)
    sock.connect(str(Path(__file__).parent / "transfer.sock"))
    with sock.makefile("rb") as stream:
        sys.stdout.buffer.write(stream.readline(1024))
        sys.stdout.buffer.flush()
        data = sys.stdin.buffer.read(524289)
        if len(data) > 524288:
            sys.exit(1)
        sock.sendall(data)
        sock.shutdown(socket.SHUT_WR)
        sys.stdout.buffer.write(stream.readline(1024))
"""


class Stop(Exception):
    pass


def require(ok, reason):
    if not ok:
        raise Stop(reason)


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), allow_nan=False).encode("ascii")


def sha(blob):
    return hashlib.sha256(blob).hexdigest()


def run(*args, data=b"", timeout=30, reason="Host check failed"):
    result = subprocess.run(args, input=data, capture_output=True, env=ENV, timeout=timeout)
    require(result.returncode == 0, reason)
    return result.stdout.decode("utf8").strip()


def invitation(token, address, pin, now):
    require(re.fullmatch(r"[a-zA-Z0-9_-]{134}", token), "Invalid invitation")
    raw = base64.b64decode(token + "==", altchars=b"-_", validate=True)
    require(len(raw) == 100 and base64.urlsafe_b64encode(raw).rstrip(b"=") == token.encode(),
            "Invalid invitation")
    expires = int.from_bytes(raw[32:36], "big")
    require(now + 900 < expires <= now + 86400, "Invitation expired or clock incorrect")
    require(raw[36:68].hex() == sha(canonical([address, pin])), "Server identity does not match")
    key = "ssh-ed25519 " + base64.b64encode(KEY_HEADER + raw[:32]).decode("ascii")
    return key, expires, raw[68:].hex()


def check_server():
    require(os.geteuid() == 0, "Run from a trusted root SSH session")
    session = os.environ.get("SSH_CONNECTION", "").split()
    require(len(session) == 4 and session[3] == "22", "Direct SSH session required")
    source, _, address, _ = session
    for value in (source, address):
        ip = ipaddress.IPv4Address(value)
        require(ip.is_global and not ip.is_reserved and not ip.is_multicast, "Public IPv4 required")
    release = platform.freedesktop_os_release()
    require(release.get("ID") == "ubuntu" and release.get("VERSION_ID") == "26.04"
            and platform.machine() == "x86_64", "Requires Ubuntu 26.04 x86-64")
    require(run("timedatectl", "show", "-p", "NTPSynchronized", "--value") == "yes",
            "Synchronise the server clock first")
    for item in ("/opt/teleport-base", "/var/lib/teleport-base", "/root/teleport-preview",
                 "/var/lib/teleport-public", "/etc/wireguard/tp-mgmt.conf"):
        require(not os.path.lexists(item), "Existing installation found")
    policy = run("sshd", "-T", "-C",
                 f"user={ACCOUNT},host=localhost,addr={source},laddr={address},lport=22").lower().splitlines()
    for item in ("authorizedkeyscommand none", "trustedusercakeys none", "pubkeyauthentication yes",
                 "permituserenvironment no", "forcecommand none"):
        require(item in policy, "Incompatible SSH policy")
    require(any(line in ("authorizedkeysfile .ssh/authorized_keys",
                         "authorizedkeysfile .ssh/authorized_keys .ssh/authorized_keys2") for line in policy),
            "Unsupported SSH key lookup")
    pin = run("ssh-keygen", "-lf", "/etc/ssh/ssh_host_ed25519_key.pub", "-E", "sha256").split()[1]
    return source, address, pin


def restricted_key(home, source, key, expires):
    deadline = datetime.fromtimestamp(expires, timezone.utc)
    return (f'restrict,from="{source}",expiry-time="{deadline:%Y%m%d%H%M%SZ}",'
            f'command="/usr/bin/python3 -I -B {home}/relay.py" {key}\n').encode("ascii")


@contextmanager
def transfer_account(home, listener, source, key, deadline):
    import pwd
    for kind in ("passwd", "group"):
        result = subprocess.run(["getent", kind, ACCOUNT], capture_output=True, env=ENV, timeout=10)
        require(result.returncode == 2 and not result.stdout, "Transfer account already exists")
    home.chmod(0o711)
    relay = home / "relay.py"
    relay.write_bytes(RELAY)
    relay.chmod(0o644)
    ssh = home / ".ssh"
    ssh.mkdir()
    ssh.chmod(0o755)
    path = ssh / "authorized_keys"
    endpoint = home / "transfer.sock"
    listener.bind(str(endpoint))
    listener.listen(1)
    run("useradd", "--system", "--no-create-home", "--user-group", "--home-dir", str(home),
        "--shell", "/bin/sh", ACCOUNT, reason="Could not create the transfer account")
    try:
        user = pwd.getpwnam(ACCOUNT)
        require(user.pw_uid != 0 and user.pw_dir == str(home) and run("id", "-nG", ACCOUNT) == ACCOUNT
                and run("passwd", "-S", ACCOUNT).split()[1] == "L", "Account restrictions failed")
        os.chown(endpoint, user.pw_uid, -1)
        endpoint.chmod(0o600)
        path.write_bytes(restricted_key(home, source, key, deadline))
        path.chmod(0o644)
        yield user.pw_uid, path
    finally:
        path.unlink(missing_ok=True)
        # Only remove our newly created, locked account. Never kill other processes.
        for attempt in range(20):
            if pwd.getpwnam(ACCOUNT).pw_dir != str(home):
                raise Stop("Transfer account ownership changed")
            result = subprocess.run(["userdel", ACCOUNT], env=ENV, timeout=10, capture_output=True)
            if result.returncode == 0:
                break
            require(result.returncode == 8, "Could not retire transfer account")
            time.sleep(0.25)
        else:
            raise Stop("Transfer key revoked. Account cleanup incomplete")


def install(folder, data, session, commitment, expires):
    require(0 < len(data) <= MAX_PACKET, "Invalid release size")
    packet = json.loads(data)
    require(set(packet) == {"enrolment", "archive", "signers", "signature"}, "Unexpected input")
    archive, signers, signature = [base64.b64decode(packet[k], validate=True)
                                   for k in ("archive", "signers", "signature")]
    enrolment = packet["enrolment"]
    assignment = dict(enrolment["identity"])
    source, address, pin = session
    require(assignment.pop("source") == source and assignment["address"] == address
            and assignment["pin"] == pin and assignment["expires"] == expires
            and time.time() + 660 < expires, "SSH session changed")
    digest = sha(archive)
    require(digest == assignment["release"] == APPROVED_RELEASE and sha(signers) == APPROVED_SIGNERS
            and sha(canonical([assignment, sha(signers)])) == commitment, "Release or assignment changed")
    for name, blob in (("base.pyz", archive), ("base.sha256.sig", signature),
                       ("signers", signers), ("enrolment.json", canonical(enrolment))):
        with (folder / name).open("xb") as stream:
            stream.write(blob)
    run("ssh-keygen", "-Y", "verify", "-f", str(folder / "signers"), "-I", "teleport-base",
        "-n", "teleport-base-v1", "-s", str(folder / "base.sha256.sig"), data=digest.encode(),
        reason="Invalid release signature")
    result = run("/usr/bin/python3", "-I", "-B", str(folder / "base.pyz"), "enrol",
                 str(folder / "enrolment.json"), "--signers", str(folder / "signers"), "--digest", digest,
                 timeout=600, reason="Base enrolment stopped. Check the host before retrying")
    require(json.loads(result) == dict(status="enrolled", host=assignment["host"]), "Enrolment failed")


def main(token):
    os.umask(0o077)
    session = check_server()
    source, address, pin = session
    key, expires, commitment = invitation(token, address, pin, time.time())
    deadline = min(int(time.time()) + 600, expires)
    with tempfile.TemporaryDirectory(dir="/run", prefix="teleport-transfer-") as directory, \
            socket.socket(socket.AF_UNIX) as listener:
        with transfer_account(Path(directory), listener, source, key, deadline) as (uid, path):
            print("Server verified. Waiting up to ten minutes for the Teleport runner.", flush=True)
            listener.settimeout(max(1, deadline - time.time()))
            client, _ = listener.accept()
            with client:
                listener.close()
                path.unlink()
                _, caller, _ = struct.unpack("3i", client.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12))
                require(uid == caller and time.time() < deadline, "Transfer denied")
                client.settimeout(45)
                client.sendall(canonical(dict(source=source, commitment=commitment)) + b"\n")
                with client.makefile("rb") as stream:
                    data = stream.read(MAX_PACKET + 1)
                with tempfile.TemporaryDirectory(dir="/run", prefix="teleport-release-") as private:
                    install(Path(private), data, session, commitment, expires)
                client.sendall(b'{"status":"enrolled"}\n')
    print("Transfer key retired. The workstation is completing Base. Keep this session open.")


if __name__ == "__main__":
    try:
        main(sys.argv[1])
    except Exception as exc:
        print(str(exc) if isinstance(exc, Stop) else "Transfer stopped. Check SSH, clock and host prerequisites.",
              file=sys.stderr)
        sys.exit(1)
