"""Update the OpenSSL source pin using upstream Git refs supplied on stdin."""

from pathlib import Path
import re
import sys
from urllib.error import URLError
from urllib.request import urlopen


def latest_version(refs):
    versions = re.findall(r"^[0-9a-f]+\trefs/tags/openssl-(3\.5\.\d+)$", refs, re.M)
    if not versions:
        raise ValueError("No stable OpenSSL 3.5 LTS releases found")
    return max(versions, key=lambda version: tuple(map(int, version.split("."))))


def release_checksum(version):
    archive = f"openssl-{version}.tar.gz"
    url = f"https://github.com/openssl/openssl/releases/download/openssl-{version}/{archive}.sha256"
    with urlopen(url, timeout=30) as response:
        checksum = response.read(4096).decode("ascii").strip()
    match = re.fullmatch(rf"([0-9a-f]{{64}})[ \t]+\*?{re.escape(archive)}", checksum)
    if not match:
        raise ValueError(f"Invalid upstream SHA-256 for {archive}")
    return match[1]


def update_pin(repo, refs):
    spec_path = repo / "openssh.spec"
    checksum_path = repo / "sources.sha256"
    spec = spec_path.read_text(encoding="utf-8")
    checksums = checksum_path.read_text(encoding="utf-8")
    versions = re.findall(r"^%global openssl_version (\d+\.\d+\.\d+)$", spec, re.M)
    revisions = re.findall(r"^%global rpm_revision (\d+)$", spec, re.M)
    if len(versions) != 1 or len(revisions) != 1:
        raise ValueError("Expected a single OpenSSL version and RPM revision in openssh.spec")
    current = versions[0]
    version = latest_version(refs)
    if tuple(map(int, version.split("."))) <= tuple(map(int, current.split("."))):
        return current

    archive = f"openssl-{version}.tar.gz"
    digest = release_checksum(version)
    old_archive = re.escape(f"openssl-{current}.tar.gz")
    checksums, count = re.subn(
        rf"^[0-9a-f]{{64}}  {old_archive}$",
        f"{digest}  {archive}",
        checksums,
        flags=re.M,
    )
    if count != 1:
        raise ValueError("Expected a single checksum for the current OpenSSL archive")

    spec = spec.replace(f"%global openssl_version {current}\n", f"%global openssl_version {version}\n")
    revision = int(revisions[0]) + 1
    spec = spec.replace(f"%global rpm_revision {revisions[0]}\n", f"%global rpm_revision {revision}\n")
    spec_path.write_text(spec, encoding="utf-8", newline="\n")
    checksum_path.write_text(checksums, encoding="utf-8", newline="\n")
    return version


if __name__ == "__main__":
    try:
        print(update_pin(Path(__file__).resolve().parent.parent, sys.stdin.read()))
    except (URLError, ValueError) as error:
        sys.exit(str(error))
