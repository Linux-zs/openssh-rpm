# openssh-rpm

提供 OpenSSH RPM 构建配置，编译时静态链接随源码构建的 OpenSSL。

## 📦 仓库内容
- `openssh.spec`  
  1. 构建 spec 中锁定的 OpenSSH 版本，静态链接锁定的 OpenSSL 3.5 LTS 版本
  2. 默认启用 ssh-copy-id 及其 man 页面
  3. 去掉 strip 方便调试；关闭 debuginfo 减少体积
  4. 打包 PAM、SysV init 脚本、x11-askpass、gnome-askpass，并启用 Kerberos 5

## GitHub Actions 自动构建

修改 spec、构建脚本、源码校验文件或工作流的 PR，以及将这些改动推送到 `main`，都会触发构建。也可以在仓库的 **Actions → Build OpenSSH RPMs → Run workflow** 手动运行。

每次运行分别在 CentOS 7.9、AlmaLinux 8 和 AlmaLinux 9 容器中构建 x86_64 RPM。运行完成后，在 **Artifacts** 下载对应的 `openssh-rpm-el7-x86_64`、`openssh-rpm-el8-x86_64` 或 `openssh-rpm-el9-x86_64`，其中包含二进制 RPM 和源码 RPM。EL7 使用 CentOS Vault 归档仓库。

构建后，每个目标都在一个全新的同版本容器中校验 RPM 摘要并安装二进制包。验证步骤生成临时主机密钥和客户端密钥，检查 `sshd` 配置，再用非 root 用户通过回环地址完成启用 PAM 的公钥登录和远程命令执行。安装脚本报错或登录失败时，工作流会停止当前目标并保留日志。通过验证后才上传构建产物。

### 跟踪并发布 OpenSSH

**Track and release OpenSSH** 每天检查一次 OpenSSH 官方发布说明，也可以在默认分支上通过 Actions 手动运行。工作流校验最新 Portable 源码包的官方 SHA-256，从压缩包读取顶层目录，并在构建用的 `openssh.spec` 和 `sources.sha256` 中锁定新版本。

EL7、EL8、EL9 全部构建通过后，工作流将更新提交到默认分支，并创建 `openssh-<版本>` 标签。GitHub Release 随后发布各目标的二进制 RPM、源码 RPM 和 `SHA256SUMS`。如果上传中断，再次处理同一版本时会从已有标签重建并补发。已公开发布的版本会跳过。[GitHub Releases](https://github.com/Linux-zs/openssh-rpm/releases)

发布作业使用仓库内置的 `GITHUB_TOKEN`。仓库规则需要允许这个工作流向默认分支写入提交并创建发布标签。构建仍可独立运行。

### 跟踪 OpenSSL

**Track OpenSSL 3.5 LTS** 每天查询一次上游正式发行版，也可以在 Actions 手动运行。发现新的 3.5 补丁版本时，工作流会更新源码版本和 SHA-256、递增 RPM Release，创建或更新 PR，并在更新分支上运行 RPM 构建。合并 PR 后，后续构建使用新的锁定版本。

启用时，在 **Settings → Actions → General → Workflow permissions** 勾选 **Allow GitHub Actions to create and approve pull requests**。若 PR 上的检查提示 **Approve workflows to run**，具有写权限的维护者可以批准该次 PR 检查。

公开仓库连续 60 天无活动时，GitHub 会停用定时工作流，可在 Actions 中重新启用。[GitHub 定时工作流说明](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule)

## 🔧 自行打包方法
如果你希望自己打包 RPM，可以按照以下步骤操作：

0. 克隆仓库：
   ```bash
   git clone https://github.com/Linux-zs/openssh-rpm.git
   ```
1. 安装必要工具：
   ```bash
   yum groups install "Development Tools"
   yum install -y rpm-build rpmdevtools libXt-devel gcc make perl perl-IPC-Cmd perl-Time-Piece pam-devel zlib-devel krb5-devel gtk2-devel imake
   ```
   el8仓库如果没有imake的包，用下面链接安装：
   ```bash
   yum install -y https://www.rpmfind.net/linux/almalinux/8.10/PowerTools/x86_64/os/Packages/imake-1.0.7-11.el8.x86_64.rpm
   ```
2. 初始化打包目录：
   ```bash
   rpmdev-setuptree
   cp openssh-rpm/openssh.spec ~/rpmbuild/SPECS/
   ```
3. 下载源码包（根据 openssh.spec 中的定义）：
   ```bash
   cd ~/rpmbuild/SPECS/
   spectool -g -R openssh.spec
   ```
4. 开始打包：
   ```bash
   rpmbuild -ba openssh.spec
   ```
5. 打包完成后，生成的 RPM 包会出现在：
   ```bash
   ~/rpmbuild/RPMS/
   ```
⚠️ **升级建议必备份以下文件**  
> `/etc/ssh/sshd_config`  
> `/etc/ssh/ssh_config`  
> `/etc/pam.d/sshd`  
> 以及所有 `/etc/ssh/ssh_host_*key` 私钥文件

如果这些文件没有自定义修改过，升级通常会尝试覆盖这些配置，比如默认不允许root登录等。如果修改过，则会创建一个带有.rpmnew后缀新的文件，用户可根据自己情况决定使用哪一个。

## 🚀 安装 / 升级流程

1. 下载已构建好的 RPM 包（或使用你自己打包生成的 RPM）。
2. 安装或升级：
   ```bash
   yum localinstall openssh-<version>.rpm openssh-server-<version>.rpm openssh-clients-<version>.rpm
   ```
3. 重启sshd服务
   ```bash
   systemctl restart sshd
   ```
   如果你的配置文件修改过，升级后会新生成.rpmnew后缀的文件，如果没有修改过，升级会覆盖原本的配置文件
4. 验证
   ```bash
   ssh -V
   ```
## ❓ 常见问题（FAQ）

### 1. 为什么要静态链接 OpenSSL？
- 系统自带的 OpenSSL 版本可能过旧或存在兼容性问题。
- 静态链接可以确保 OpenSSH 使用的是打包时指定的 OpenSSL 版本，避免依赖系统库带来的不确定性。

### 2. 如何回退到系统自带的 OpenSSH？
- 如果需要回退，可以先卸载本项目的 RPM 包：
   ```bash
   yum remove openssh openssh-server openssh-clients
   yum install -y openssh openssh-server openssh-clients
   ```

## 免责声明
本项目提供的 OpenSSH RPM 包仅供学习和研究使用。生产环境使用本项目中的任何内容进行实际操作时，请务必谨慎，并自行承担相关风险。

风险提示：OpenSSH 升级涉及系统关键组件的更改，可能会导致系统不稳定或服务中断。在进行升级前，请确保已备份所有重要数据，并在测试环境中充分验证升级过程。

责任声明：本项目的维护者和贡献者不对因使用本项目内容而导致的任何直接或间接损失负责。用户在使用本项目时，应自行评估相关风险，并对自己的操作负责。

支持与维护：本项目为开源项目，维护者和贡献者将尽力提供支持和更新，但不保证项目的持续维护和问题修复。用户在使用过程中遇到问题，可以通过提交 issue 或 pull request 的方式与维护者进行交流。

法律合规：用户在使用本项目时，应遵守所在国家和地区的法律法规。任何因违反法律法规而导致的后果，由用户自行承担。

通过使用本项目，您即表示已阅读并同意上述免责声明条款。如果您不同意这些条款，请勿使用本项目。

感谢您的理解与支持！
