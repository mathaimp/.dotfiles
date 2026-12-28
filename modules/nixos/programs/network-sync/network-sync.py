"""Keep saved networks (Wi-Fi, wired logins, VPNs) the same on every machine.

The shared copy is networks.yaml in ~/.nix-secrets, encrypted with sops. A network added, changed or
forgotten on one machine reaches the others when `network-sync` runs there. Networks are matched by
name, so forgetting one and adding it again with a new password counts as a change.

To see or edit the shared copy by hand: cd ~/.nix-secrets && sops networks.yaml
"""
import base64
import hashlib
import io
import json
import socket
import subprocess
import sys
import tarfile
import uuid
from pathlib import Path

HOME = Path.home()
REPO = HOME / ".nix-secrets"
SHARED = "networks.yaml"
PROFILES = "/etc/NetworkManager/system-connections"

# What each network looked like after the last sync (hashes only). Comparing with it tells which side
# changed. SKIP marks networks that are shared but not wanted on this machine.
STATE = HOME / ".local/state/network-sync.json"
SKIP = "skip"

# NetworkManager reads both spellings; use the short one so profiles compare equal.
ALIASES = {"802-11-wireless": "wifi", "802-11-wireless-security": "wifi-security", "802-3-ethernet": "ethernet"}
# Settings that only make sense on the machine they came from.
MACHINE_ONLY = {"connection": ["interface-name", "timestamp"], "wifi": ["mac-address", "seen-bssids"], "ethernet": ["mac-address"]}
LOGIN_SECTIONS = ["wifi-security", "802-1x", "vpn", "vpn-secrets"]
KINDS = {"wifi": "Wi-Fi", "ethernet": "wired", "vpn": "VPN"}
# Where NetworkManager's import tools put certificates. Files are only synced inside these folders: encryption doesn't
# prove who wrote the shared copy, so without this, push access to it would mean writing any file in the home folder.
CERT_FOLDERS = [".local/share/networkmanagement/certificates", ".cert"]


def in_cert_folder(path):
    return any((HOME / folder).resolve() in path.resolve().parents for folder in CERT_FOLDERS)


class Network:
    """A NetworkManager profile, plus the key files in the home folder that it points to."""

    def __init__(self, text, files=None, path=None):
        self.path = path  # file name in PROFILES, if it exists on this machine
        self.sections = {}
        section = {}
        for line in text.split("\n"):
            if line.startswith("["):
                name = line.strip()[1:-1]
                section = self.sections.setdefault(ALIASES.get(name, name), {})
            elif "=" in line and not line.startswith("#"):
                key, value = line.split("=", 1)
                section[key.strip()] = value
        for name, keys in MACHINE_ONLY.items():
            for key in keys:
                self.sections.get(name, {}).pop(key, None)

        connection = self.sections.setdefault("connection", {})
        self.type = ALIASES.get(connection.get("type"), connection.get("type"))
        connection["type"] = self.type
        connection.setdefault("uuid", str(uuid.uuid4()))
        self.name = self.sections.get("wifi", {}).get("ssid") if self.type == "wifi" else connection.get("id")
        self.key = f"{self.type}:{self.name}"
        self.label = f"{self.name} ({KINDS.get(self.type, self.type)})"

        self.missing_files = False
        self.misplaced_file = None
        self.files = files if files is not None else self.read_files()

    def read_files(self):
        files = {}
        for name in ["vpn", "802-1x"]:
            for value in self.sections.get(name, {}).values():
                path = Path(value.removeprefix("file://"))
                if path.is_relative_to(HOME):
                    if path.is_file() and not in_cert_folder(path):
                        self.misplaced_file = path
                    elif path.is_file():
                        files[str(path.relative_to(HOME))] = base64.b64encode(path.read_bytes()).decode()
                    else:
                        self.missing_files = True
        return files

    def shareable(self):
        if self.type == "wifi":
            return self.sections["wifi"].get("mode", "infrastructure") == "infrastructure"  # not hotspots
        if self.type == "ethernet":
            return "802-1x" in self.sections  # only logins; anything else is about that machine's port
        return self.type == "vpn"

    def text(self):
        return "\n".join(f"[{name}]\n" + "".join(f"{k}={v}\n" for k, v in keys.items()) for name, keys in self.sections.items())

    def digest(self):
        content = {name: {k: v for k, v in keys.items() if (name, k) != ("connection", "uuid")} for name, keys in self.sections.items() if keys}
        return hashlib.sha256(json.dumps([content, self.files], sort_keys=True).encode()).hexdigest()

    def login(self):
        return [self.sections.get(name) for name in LOGIN_SECTIONS] + [self.files]

    def password_not_saved(self):
        # Flags 1 and 2: the password is kept by a desktop keyring, or asked for every time.
        return any(self.sections.get(s, {}).get(k, "0") in ("1", "2") for s in LOGIN_SECTIONS for k in ("psk-flags", "password-flags"))


def run(*command, **options):
    return subprocess.run(command, check=True, **options)


def git(*args):
    run("git", *args, cwd=REPO)


def ask(question, choices):
    while True:
        answer = input(f"{question}\n  " + "  ".join(f"[{key}] {text}" for key, text in choices.items()) + ": ").strip().lower()
        if answer in choices:
            return answer


def load_local():
    archive = run("sudo", "tar", "--create", "--directory", PROFILES, ".", stdout=subprocess.PIPE).stdout
    networks = {}
    with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
        # Oldest first, so the newest wins if a network is saved twice.
        for member in sorted(tar.getmembers(), key=lambda m: m.mtime):
            if not member.isfile() or not member.name.endswith(".nmconnection"):
                continue
            network = Network(tar.extractfile(member).read().decode(), path=Path(member.name).name)
            if not network.shareable():
                continue
            if network.key in networks:
                print(f"! {network.label} is saved twice on this machine; using the newer one")
            networks[network.key] = network
    return networks


def decrypt(data):
    return json.loads(run("sops", "decrypt", "--input-type", "yaml", "--output-type", "json", "/dev/stdin", input=data, stdout=subprocess.PIPE, cwd=REPO).stdout)


def load_shared():
    path = REPO / SHARED
    if not path.exists():
        return {}
    networks = {}
    for entry in decrypt(path.read_bytes())["networks"]:
        network = Network(entry["profile"], {f["path"]: f["data"] for f in entry.get("files") or []})
        if network.type not in KINDS or not network.name:
            sys.exit(f"Stopped: the entry {entry.get('name')!r} in {SHARED} has no valid type or name. Nothing was changed.")
        for file in network.files:
            if not in_cert_folder(HOME / file):
                sys.exit(f"Stopped: the entry {entry.get('name')!r} in {SHARED} would write {file!r}, which isn't in a certificate folder. Nothing was changed.")
        networks[network.key] = network
    return networks


def save_shared(networks):
    document = {"networks": [
        {"name": n.label, "profile": n.text(), "files": [{"path": p, "data": d} for p, d in sorted(n.files.items())]}
        for _, n in sorted(networks.items())
    ]}
    encrypted = run(
        "sops", "encrypt", "--filename-override", SHARED, "--input-type", "json", "--output-type", "yaml", "/dev/stdin",
        input=json.dumps(document).encode(), stdout=subprocess.PIPE, cwd=REPO,
    ).stdout
    if decrypt(encrypted) != document:
        sys.exit("Stopped: the new shared copy can't be read back. Nothing was changed.")
    (REPO / SHARED).write_bytes(encrypted)
    git("add", "--", SHARED)
    git("commit", "--quiet", "--message", f"Update networks from {socket.gethostname()}", "--", SHARED)


def save_local(network, existing):
    for relative, data in network.files.items():
        path = HOME / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.touch(mode=0o600)
        path.write_bytes(base64.b64decode(data))
    if existing:
        # Same id, so NetworkManager updates the profile instead of dropping a live connection.
        network.sections["connection"]["uuid"] = existing.sections["connection"]["uuid"]
    path = existing.path if existing else str(uuid.UUID(network.sections["connection"]["uuid"])) + ".nmconnection"
    run("sudo", "install", "--mode=600", "/dev/stdin", f"{PROFILES}/{path}", input=network.text().encode())


def decide(here, shared, last):
    """What to do with one network: "get", "share", "remove here", "remove everywhere", "skip" or None."""
    here_now = here and here.digest()
    shared_now = shared and shared.digest()
    if here and here.misplaced_file:
        print(f"! {here.label} uses {here.misplaced_file}; not syncing it. Move the file into ~/{CERT_FOLDERS[1]} and update the network")
        return None
    if here and here.missing_files:
        if shared:
            return "get"
        print(f"! {here.label} points to files that don't exist; not sharing it")
        return None
    if here_now == shared_now:
        return None
    if not here:
        if last == SKIP:
            return "skip"
        if last:
            return {"e": "remove everywhere", "k": "skip", "b": "get"}[ask(
                f"{shared.label} was removed from this machine.",
                {"e": "remove it everywhere", "k": "keep it on the others", "b": "bring it back here"})]
        if shared.type == "ethernet":
            # Used for any wired port, so it could take a server off its normal wired network.
            return {"y": "get", "n": "skip"}[ask(
                f"{shared.label} is a login for wired networks. This machine would try it on every wired port. Add it here?",
                {"y": "yes", "n": "no"})]
        return "get"
    if not shared:
        return "remove here" if here_now == last else "share"
    if here_now == last:
        return "get"
    if shared_now == last:
        return "share"
    if here.login() == shared.login():
        return "get"
    return {"t": "share", "s": "get"}[ask(
        f"{here.label} has a different password or login here and in the shared copy.",
        {"t": "use this machine's", "s": "use the shared one"})]


def main():
    if len(sys.argv) > 1:
        sys.exit(__doc__.strip())
    if not REPO.is_dir():
        sys.exit(f"Clone nix-secrets to {REPO} first.")
    git("pull", "--quiet", "--ff-only")
    shared = load_shared()
    here = load_local()
    last = json.loads(STATE.read_text()) if STATE.exists() else {}

    # Every question is asked before anything is written.
    actions = {}
    for key in sorted(here.keys() | shared.keys()):
        action = decide(here.get(key), shared.get(key), last.get(key))
        if action:
            actions[key] = action

    result = dict(shared)
    for key, action in actions.items():
        if action == "share":
            result[key] = here[key]
            print(f"↑ {here[key].label}: {'updated in the shared copy' if key in shared else 'added to the shared copy'}")
            if here[key].password_not_saved():
                print("  ! its password isn't saved in NetworkManager, so it isn't included")
        elif action == "remove everywhere":
            print(f"↑ {result.pop(key).label}: removed from the shared copy")
    if any(action in ("share", "remove everywhere") for action in actions.values()):
        save_shared(result)
    # Also sends a commit that couldn't be pushed last time.
    git("push", "--quiet")

    for key, action in actions.items():
        if action == "get":
            save_local(shared[key], here.get(key))
            print(f"↓ {shared[key].label}: {'updated here' if key in here else 'added here'}")
        elif action == "remove here":
            run("sudo", "rm", f"{PROFILES}/{here[key].path}")
            print(f"↓ {here[key].label}: removed here")
    if any(action in ("get", "remove here") for action in actions.values()):
        run("sudo", "nmcli", "connection", "reload")

    STATE.parent.mkdir(parents=True, exist_ok=True)
    STATE.touch(mode=0o600)
    STATE.write_text(json.dumps({key: SKIP if actions.get(key) == "skip" else network.digest() for key, network in result.items()}))
    skipped = list(actions.values()).count("skip")
    print(f"In sync: {len(result)} networks shared" + (f", {skipped} not used on this machine." if skipped else "."))


try:
    main()
except subprocess.CalledProcessError as error:
    sys.exit(f"Stopped: `{' '.join(error.cmd[:2])}` failed. It's safe to run network-sync again.")
except (EOFError, KeyboardInterrupt):
    sys.exit("\nStopped. It's safe to run network-sync again.")
