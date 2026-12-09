# openssh-rpm

为 EL7、EL8 和 EL9 构建 x86_64 OpenSSH RPM。RPM 静态链接 `openssh.spec` 中锁定的 OpenSSL 3.5 LTS，并提供客户端、服务端和可选的图形化口令提示工具。

## 下载 RPM

按系统版本选取对应的二进制 RPM。自动发布的版本附带 `SHA256SUMS`，可用来核对下载文件。[GitHub Releases](https://github.com/Linux-zs/openssh-rpm/releases)

| RPM 后缀 | 构建和验证环境 |
| --- | --- |
| `.el7.x86_64.rpm` | CentOS 7.9（CentOS Vault） |
| `.el8.x86_64.rpm` | AlmaLinux 8 |
| `.el9.x86_64.rpm` | AlmaLinux 9 |

### 选择要安装的 RPM

| 包名 | 提供什么 | 什么时候装 |
| --- | --- | --- |
| `openssh`（包名无子包后缀） | 基础包，包含 `ssh-keygen`、`scp`、`ssh-copy-id` 和客户端、服务端共用的文件 | 安装本项目的任一子包时必装 |
| `openssh-clients` | `ssh`、`sftp`、`ssh-agent`、`ssh-add` 等客户端工具 | 本机要连接其他 SSH 主机时必装 |
| `openssh-server` | `sshd`、服务端配置、PAM 配置和 SFTP 服务端 | 本机要接受其他机器的 SSH 或 SFTP 连接时必装 |
| `openssh-askpass` | X11 图形口令提示，供需要弹窗输入 SSH 口令或密钥保护口令的程序调用 | 可选，按桌面程序的需要安装 |
| `openssh-askpass-gnome` | 基于 GTK 的图形口令提示，可由支持 `SSH_ASKPASS` 的程序调用 | 可选，需要 GTK 版提示时安装 |
| `openssh-*.src.rpm` | 源码和打包配方，用于重新构建 RPM | 重新打包时使用 |

- **只连接其他机器**时，装 `openssh` 和 `openssh-clients`。
- **只接受远程连接**时，装 `openssh` 和 `openssh-server`。
- **既连接其他机器也接受连接**时，三个包都装。

终端里的常规 SSH 登录、密钥登录和 SFTP 都可以省略两个 askpass 包。各二进制子包要求与基础包的版本和发行号完全一致。升级时，把已安装的子包也换成同一发行版、同一版本及发行号的 RPM。

## GitHub Actions 自动构建

修改 `openssh.spec`、`sources.sha256` 或 RPM 构建和验证相关文件时，PR 和推送到 `main` 都会触发 **Build OpenSSH RPMs**。也可以通过 **Run workflow** 手动构建当前锁定版本。通过验证的包可在该次运行的 **Artifacts** 下载。[构建工作流](https://github.com/Linux-zs/openssh-rpm/actions/workflows/build-rpm.yml)

每个目标都在全新的同版本容器中检查 RPM 摘要并安装二进制包。验证过程生成临时主机密钥和客户端密钥，运行 `sshd -t`，再以非 root 用户通过回环地址完成启用 PAM 的公钥登录并执行 `id -un`。具体错误可在该次运行的 **Verify installed RPMs and SSH login** 步骤查看。

### 跟踪并发布 OpenSSH

**Track and release OpenSSH** 每天检查 OpenSSH 官方发布说明。首次部署后可以等待定时运行，也可以打开工作流，选择默认分支 `main` 并点击 **Run workflow** 立即检查。工作流验证上游 SHA-256，读取源码包顶层目录，并更新构建候选的 `openssh.spec` 和 `sources.sha256`。[OpenSSH 发布工作流](https://github.com/Linux-zs/openssh-rpm/actions/workflows/release-openssh.yml)

EL7、EL8、EL9 全部构建和验证通过后，工作流将更新提交到默认分支，创建 `openssh-<版本>` 标签，并发布二进制 RPM、源码 RPM 和 `SHA256SUMS`。如果上传中断，再次处理同一版本时会从已有标签重建并补发。已公开发布的版本会跳过。

发布作业通过工作流中的 `contents: write` 使用 GitHub 内置的 `GITHUB_TOKEN`，无需另建 PAT 或 Secret。若发布步骤报告拒绝推送，请检查默认分支和发布标签的保护规则是否允许该工作流写入。[GitHub Rulesets](https://github.com/Linux-zs/openssh-rpm/rules)

### 跟踪 OpenSSL

**Track OpenSSL 3.5 LTS** 每天查询一次上游正式发行版，也可以在 Actions 手动运行。发现新的 3.5 补丁版本时，工作流会更新源码版本和 SHA-256、递增 RPM Release，创建或更新 PR，并在更新分支上运行 RPM 构建。合并 PR 后，后续构建使用新的锁定版本。

要让工作流自动创建 OpenSSL 更新 PR，在 **Settings → Actions → General → Workflow permissions** 勾选 **Allow GitHub Actions to create and approve pull requests** 并保存。该选项用于 OpenSSL 的更新 PR。若 PR 上的检查提示 **Approve workflows to run**，具有写权限的维护者可以批准该次检查。[仓库 Actions 设置](https://github.com/Linux-zs/openssh-rpm/settings/actions)

公开仓库连续 60 天无活动时，GitHub 会停用定时工作流，可在 Actions 中重新启用。[GitHub 定时工作流说明](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule)

## 本地构建与验证

在 x86_64 Linux 上可以用 Docker 运行与 Actions 相同的脚本。下面以 EL9 为例，EL7 和 EL8 分别使用 `centos:7` 和 `almalinux:8`，并更换输出目录。

```bash
git clone https://github.com/Linux-zs/openssh-rpm.git
cd openssh-rpm
image=almalinux:9
output=$(mktemp -d "$PWD/artifacts-el9.XXXXXXXX")
echo "$output"

docker run --rm -v "$PWD:/workspace:ro" -v "$output:/artifacts" \
  -w /workspace "$image" bash scripts/build-rpm.sh /artifacts
docker run --rm -v "$PWD/scripts:/scripts:ro" -v "$output:/artifacts:ro" \
  "$image" bash /scripts/verify-rpm.sh /artifacts
```

## 安装和升级

⚠️ **升级建议必备份以下文件**  
> `/etc/ssh/sshd_config`  
> `/etc/ssh/ssh_config`  
> `/etc/pam.d/sshd`  
> 以及所有 `/etc/ssh/ssh_host_*key` 私钥文件

升级后检查 `/etc/ssh/` 和 `/etc/pam.d/` 下的 `.rpmnew` 文件，将需要的新配置合并到当前配置中。

1. 按上面的用途选择要装的包，也可以使用自己构建的 RPM。
2. 把所选 RPM 放在同一目录。下面以 EL9 同时安装客户端和服务端为例，按实际文件名替换版本和发行号。EL7 使用 `yum localinstall`。
   ```bash
   nvr=10.6p2-1.el9
   sudo dnf install "./openssh-${nvr}.x86_64.rpm" \
     "./openssh-clients-${nvr}.x86_64.rpm" "./openssh-server-${nvr}.x86_64.rpm"
   ```
3. 安装了服务端时，检查配置后再重启服务。
   ```bash
   sudo /usr/sbin/sshd -t && sudo systemctl restart sshd
   ```
4. 安装了客户端时，可用 `ssh -V` 验证版本。安装了服务端时，从另一终端测试能否重新登录。

## ❓ 常见问题（FAQ）

### 1. 为什么要静态链接 OpenSSL？
- 系统自带的 OpenSSL 版本可能过旧或存在兼容性问题。
- 静态链接可以确保 OpenSSH 使用的是打包时指定的 OpenSSL 版本，避免依赖系统库带来的不确定性。

### 2. 如何回退到系统自带的 OpenSSH？

先确认软件仓库中原发行版的三个 OpenSSH 包都可下载。通过主机控制台或其他管理通道，在同一次软件包事务中替换 `openssh`、`openssh-clients` 和 `openssh-server`。恢复需要的配置后，检查 `sshd -t`，并验证能登录。

## 免责声明
本项目提供的 OpenSSH RPM 包仅供学习和研究使用。生产环境使用本项目中的任何内容进行实际操作时，请务必谨慎，并自行承担相关风险。

风险提示：OpenSSH 升级涉及系统关键组件的更改，可能会导致系统不稳定或服务中断。在进行升级前，请确保已备份所有重要数据，并在测试环境中充分验证升级过程。

责任声明：本项目的维护者和贡献者不对因使用本项目内容而导致的任何直接或间接损失负责。用户在使用本项目时，应自行评估相关风险，并对自己的操作负责。

支持与维护：本项目为开源项目，维护者和贡献者将尽力提供支持和更新，但不保证项目的持续维护和问题修复。用户在使用过程中遇到问题，可以通过提交 issue 或 pull request 的方式与维护者进行交流。

法律合规：用户在使用本项目时，应遵守所在国家和地区的法律法规。任何因违反法律法规而导致的后果，由用户自行承担。

通过使用本项目，您即表示已阅读并同意上述免责声明条款。如果您不同意这些条款，请勿使用本项目。

感谢您的理解与支持！
