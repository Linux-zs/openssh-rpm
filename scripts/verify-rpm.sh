#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob

rpm_dir=${1:?Usage: bash scripts/verify-rpm.sh RPM_DIR}
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
packages=("$rpm_dir"/*.rpm)
binary_packages=("$rpm_dir"/*.x86_64.rpm "$rpm_dir"/*.noarch.rpm)
if (( ${#binary_packages[@]} == 0 )); then
    echo "No binary RPMs found in $rpm_dir" >&2
    exit 1
fi
rpm -K --nosignature "${packages[@]}"

test_dir=$(mktemp -d)
cleanup() {
    status=$?
    if [[ -n ${sshd_pid:-} ]]; then
        kill "$sshd_pid" 2>/dev/null || true
        wait "$sshd_pid" 2>/dev/null || true
    fi
    if (( status != 0 )) && [[ -f "$test_dir/sshd.log" ]]; then
        cat "$test_dir/sshd.log" >&2
    fi
    rm -rf -- "$test_dir"
}
trap cleanup EXIT

# shellcheck source=/dev/null
source /etc/os-release
case "$ID:${VERSION_ID%%.*}" in
    centos:7)
        install -m 644 "$script_dir/centos7-vault.repo" /etc/yum.repos.d/openssh-vault.repo
        install_cmd=(yum --disablerepo='*' --enablerepo='openssh-vault-*')
        ;;
    almalinux:8|almalinux:9)
        install_cmd=(dnf)
        ;;
    *)
        echo "Unsupported test image: $ID $VERSION_ID" >&2
        exit 1
        ;;
esac
LC_ALL=C "${install_cmd[@]}" -y install "${binary_packages[@]}" 2>&1 | tee "$test_dir/install.log"
if grep -E 'scriptlet failed|Error in [A-Z]+ scriptlet' "$test_dir/install.log"; then
    echo "RPM installation reported a scriptlet error." >&2
    exit 1
fi
rpm -q openssh openssh-clients openssh-server
/usr/bin/ssh -V

useradd -m -s /bin/bash rpm-smoke
install -d -m 700 -o rpm-smoke -g rpm-smoke /home/rpm-smoke/.ssh
/usr/bin/ssh-keygen -A
/usr/bin/ssh-keygen -q -t ed25519 -N '' -f "$test_dir/client"
install -m 600 -o rpm-smoke -g rpm-smoke "$test_dir/client.pub" /home/rpm-smoke/.ssh/authorized_keys

port=2222
read -r key_type key_data _ < /etc/ssh/ssh_host_ed25519_key.pub
printf '[127.0.0.1]:%s %s %s\n' "$port" "$key_type" "$key_data" > "$test_dir/known_hosts"
cat > "$test_dir/sshd_config" <<EOF
Port $port
ListenAddress 127.0.0.1
HostKey /etc/ssh/ssh_host_ed25519_key
PermitRootLogin no
AuthenticationMethods publickey
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM yes
AllowUsers rpm-smoke
EOF

/usr/sbin/sshd -t -f /etc/ssh/sshd_config
/usr/sbin/sshd -t -f "$test_dir/sshd_config"
/usr/sbin/sshd -D -E "$test_dir/sshd.log" -f "$test_dir/sshd_config" &
sshd_pid=$!
for attempt in {1..50}; do
    kill -0 "$sshd_pid"
    if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
        break
    fi
    sleep 0.1
done
remote_user=$(timeout 15 /usr/bin/ssh -F /dev/null -T -p "$port" -i "$test_dir/client" \
    -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes \
    -o "UserKnownHostsFile=$test_dir/known_hosts" -o GlobalKnownHostsFile=/dev/null \
    -o ConnectTimeout=5 rpm-smoke@127.0.0.1 'id -un')
if [[ "$remote_user" != rpm-smoke ]]; then
    echo "Unexpected user returned by SSH: $remote_user" >&2
    exit 1
fi
echo "Installed RPMs passed the SSH public-key login test."
