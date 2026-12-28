"use strict";
(() => {
  const token = location.hash.slice(1);
  if (!token) return;
  history.replaceState(null, "", location.pathname);
  const intro = document.querySelector("#intro");
  const button = document.querySelector("button");
  const code = document.querySelector("code");
  const status = document.querySelector("#status");
  if (!/^[A-Za-z0-9_-]{133}[AQgw]$/.test(token)) {
    intro.textContent = "Invalid invitation. Open the link from your workstation runner.";
    return;
  }
  const bytes = Uint8Array.from(atob(token.replace(/-/g, "+").replace(/_/g, "/") + "=="), c => c.charCodeAt(0));
  const expires = new DataView(bytes.buffer).getUint32(32) * 1000;
  function valid() {
    const remaining = expires - Date.now();
    if (remaining > 900000 && remaining <= 86400000) return true;
    intro.textContent = "Invitation expired or clock incorrect. Reopen the workstation runner.";
    button.disabled = true;
    code.textContent = "";
    document.querySelector("#pair").hidden = true;
    return false;
  }
  if (!valid()) return;
  const digest = "d8d9b7d5d0119dd7f6250e81be5ac404165efe254209ce304e69ad6d6ae1a6c8";
  const url = "https://johan-ferguson-ai.github.io/teleport-installer-docs/base/v1/bootstrap.py";
  const command = [
    "(set -eu; umask 077;",
    "test \"$(id -u)\" = 0 || { echo 'Use your trusted root SSH session.' >&2; exit 1; };",
    "d=$(mktemp -d /run/teleport-start.XXXXXXXX);",
    "trap 'rm -f -- \"$d/start.py\"; rmdir -- \"$d\"' EXIT;",
    "curl -q -fsS --proto '=https' --max-time 45 --max-filesize 65536 '" + url + "' -o \"$d/start.py\";",
    "printf '%s  %s\\n' '" + digest + "' \"$d/start.py\" | sha256sum --check --strict -;",
    "/usr/bin/python3 -I -B \"$d/start.py\" '" + token + "')"
  ].join(" ");
  intro.textContent = "Only use an invitation you started on your own workstation. This command gives that workstation private management access.";
  document.querySelector("#pair").hidden = false;
  code.textContent = command;
  button.disabled = false;
  button.addEventListener("click", async () => {
    if (!valid()) return;
    try {
      await navigator.clipboard.writeText(command);
      status.textContent = "Copied. Paste into the selected server’s SSH session and press Enter.";
    } catch {
      const selection = window.getSelection();
      selection.selectAllChildren(code);
      status.textContent = "Command selected. Copy it from your browser.";
    }
  });
  setTimeout(valid, Math.max(0, expires - Date.now() - 900000) + 100);
})();
