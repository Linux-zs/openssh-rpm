#!/usr/bin/env bash
set -euo pipefail

output_dir=${1:?Usage: bash scripts/build-rpm.sh OUTPUT_DIR}
repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
spec_file="$repo_dir/openssh.spec"

if [[ $(uname -m) != x86_64 ]]; then
    echo "This build supports x86_64 containers." >&2
    exit 1
fi

# shellcheck source=/dev/null
source /etc/os-release
case "$ID:${VERSION_ID%%.*}" in
    centos:7)
        # CentOS 7's mirrorlist is retired. Use the signed 7.9 archive.
        install -m 644 "$repo_dir/scripts/centos7-vault.repo" /etc/yum.repos.d/openssh-vault.repo
        vault=(--disablerepo='*' --enablerepo='openssh-vault-*')
        yum "${vault[@]}" -y install rpm-build redhat-rpm-config yum-utils curl tar gzip
        yum-builddep "${vault[@]}" -y "$spec_file"
        ;;
    almalinux:8|almalinux:9)
        extra_repo=powertools
        dnf -y install dnf-plugins-core rpm-build redhat-rpm-config /usr/bin/curl tar gzip
        if [[ ${VERSION_ID%%.*} == 9 ]]; then
            extra_repo=crb
            dnf -y install epel-release
        fi
        dnf --enablerepo="$extra_repo" -y builddep "$spec_file"
        ;;
    *)
        echo "Unsupported build image: $ID $VERSION_ID" >&2
        exit 1
        ;;
esac

build_dir=$(mktemp -d)
trap 'rm -rf -- "$build_dir"' EXIT
mkdir -p "$build_dir/SOURCES" "$output_dir"

# Read source URLs from the expanded spec so there is one place to set versions.
rpmspec -P "$spec_file" > "$build_dir/expanded.spec"
(
    cd "$build_dir/SOURCES"
    while read -r url; do
        curl --fail --location --silent --show-error --retry 3 \
            --proto '=https' --proto-redir '=https' --remote-name "$url"
        awk -v name="${url##*/}" '$2 == name { print }' "$repo_dir/sources.sha256" |
            sha256sum --check --strict
    done < <(awk '/^Source[0-9]*:/ { print $2 }' "$build_dir/expanded.spec")
)

rpmbuild -ba --define "_topdir $build_dir" "$spec_file"

packages=("$build_dir"/RPMS/*/*.rpm "$build_dir"/SRPMS/*.src.rpm)
for package in "${packages[@]}"; do
    rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$package"
done
install -m 644 "${packages[@]}" "$output_dir/"
