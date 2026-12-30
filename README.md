# Dev vm-tools

One-shot development VM bootstrap for **Ubuntu/Debian**, **RHEL family** (Fedora, CentOS Stream, Rocky, AlmaLinux), and **macOS**.

## Installed toolchain

| Category             | Tool                                                 | Purpose                                   | Install method                                |
| -------------------- | ---------------------------------------------------- | ----------------------------------------- | --------------------------------------------- |
| Core                 | **Git** (latest)                                     | Source control                            | apt-core PPA / dnf / brew                     |
| Core                 | **nvm** + **Node.js LTS**                            | JavaScript runtime + npm                  | nvm official script                           |
| Core                 | **pnpm**                                             | Fast Node package manager                 | get.pnpm.io                                   |
| Core                 | **uv**                                               | Python package & project manager          | astral.sh                                     |
| Core                 | **Go**                                               | Systems / cloud-native language           | go.dev (SHA256-verified)                      |
| Core                 | **Rust** _(optional)_                                | Systems language via rustup               | rustup official installer                     |
| Core                 | **jq**, **make**, **curl**, **wget**, **unzip**      | Standard dev utilities                    | system package manager                        |
| IaC / DevOps         | **Ansible**                                          | Infrastructure automation                 | `uv tool install ansible-core --with ansible` |
| IaC / DevOps         | **Terraform**                                        | Infrastructure provisioning               | HashiCorp official repo / Homebrew tap        |
| IaC / DevOps         | **kubectl** _(optional)_                             | Kubernetes CLI                            | dl.k8s.io (SHA256-verified)                   |
| IaC / DevOps         | **Helm** _(optional)_                                | Kubernetes package manager                | Official Helm installer / Homebrew            |
| IaC / DevOps         | **k9s** _(optional)_                                 | Kubernetes terminal UI                    | GitHub release (SHA256-verified)              |
| IaC / DevOps         | **Docker Engine** _(Ubuntu/Debian)_                  | Container runtime                         | Docker's official APT repo                    |
| IaC / DevOps         | **Podman** _(RHEL / macOS)_                          | Rootless container runtime                | dnf / brew                                    |
| Developer Experience | **ruff**                                             | Python linter + formatter                 | uv tool / astral.sh                           |
| Developer Experience | **opencode**                                         | AI coding assistant CLI                   | npm / pnpm global                             |
| Developer Experience | **GitHub CLI**                                       | PRs, issues, and releases                 | GitHub official repo / Homebrew               |
| Developer Experience | **GitHub SSH**                                       | Commit identity and `git@github.com`      | OpenSSH key, `gh ssh-key add`, or the website |
| Developer Experience | **lazygit**, **delta**                               | Git TUI and diff pager                    | GitHub release (SHA256-verified)              |
| Developer Experience | **bat**, **fd**, **zoxide**                          | Modern cat, find, and cd                  | OS package or GitHub release                  |
| Developer Experience | **tmux**, **shellcheck**                             | Terminal sessions and shell linting       | OS package / Homebrew                         |
| Developer Experience | **just**, **yq** _(optional)_                        | Command runner and YAML processor         | GitHub release (SHA256-verified)              |
| Developer Experience | **Neovim** _(optional)_                              | Terminal editor                           | GitHub release (SHA256-verified)              |
| Developer Experience | **Codex CLI** _(optional)_                           | OpenAI coding agent                       | chatgpt.com installer                         |
| Developer Experience | **Claude Code** _(optional)_                         | Anthropic coding agent                    | Signed apt/dnf repo, Homebrew, or installer   |
| Developer Experience | **VS Code CLI** _(optional)_                         | Hosts VS Code Server via `code tunnel`    | code.visualstudio.com                         |
| Developer Experience | **code-server** _(optional)_                         | Browser VS Code; not started by the script | code-server.dev installer                    |
| Developer Experience | **Bash git prompt**                                  | CWD basename + git branch in PS1          | `bash_prompt.sh` (sourced into `~/.bashrc`)   |
| Developer Experience | **Starship**                                         | Cross-shell prompt (alternative to above) | starship.rs                                   |
| Developer Experience | **ripgrep**, **fzf**, **direnv**, **htop**, **tree** | CLI workflow tools                        | system package manager                        |

## Install packages from a requirements report

Use the [requirements-file interface](REQUIREMENTS.md) to install reviewed package
versions on a target Linux host. Discovery and migration belong to external tools;
this interface only installs packages and pulls requested images.

```bash
./install.sh --requirements /secure/requirements.json --dry-run
./install.sh --requirements /secure/requirements.json --apply
```

## Tailscale

Run `./install.sh --only tailscale` or set `INSTALL_TAILSCALE=true` for a full
bootstrap. Linux uses the official Tailscale installer and systemd. macOS
uses the Homebrew formula and a system service. Use only one Tailscale
installation on macOS.

Open the printed link in a browser on any device and approve the VM within
five minutes. If the link expires, run `sudo tailscale up` again. Check
`tailscale status` and `tailscale ip` after approval. Connected machines
skip sign-in on subsequent runs.

## Quick start

```bash
git clone https://github.com/AustinNwaka/dev-vm-tools.git
cd dev-vm-tools
chmod +x install.sh

# Review/edit tool flags and versions first
cp -n .env.example config.env  # preserve existing settings
vim config.env

./install.sh
```

After the script finishes, restart your shell (or `source ~/.bashrc`) to pick up all `$PATH` changes.

## Usage

```
./install.sh [OPTIONS]

OPTIONS
  --dry-run               Print what would run; make no changes
  --config <path>         Use a custom config file (default: ./config.env)
  --only <tool> [tool…]   Install only the listed tools
  --skip <tool> [tool…]   Skip the listed tools
  --no-docker             Shorthand for --skip docker
  --no-golang             Shorthand for --skip golang
  --no-node               Shorthand for --skip node
  --no-opencode           Shorthand for --skip opencode
  -h, --help              Show usage
```

### Examples

```bash
# Dry-run first — see what will happen
./install.sh --dry-run

# Install everything except Docker and opencode
./install.sh --skip docker opencode

# Install only uv and ruff on a CI worker
./install.sh --only uv ruff

# Install IaC / DevOps tools only
./install.sh --only ansible terraform

# Turn on the agents and the VS Code tunnel CLI
./install.sh --only codex claude vscode_cli

# Browser VS Code, without starting it
./install.sh --only code_server

# Use a team-shared config
./install.sh --config /etc/vm-tools/team.env

# Prepare git identity and GitHub SSH on their own
./install.sh --only github_ssh
```

## Customisation (`config.env`)

Git ignores `config.env`, other local environment files and their backups.
The installer uses built-in defaults when `config.env` is absent. It never
loads the tracked [template](.env.example), even with `--config`. Only use
trusted configuration files because Bash executes their contents.

Edit `config.env` before running. Every tool has a `INSTALL_<TOOL>=true/false` flag.

```bash
# Disable tools you don't need
INSTALL_HTOP=false
INSTALL_STARSHIP=false   # set true to use starship instead of bash_prompt
INSTALL_BASH_PROMPT=false  # set false if using starship

# Agents and editors stay off until enabled
INSTALL_CODEX=true
INSTALL_CLAUDE=true
INSTALL_VSCODE_CLI=true

# Pin specific versions
NODE_VERSION="lts/iron"   # or "22", "20", etc.
GO_VERSION="go1.23.4"     # full tag, e.g. go1.23.4
PNPM_VERSION="9.15.0"     # leave empty for latest
ANSIBLE_VERSION="2.18.3"  # leave empty for latest ansible-core
```

`--only` and `--skip` take the lowercase flag name: `vscode_cli`, `code_server`, `github_ssh`, `gh`, `kubectl`.

## GitHub over SSH

With `INSTALL_GITHUB_SSH=true` (the default), the script prepares this machine to clone and push with `git@github.com`:

1. It sets `git config --global user.name` and `user.email` from `GIT_USER_NAME` and `GIT_USER_EMAIL`. When those are empty and the identity is not already configured, an interactive run asks for them.
2. It keeps an existing `~/.ssh/id_ed25519.pub`, `id_ecdsa.pub`, or `id_rsa.pub`. When none of those exist, it generates an Ed25519 key with no passphrase.
3. It points `github.com` at that key in `~/.ssh/config`, and sends `https://github.com/` URLs over SSH.
4. When `gh` is signed in, it uploads the public key with `gh ssh-key add`. Otherwise an interactive run starts `gh auth login` and then uploads the key. A run that cannot sign in prints the public key and https://github.com/settings/ssh/new.

Fill in the name and email in `config.env` for an unattended run. `./install.sh --skip github_ssh` leaves git identity and SSH keys alone.

Codex and Claude Code are installed, then left for you to sign in (`codex`, `claude`). The VS Code CLI is the official `code` binary; `code tunnel` starts VS Code Server after you accept the server license. `code-server` is the browser IDE and is not started or enabled as a service. delta becomes the git diff pager only when `core.pager` is still unset.

All flags and their defaults are documented in [`.env.example`](.env.example).

## Idempotency

Every installer function checks whether the tool is already present before installing. Re-running `install.sh` on an already-provisioned machine is safe and fast.

## Supply-chain hardening

| Concern                         | Mitigation                                                                                                                                                                             |
| ------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Tampered packages**           | All APT/dnf repos are authenticated with vendor GPG keys added before use                                                                                                              |
| **Malicious installer scripts** | All installer scripts are fetched over HTTPS from canonical vendor domains; Go tarball SHA256 is fetched separately and verified before extraction                                     |
| **Version pinning**             | `nvm` version is pinned in the script; Node/Go/pnpm can be pinned in `config.env`                                                                                                      |
| **Privilege escalation**        | `sudo` is only used where required (system-level installs); user-level tools (uv, pnpm, nvm) install into `$HOME`                                                                      |
| **No ambient authority**        | Installer scripts are limited to the vendor's own domain: uv, ruff, starship, rustup, Helm, Codex, Claude Code, and code-server |
| **GitHub release binaries**     | lazygit, delta, zoxide, just, yq, k9s, and Neovim are checked against the sha256 digest GitHub publishes for that asset |
| **Kubernetes CLI**              | kubectl is checked against the `.sha256` file from `dl.k8s.io` before it is installed |

## Log file

Every run appends to `install.log` (in the same directory). Check it for verbose output and errors:

```bash
tail -f install.log
```

## Container runtime notes

- **Ubuntu/Debian**: Docker Engine (not Docker Desktop) is installed from Docker's official APT repository. Your user is added to the `docker` group — log out and back in before running `docker` without `sudo`.
- **RHEL family**: Podman is used (native in dnf, rootless by default, daemonless). `podman-compose` is also installed.
- **macOS**: Podman via Homebrew. A Podman machine (VM) is initialised automatically. Run `podman machine start` before using containers.

## Adding new tools

1. Add an `INSTALL_<TOOL>` flag in `.env.example` and set its built-in default in `install.sh`.
2. Write an `install_<tool>()` function in `install.sh` following the existing pattern.
3. Call the function in `main()`.

## Version

See [CHANGELOG.md](CHANGELOG.md) for release history.
