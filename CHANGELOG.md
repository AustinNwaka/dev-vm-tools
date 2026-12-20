# Changelog

All notable changes to vm-tools are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Versioning follows [Semantic Versioning](https://semver.org/).

## [1.5.0] — 2026-12-20

- Accept Docker Nginx package requirements and pull its requested official image without installing a conflicting native nginx service. Preserve the existing native/system Nginx contract.
- Add offline validation/mapping coverage; installation remains separate from discovery and migration.

## [1.4.0] — 2026-12-20

### Added

- Independent JSON requirements installer with a versioned data contract, validation-only default, explicit apply, pinned Python/uv/Node/pnpm runtimes and native/client/Docker database package modes on Debian/Ubuntu Linux. No discovery or migration behavior.
- Offline rejection/plan/dispatch tests and requirements-interface documentation. Native installations remain pending disposable-VM validation.

## [1.3.0] — 2026-11-09

### Added

- GitHub SSH setup: git `user.name` and `user.email`, an Ed25519 key when none exists, an SSH host entry for `github.com`, and upload through `gh ssh-key add` or instructions for https://github.com/settings/ssh/new
- `INSTALL_GITHUB_SSH`, `GIT_USER_NAME`, and `GIT_USER_EMAIL` in `config.env`. The setup is on by default and can be run alone with `--only github_ssh`

## [1.2.0] — 2026-11-05

### Added

- Optional Codex CLI, Claude Code, VS Code CLI (`code tunnel`), and code-server installers. All four are off by default and none of them are started or signed in by the script
- Daily CLI tools, on by default: GitHub CLI, lazygit, delta, bat, fd, zoxide, tmux, and shellcheck
- Optional Rust (rustup), just, yq, Neovim, kubectl, Helm, and k9s
- GitHub release installs verify the asset sha256 digest. kubectl verifies the upstream checksum. Claude Code on Linux uses the signed apt or dnf repository
- `--dry-run` no longer writes shell rc snippets

## [1.1.0] — 2026-07-23

### Added

- Categorised tool configuration and documentation into Core, IaC / DevOps, and Developer Experience
- Optional Ansible installation using `uv tool install ansible-core --with ansible`, with `ANSIBLE_VERSION` support
- Optional Terraform installation using HashiCorp's official Linux repositories or Homebrew tap

## [1.0.1] — 2026-06-16

### Fixed

- `install.sh` Go installation: SHA256 verification now extracts hash from JSON API (`go.dev/dl/?mode=json`) instead of broken `.sha256` URLs that return HTML redirects
- `install.sh` Node.js installation: suppress misleading nvm "Profile not found" warning (intentionally silenced since we manually control shell RC modifications)

## [1.0.0] — 2026-06-11

### Added

- `install.sh`: one-shot bootstrap for Ubuntu/Debian, RHEL family, macOS
- `config.env`: user-customisable flags and version pins for all tools
- OS detection (Debian / RHEL / macOS) with appropriate package managers
- Per-tool `INSTALL_<TOOL>` flags with `--only` / `--skip` CLI overrides
- `--dry-run` mode: prints all actions without executing
- `--config <path>` to load a custom env file
- Tools: git, nvm/Node LTS, pnpm, uv, ruff, Docker Engine (Ubuntu) / Podman (RHEL/macOS), Go (SHA256-verified), opencode, starship
- `bash_prompt.sh`: minimal bash PS1 showing CWD basename + git branch in colour; installed to `~/.config/bash_prompt.sh` and sourced from shell RC; mutually exclusive with starship via `INSTALL_BASH_PROMPT` / `INSTALL_STARSHIP` flags
- Optional extras: ripgrep, fzf, direnv, jq, make, curl, wget, unzip, htop, tree
- Automatic shell RC detection and PATH patching (bash / zsh)
- `install.log` per-run append log
- Supply-chain hardening: GPG-authenticated repos, Go tarball SHA256 verification, version pinning, HTTPS-only downloads
- `README.md` with usage, customisation, and security notes
- `CHANGELOG.md`
- `.gitignore`
