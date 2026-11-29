"""Fetch a signed APT install plan without a single slow mirror blocking the runner."""

from concurrent.futures import ThreadPoolExecutor
import hashlib
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit


UBUNTU_MIRRORS = (
    "https://mirrors.mit.edu/ubuntu/",
    "https://mirrors.kernel.org/ubuntu/",
    "https://azure.archive.ubuntu.com/ubuntu/",
    "https://archive.ubuntu.com/ubuntu/",
)


def archive_urls(uri):
    source = urlsplit(uri)
    host = source.hostname or ""
    ubuntu_source = uri.startswith("mirror+file:/etc/apt/apt-mirrors") or (
        host == "archive.ubuntu.com" or host.endswith(".archive.ubuntu.com") or host == "security.ubuntu.com"
    )
    if ubuntu_source and "/pool/" in source.path:
        relative = "pool/" + source.path.split("/pool/", 1)[1]
        return [mirror + relative for mirror in UBUNTU_MIRRORS]
    return [uri]


def install_plan(output):
    for line in output.splitlines():
        if not line.startswith("'"):
            continue
        uri, name, size, checksum = shlex.split(line)
        if not re.fullmatch(r"[A-Za-z0-9.%+_~:-]+\.deb", name) or not re.fullmatch(r"SHA256:[a-fA-F0-9]{64}", checksum):
            raise RuntimeError(f"APT did not provide a valid archive name and SHA-256 for {name}")
        yield uri, name, int(size), checksum.split(":", 1)[1].lower()


def fetch_archive(entry, directory):
    uri, name, size, checksum = entry
    archive = directory / name
    failures = []
    for url in archive_urls(uri):
        host = urlsplit(url).hostname
        result = subprocess.run(
            ["curl", "--fail", "--silent", "--show-error", "--location", "--proto", "=https",
             "--proto-redir", "=https", "--connect-timeout", "7", "--max-time", "25", "--output", str(archive), url],
            capture_output=True, text=True,
        )
        if result.returncode == 0 and archive.stat().st_size == size:
            with archive.open("rb") as stream:
                if hashlib.file_digest(stream, "sha256").hexdigest() == checksum:
                    print(f"Fetched {name} from {host}", flush=True)
                    return archive
        failure = f"curl {result.returncode}" if result.returncode else "size or checksum mismatch"
        failures.append(f"{host}: {failure}")
        archive.unlink(missing_ok=True)
    raise RuntimeError(f"Unable to fetch {name} ({', '.join(failures)})")


def main(packages):
    if os.environ.get("GITHUB_ACTIONS") != "true" or not packages:
        raise SystemExit("This helper requires GitHub Actions and an explicit package list.")
    apt = ["sudo", "apt-get", "-y", "--no-install-recommends", "-o", "Acquire::ForceHash=sha256"]
    output = subprocess.check_output([*apt, "--print-uris", "install", *packages], text=True)
    plan = list(install_plan(output))
    print(f"APT selected {len(plan)} archives", flush=True)
    with tempfile.TemporaryDirectory() as temporary:
        with ThreadPoolExecutor(max_workers=12) as workers:
            archives = list(workers.map(lambda entry: fetch_archive(entry, Path(temporary)), plan))
        if archives:
            subprocess.run(["sudo", "install", "-m", "0644", "-t", "/var/cache/apt/archives", *archives], check=True)
        subprocess.run([*apt, "--no-download", "install", *packages], check=True)


if __name__ == "__main__":
    main(sys.argv[1:])
