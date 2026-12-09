"""Pin the latest portable OpenSSH release and its official archive checksum."""

from base64 import b64decode
from hashlib import sha256
from html import unescape
from io import BytesIO
from pathlib import Path
import re
import sys
import tarfile
from urllib.error import URLError
from urllib.request import urlopen


RELEASE_NOTES = "https://www.openssh.org/releasenotes.html"
SOURCE_DIR = "https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable"
VERSION = r"\d+\.\d+p\d+"


def version_key(version):
    return tuple(map(int, re.split(r"[.p]", version)))


def newest_release(notes):
    text = unescape(re.sub(r"<[^>]+>", "", notes))
    checksums = re.findall(
        rf"^\s*-\s*SHA256 \(openssh-({VERSION})\.tar\.gz\)\s*=\s*([A-Za-z0-9+/]{{43}}=)\s*$",
        text,
        re.M,
    )
    if not checksums:
        raise ValueError("No portable OpenSSH checksums found in the upstream release notes")
    version, digest = max(checksums, key=lambda release: version_key(release[0]))
    return version, b64decode(digest, validate=True).hex()


def source_version(data):
    with tarfile.open(fileobj=BytesIO(data), mode="r:gz") as archive:
        roots = {member.name.split("/", 1)[0] for member in archive}
    if len(roots) != 1:
        raise ValueError("Expected one top-level directory in the OpenSSH archive")
    root = re.fullmatch(rf"openssh-({VERSION})", roots.pop())
    if not root:
        raise ValueError("Unexpected OpenSSH archive directory")
    return root[1]


def read_url(url):
    with urlopen(url, timeout=60) as response:
        return response.read()


def update_pin(repo):
    spec_path = repo / "openssh.spec"
    checksum_path = repo / "sources.sha256"
    spec = spec_path.read_text(encoding="utf-8")
    checksums = checksum_path.read_text(encoding="utf-8")
    current = re.findall(rf"^%global ver ({VERSION})$", spec, re.M)
    if len(current) != 1:
        raise ValueError("Expected one portable OpenSSH version in openssh.spec")

    version, digest = newest_release(read_url(RELEASE_NOTES).decode("utf-8"))
    if version_key(version) <= version_key(current[0]):
        return current[0]

    filename = f"openssh-{version}.tar.gz"
    data = read_url(f"{SOURCE_DIR}/{filename}")
    if sha256(data).hexdigest() != digest:
        raise ValueError(f"Upstream SHA-256 mismatch for {filename}")

    for macro, value in (("ver", version), ("source_version", source_version(data)), ("rpm_revision", "1")):
        spec, count = re.subn(rf"^%global {macro} \S+$", f"%global {macro} {value}", spec, flags=re.M)
        if count != 1:
            raise ValueError(f"Expected one {macro} macro in openssh.spec")

    old_archive = re.escape(f"openssh-{current[0]}.tar.gz")
    checksums, count = re.subn(
        rf"^[0-9a-f]{{64}}  {old_archive}$", f"{digest}  {filename}", checksums, flags=re.M
    )
    if count != 1:
        raise ValueError("Expected one checksum for the currently pinned OpenSSH archive")

    spec_path.write_text(spec, encoding="utf-8", newline="\n")
    checksum_path.write_text(checksums, encoding="utf-8", newline="\n")
    return version


if __name__ == "__main__":
    try:
        print(update_pin(Path(__file__).resolve().parent.parent))
    except (URLError, ValueError, tarfile.TarError) as error:
        sys.exit(str(error))
