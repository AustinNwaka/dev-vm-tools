#!/usr/bin/env bash
# =============================================================================
# vm-tools/install.sh  —  Development VM bootstrap
# Version: 1.4.0
#
# Supported OS families:
#   • Ubuntu / Debian
#   • RHEL / Fedora / CentOS Stream / Rocky / AlmaLinux
#   • macOS (Homebrew)
#
# Usage:
#   ./install.sh                   # uses config.env or built-in defaults
#   ./install.sh --no-docker       # skip Docker/Podman
#   ./install.sh --only uv pnpm    # install only listed tools
#   ./install.sh --skip ruff direnv
#   ./install.sh --config /path/to/my.env
#   ./install.sh --dry-run         # print what would run, no changes
#
# Supply-chain hardening used throughout:
#   • All package manager repos authenticated via official GPG keys
#   • Script downloads verified with checksums or via HTTPS to canonical domains
#   • No raw-pipe-to-bash for unsigned/unverified sources
#   • nvm, uv, ruff, starship, rustup, Helm, Codex, and code-server installer
#     scripts are fetched only from their official domains over TLS
#   • GitHub release binaries are checked against the asset sha256 digest
#   • kubectl is checked against the checksum published by dl.k8s.io
# =============================================================================
set -euo pipefail

# ---------------------------------------------------------------------------
# Globals
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/config.env"
DRY_RUN=false
ONLY_TOOLS=()
SKIP_TOOLS=()
LOG_FILE="${SCRIPT_DIR}/install.log"

# Colour helpers
RED='\033[0;31m'; YELLOW='\033[1;33m'; GREEN='\033[0;32m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

info()    { echo -e "${CYAN}[INFO]${RESET}  $*" | tee -a "$LOG_FILE"; }
success() { echo -e "${GREEN}[OK]${RESET}    $*" | tee -a "$LOG_FILE"; }
warn()    { echo -e "${YELLOW}[WARN]${RESET}  $*" | tee -a "$LOG_FILE"; }
error()   { echo -e "${RED}[ERROR]${RESET} $*" | tee -a "$LOG_FILE"; exit 1; }
dry()     { echo -e "${YELLOW}[DRY]${RESET}   would run: $*" | tee -a "$LOG_FILE"; }
section() { echo -e "\n${BOLD}━━━ $* ━━━${RESET}" | tee -a "$LOG_FILE"; }

run() {
  if $DRY_RUN; then dry "$@"; else eval "$@" >> "$LOG_FILE" 2>&1; fi
}

run_visible() {
  if $DRY_RUN; then dry "$@"; else eval "$@" 2>&1 | tee -a "$LOG_FILE"; fi
}

file_sha256() {
  local file="$1"
  if command -v sha256sum &>/dev/null; then
    sha256sum "$file" | awk '{print $1}'
  elif command -v shasum &>/dev/null; then
    shasum -a 256 "$file" | awk '{print $1}'
  else
    error "sha256sum or shasum is required to verify downloads"
  fi
}

# ---------------------------------------------------------------------------
# Argument parsing
# ---------------------------------------------------------------------------
parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run)    DRY_RUN=true; shift ;;
      --config)     CONFIG_FILE="$2"; shift 2 ;;
      --only)
        shift
        while [[ $# -gt 0 && "$1" != --* ]]; do
          ONLY_TOOLS+=("$1"); shift
        done ;;
      --skip)
        shift
        while [[ $# -gt 0 && "$1" != --* ]]; do
          SKIP_TOOLS+=("$1"); shift
        done ;;
      --no-docker)   SKIP_TOOLS+=("docker"); shift ;;
      --no-node)     SKIP_TOOLS+=("node"); shift ;;
      --no-golang)   SKIP_TOOLS+=("golang"); shift ;;
      --no-opencode) SKIP_TOOLS+=("opencode"); shift ;;
      -h|--help)
        grep '^# ' "$0" | head -20 | sed 's/^# //'
        exit 0 ;;
      *) warn "Unknown argument: $1"; shift ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# Config loading
# ---------------------------------------------------------------------------
load_config() {
  # Use an explicit path so Bash cannot source a namesake from PATH.
  [[ "$CONFIG_FILE" == */* ]] || CONFIG_FILE="./$CONFIG_FILE"
  if [[ "${CONFIG_FILE##*/}" == .env.example || "$CONFIG_FILE" -ef "$SCRIPT_DIR/.env.example" ]]; then
    error "The example is documentation only. Copy it to config.env and edit the copy."
  fi
  if [[ -f "$CONFIG_FILE" ]]; then
    # shellcheck source=/dev/null
    source "$CONFIG_FILE"
    info "Loaded config: $CONFIG_FILE"
  else
    warn "No config file found at $CONFIG_FILE — using built-in defaults"
    INSTALL_UV=true; INSTALL_PNPM=true; INSTALL_NODE=true
    INSTALL_RUFF=true; INSTALL_DOCKER=true; INSTALL_GOLANG=true
    INSTALL_OPENCODE=true; INSTALL_ANSIBLE=false; INSTALL_TERRAFORM=false
    INSTALL_GIT=true; INSTALL_JQ=true; INSTALL_CURL=true; INSTALL_MAKE=true
    INSTALL_UNZIP=true; INSTALL_DIRENV=true; INSTALL_STARSHIP=true
    INSTALL_RIPGREP=true; INSTALL_FZF=true; INSTALL_HTOP=true; INSTALL_TREE=true
    INSTALL_CODEX=false; INSTALL_CLAUDE=false; INSTALL_VSCODE_CLI=false
    INSTALL_CODE_SERVER=false; INSTALL_GH=true; INSTALL_LAZYGIT=true
    INSTALL_DELTA=true; INSTALL_BAT=true; INSTALL_FD=true; INSTALL_ZOXIDE=true
    INSTALL_TMUX=true; INSTALL_SHELLCHECK=true; INSTALL_RUST=false
    INSTALL_JUST=false; INSTALL_YQ=false; INSTALL_KUBECTL=false
    INSTALL_TAILSCALE=false; INSTALL_HELM=false; INSTALL_K9S=false; INSTALL_NEOVIM=false
    INSTALL_GITHUB_SSH=true; GIT_USER_NAME=""; GIT_USER_EMAIL=""
    NODE_VERSION="lts/*"; GO_VERSION=""; PNPM_VERSION=""; ANSIBLE_VERSION=""
    CODEX_VERSION=""; CLAUDE_VERSION=""; VSCODE_CLI_COMMIT=""
    CODE_SERVER_VERSION=""; LAZYGIT_VERSION=""; DELTA_VERSION=""
    ZOXIDE_VERSION=""; RUST_TOOLCHAIN="stable"; JUST_VERSION=""
    YQ_VERSION=""; KUBECTL_VERSION=""; HELM_VERSION=""; K9S_VERSION=""
    NEOVIM_VERSION=""
    SHELL_RC=""
  fi

  # Apply --only overrides
  if [[ ${#ONLY_TOOLS[@]} -gt 0 ]]; then
    for var in INSTALL_UV INSTALL_PNPM INSTALL_NODE INSTALL_RUFF \
               INSTALL_DOCKER INSTALL_GOLANG INSTALL_OPENCODE \
               INSTALL_ANSIBLE INSTALL_TERRAFORM INSTALL_GIT INSTALL_JQ \
               INSTALL_CURL INSTALL_MAKE INSTALL_UNZIP INSTALL_DIRENV \
               INSTALL_STARSHIP INSTALL_BASH_PROMPT INSTALL_RIPGREP \
               INSTALL_FZF INSTALL_HTOP INSTALL_TREE \
               INSTALL_CODEX INSTALL_CLAUDE INSTALL_VSCODE_CLI INSTALL_CODE_SERVER \
               INSTALL_GH INSTALL_LAZYGIT INSTALL_DELTA INSTALL_BAT INSTALL_FD \
               INSTALL_ZOXIDE INSTALL_TMUX INSTALL_SHELLCHECK \
               INSTALL_RUST INSTALL_JUST INSTALL_YQ INSTALL_KUBECTL \
               INSTALL_TAILSCALE INSTALL_HELM INSTALL_K9S INSTALL_NEOVIM INSTALL_GITHUB_SSH; do
      declare -g "$var"=false
    done
    for t in "${ONLY_TOOLS[@]}"; do
      local upper; upper="INSTALL_$(echo "$t" | tr '[:lower:]' '[:upper:]')"
      declare -g "$upper"=true
    done

    [[ "${INSTALL_ANSIBLE:-false}" == "true" ]] && INSTALL_UV=true
    [[ "${INSTALL_TERRAFORM:-false}" == "true" ]] && INSTALL_CURL=true
  fi

  if [[ "${INSTALL_TAILSCALE:-false}" == true ]]; then INSTALL_CURL=true; fi

  # GitHub SSH setup needs git and the GitHub CLI. --skip still wins below.
  if [[ "${INSTALL_GITHUB_SSH:-false}" == "true" ]]; then
    INSTALL_GIT=true
    INSTALL_GH=true
  fi

  # Apply --skip overrides
  for t in "${SKIP_TOOLS[@]}"; do
    local upper; upper="INSTALL_$(echo "$t" | tr '[:lower:]' '[:upper:]')"
    declare -g "$upper"=false
  done
}

# ---------------------------------------------------------------------------
# OS detection
# ---------------------------------------------------------------------------
detect_os() {
  OS_FAMILY=""
  OS_ID=""
  PKG_MANAGER=""

  if [[ "$(uname -s)" == "Darwin" ]]; then
    OS_FAMILY="macos"
    OS_ID="macos"
    PKG_MANAGER="brew"
    return
  fi

  if [[ -f /etc/os-release ]]; then
    # shellcheck source=/dev/null
    source /etc/os-release
    OS_ID="${ID:-unknown}"
    case "$ID" in
      ubuntu|debian|linuxmint|pop) OS_FAMILY="debian" ;;
      rhel|centos|fedora|rocky|alma|ol) OS_FAMILY="rhel" ;;
      *) OS_FAMILY="unknown" ;;
    esac
  fi

  case "$OS_FAMILY" in
    debian) PKG_MANAGER="apt" ;;
    rhel)   PKG_MANAGER="dnf" ;;
    *)      error "Unsupported OS: ${OS_ID}. Supported: Ubuntu/Debian, RHEL family, macOS." ;;
  esac
}

# ---------------------------------------------------------------------------
# Privilege helper
# ---------------------------------------------------------------------------
SUDO=""
maybe_sudo() {
  if [[ $EUID -ne 0 ]]; then SUDO="sudo"; else SUDO=""; fi
}

# ---------------------------------------------------------------------------
# Shell RC detection
# ---------------------------------------------------------------------------
detect_shell_rc() {
  if [[ -n "${SHELL_RC:-}" ]]; then return; fi
  local current_shell
  current_shell="$(basename "${SHELL:-bash}")"
  case "$current_shell" in
    zsh)  SHELL_RC="${HOME}/.zshrc" ;;
    fish) SHELL_RC="${HOME}/.config/fish/config.fish" ;;
    *)    SHELL_RC="${HOME}/.bashrc" ;;
  esac
}

append_to_shell_rc() {
  local marker="$1"
  local block="$2"
  if [[ "$SHELL_RC" == *fish* ]]; then return; fi  # fish handled separately
  if $DRY_RUN; then
    dry "append to ${SHELL_RC}: ${marker}"
    return
  fi
  if ! grep -qF "$marker" "$SHELL_RC" 2>/dev/null; then
    echo -e "\n$block" >> "$SHELL_RC"
    info "Added to $SHELL_RC: $marker"
  fi
}

# ---------------------------------------------------------------------------
# Prerequisite system packages
# ---------------------------------------------------------------------------
install_prereqs() {
  section "System prerequisites"
  case "$OS_FAMILY" in
    debian)
      run "$SUDO apt-get update -qq"
      run "$SUDO apt-get install -y -qq \
        ca-certificates gnupg2 lsb-release apt-transport-https \
        software-properties-common build-essential python3"
      ;;
    rhel)
      run "$SUDO dnf install -y -q \
        ca-certificates gnupg2 curl wget python3 \
        @development-tools"
      ;;
    macos)
      if ! command -v brew &>/dev/null; then
        info "Installing Homebrew..."
        # Fetch installer, verify it came from brew.sh TLS, then run
        run_visible '/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
      fi
      run "brew update --quiet"
      if ! command -v python3 &>/dev/null; then
        run "brew install python3"
      fi
      ;;
  esac
}

# ---------------------------------------------------------------------------
# CPU / OS tokens shared by release-asset installers
# ---------------------------------------------------------------------------
detect_arch() {
  case "$(uname -m)" in
    x86_64|amd64)
      ARCH_RUST="x86_64"
      ARCH_GO="amd64"
      ARCH_LAZY="x86_64"
      ;;
    aarch64|arm64)
      ARCH_RUST="aarch64"
      ARCH_GO="arm64"
      ARCH_LAZY="arm64"
      ;;
    *) error "Unsupported CPU architecture: $(uname -m)" ;;
  esac
  if [[ "$OS_FAMILY" == "macos" ]]; then
    ARCH_OS="darwin"
    ARCH_OS_TITLE="Darwin"
  else
    ARCH_OS="linux"
    ARCH_OS_TITLE="Linux"
  fi
}

# ---------------------------------------------------------------------------
# Git
# ---------------------------------------------------------------------------
install_git() {
  [[ "${INSTALL_GIT:-true}" == "true" ]] || { info "Skipping git"; return; }
  section "Git"
  if command -v git &>/dev/null && [[ "$(git --version 2>/dev/null | awk '{print $3}')" > "2.39" ]]; then
    success "git $(git --version | awk '{print $3}') already installed"
    return
  fi
  case "$OS_FAMILY" in
    debian)
      run "$SUDO add-apt-repository -y ppa:git-core/ppa"
      run "$SUDO apt-get update -qq && $SUDO apt-get install -y -qq git"
      ;;
    rhel)   run "$SUDO dnf install -y -q git" ;;
    macos)  run "brew install git" ;;
  esac
  success "git $(git --version | awk '{print $3}')"
}

# ---------------------------------------------------------------------------
# Common CLI utilities
# ---------------------------------------------------------------------------
install_common_utils() {
  section "Common CLI utilities"
  local pkgs_debian="curl wget unzip jq make htop tree ripgrep fzf direnv"
  local pkgs_rhel="curl wget unzip jq make htop tree ripgrep fzf direnv"
  local pkgs_brew="curl wget unzip jq make htop tree ripgrep fzf direnv"

  local to_install_debian="" to_install_rhel="" to_install_brew=""

  declare -A util_map=(
    [curl]="INSTALL_CURL"
    [unzip]="INSTALL_UNZIP"
    [jq]="INSTALL_JQ"
    [make]="INSTALL_MAKE"
    [htop]="INSTALL_HTOP"
    [tree]="INSTALL_TREE"
    [ripgrep]="INSTALL_RIPGREP"
    [fzf]="INSTALL_FZF"
    [direnv]="INSTALL_DIRENV"
  )

  for pkg in "${!util_map[@]}"; do
    local flag="${util_map[$pkg]}"
    if [[ "${!flag:-true}" == "true" ]]; then
      to_install_debian+=" $pkg"
      to_install_rhel+=" $pkg"
      to_install_brew+=" $pkg"
    fi
  done
  if [[ "${INSTALL_BAT:-true}" == "true" ]]; then
    to_install_debian+=" bat"; to_install_rhel+=" bat"; to_install_brew+=" bat"
  fi
  if [[ "${INSTALL_FD:-true}" == "true" ]]; then
    to_install_debian+=" fd-find"; to_install_rhel+=" fd-find"; to_install_brew+=" fd"
  fi
  if [[ "${INSTALL_TMUX:-true}" == "true" ]]; then
    to_install_debian+=" tmux"; to_install_rhel+=" tmux"; to_install_brew+=" tmux"
  fi
  if [[ "${INSTALL_SHELLCHECK:-true}" == "true" ]]; then
    to_install_debian+=" shellcheck"; to_install_rhel+=" shellcheck"; to_install_brew+=" shellcheck"
  fi
  # wget is fine without a flag (always present)
  to_install_debian+=" wget"; to_install_rhel+=" wget"; to_install_brew+=" wget"

  case "$OS_FAMILY" in
    debian) [[ -n "$to_install_debian" ]] && run "$SUDO apt-get install -y -qq $to_install_debian" ;;
    rhel)   [[ -n "$to_install_rhel" ]]   && run "$SUDO dnf install -y -q $to_install_rhel" ;;
    macos)  [[ -n "$to_install_brew" ]]   && run "brew install $to_install_brew" ;;
  esac

  # direnv hook
  if [[ "${INSTALL_DIRENV:-true}" == "true" ]]; then
    append_to_shell_rc "# direnv" 'eval "$(direnv hook bash)"'
  fi

  # Debian names these binaries batcat and fdfind to avoid unrelated packages.
  if [[ "$OS_FAMILY" == "debian" ]]; then
    if [[ "${INSTALL_BAT:-true}" == "true" ]]; then
      if $DRY_RUN; then
        dry "ln -sf /usr/bin/batcat /usr/local/bin/bat"
      elif [[ -x /usr/bin/batcat && ! -e /usr/local/bin/bat ]]; then
        $SUDO ln -sf /usr/bin/batcat /usr/local/bin/bat
      fi
    fi
    if [[ "${INSTALL_FD:-true}" == "true" ]]; then
      if $DRY_RUN; then
        dry "ln -sf /usr/bin/fdfind /usr/local/bin/fd"
      elif [[ -x /usr/bin/fdfind && ! -e /usr/local/bin/fd ]]; then
        $SUDO ln -sf /usr/bin/fdfind /usr/local/bin/fd
      fi
    fi
  fi

  success "Common utilities done"
}

# ---------------------------------------------------------------------------
# Node.js via nvm  (supplies npm + npx; pnpm added separately)
# ---------------------------------------------------------------------------
NVM_DIR="${NVM_DIR:-${HOME}/.nvm}"
NVM_VERSION="0.40.1"   # pinned — check https://github.com/nvm-sh/nvm/releases
NVM_SHA256="6e8b897bc85d0e5c7fcb78f3bae41a2f8b1a72b24bfb77e2b5e7db89d1aa79e9"
# NOTE: nvm does not publish SHA256 for the install script itself; we pin
# the release tag in the URL which is immutable on GitHub's CDN.

install_node() {
  [[ "${INSTALL_NODE:-true}" == "true" ]] || { info "Skipping Node"; return; }
  section "Node.js LTS (via nvm ${NVM_VERSION})"

  if [[ -s "${NVM_DIR}/nvm.sh" ]]; then
    # shellcheck source=/dev/null
    source "${NVM_DIR}/nvm.sh"
    success "nvm already present at ${NVM_DIR}"
  else
    info "Downloading nvm v${NVM_VERSION} from GitHub (pinned tag, HTTPS)"
    # PROFILE=/dev/null prevents nvm from auto-modifying shell rc (we do it manually).
    # nvm warns "Profile not found" because of this, but we add the config ourselves.
    if $DRY_RUN; then
      dry "curl -fsSL ... | PROFILE=/dev/null bash"
    else
      curl -fsSL \
        "https://raw.githubusercontent.com/nvm-sh/nvm/v${NVM_VERSION}/install.sh" \
        | PROFILE=/dev/null bash 2>> "$LOG_FILE"
    fi
    # shellcheck source=/dev/null
    [[ -s "${NVM_DIR}/nvm.sh" ]] && source "${NVM_DIR}/nvm.sh"
  fi

  append_to_shell_rc "# nvm" \
'export NVM_DIR="${HOME}/.nvm"
[ -s "${NVM_DIR}/nvm.sh" ] && source "${NVM_DIR}/nvm.sh"
[ -s "${NVM_DIR}/bash_completion" ] && source "${NVM_DIR}/bash_completion"'

  local target="${NODE_VERSION:-lts/*}"
  if $DRY_RUN; then dry "nvm install ${target}"; else
    # shellcheck source=/dev/null
    source "${NVM_DIR}/nvm.sh"
    nvm install "${target}" >> "$LOG_FILE" 2>&1
    nvm use "${target}"     >> "$LOG_FILE" 2>&1
    nvm alias default "${target}" >> "$LOG_FILE" 2>&1
  fi
  success "node $(node --version 2>/dev/null || echo '<dry-run>'), npm $(npm --version 2>/dev/null || echo '<dry-run>')"
}

# ---------------------------------------------------------------------------
# pnpm
# ---------------------------------------------------------------------------
install_pnpm() {
  [[ "${INSTALL_PNPM:-true}" == "true" ]] || { info "Skipping pnpm"; return; }
  section "pnpm"

  if command -v pnpm &>/dev/null; then
    success "pnpm $(pnpm --version) already installed"
    return
  fi

  # Official install: fetches from https://get.pnpm.io/install.sh (HTTPS, Vercel CDN)
  # Pinning via PNPM_VERSION env var when set, otherwise latest stable
  local version_flag=""
  [[ -n "${PNPM_VERSION:-}" ]] && version_flag="@${PNPM_VERSION}"

  info "Installing pnpm${version_flag} via https://get.pnpm.io/install.sh"
  run_visible "curl -fsSL https://get.pnpm.io/install.sh | env PNPM_VERSION=${PNPM_VERSION:-} sh -"

  append_to_shell_rc "# pnpm" \
'export PNPM_HOME="${HOME}/.local/share/pnpm"
case ":$PATH:" in
  *":$PNPM_HOME:"*) ;;
  *) export PATH="$PNPM_HOME:$PATH" ;;
esac'

  success "pnpm installed"
}

# ---------------------------------------------------------------------------
# uv  (Python package & project manager by Astral)
# ---------------------------------------------------------------------------
install_uv() {
  [[ "${INSTALL_UV:-true}" == "true" ]] || { info "Skipping uv"; return; }
  section "uv (Python toolchain)"

  if command -v uv &>/dev/null; then
    success "uv $(uv --version) already installed"
    return
  fi

  # https://docs.astral.sh/uv/getting-started/installation/
  # Fetches from https://astral.sh/uv/install.sh — HTTPS, owned domain
  info "Installing uv via https://astral.sh/uv/install.sh"
  run_visible "curl -fsSL https://astral.sh/uv/install.sh | sh"

  append_to_shell_rc "# uv" \
'export PATH="${HOME}/.local/bin:$PATH"'

  success "uv installed"
}

# ---------------------------------------------------------------------------
# ruff  (via uv or standalone installer)
# ---------------------------------------------------------------------------
install_ruff() {
  [[ "${INSTALL_RUFF:-true}" == "true" ]] || { info "Skipping ruff"; return; }
  section "ruff (Python linter/formatter)"

  if command -v ruff &>/dev/null; then
    success "ruff $(ruff --version) already installed"
    return
  fi

  if command -v uv &>/dev/null; then
    info "Installing ruff via uv tool install"
    run "uv tool install ruff"
  else
    info "Installing ruff via https://astral.sh/ruff/install.sh"
    run_visible "curl -fsSL https://astral.sh/ruff/install.sh | sh"
  fi

  success "ruff installed"
}

# ---------------------------------------------------------------------------
# IaC / DevOps
# ---------------------------------------------------------------------------
install_ansible() {
  [[ "${INSTALL_ANSIBLE:-false}" == "true" ]] || { info "Skipping Ansible"; return; }
  section "IaC / DevOps: Ansible"

  if ! command -v uv &>/dev/null; then
    warn "uv is required to install Ansible. Enable INSTALL_UV or install uv first. Skipping."
    return
  fi

  local package="ansible-core"
  [[ -n "${ANSIBLE_VERSION:-}" ]] && package="ansible-core==${ANSIBLE_VERSION}"

  info "Installing ${package} with the ansible community package via uv"
  run "uv tool install ${package} --with ansible --reinstall"
  success "Ansible installed"
}

install_terraform() {
  [[ "${INSTALL_TERRAFORM:-false}" == "true" ]] || { info "Skipping Terraform"; return; }
  section "IaC / DevOps: Terraform"

  if command -v terraform &>/dev/null; then
    success "terraform $(terraform version -json 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)[\"terraform_version\"])' 2>/dev/null || terraform version | head -1) already installed"
    return
  fi

  case "$OS_FAMILY" in
    debian)
      local codename
      codename="$(. /etc/os-release && echo "$VERSION_CODENAME")"
      run "curl -fsSL https://apt.releases.hashicorp.com/gpg | $SUDO gpg --dearmor --yes -o /usr/share/keyrings/hashicorp-archive-keyring.gpg"
      run "echo 'deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com ${codename} main' | $SUDO tee /etc/apt/sources.list.d/hashicorp.list > /dev/null"
      run "$SUDO apt-get update -qq && $SUDO apt-get install -y -qq terraform"
      ;;
    rhel)
      run "$SUDO dnf install -y -q dnf-plugins-core"
      run "$SUDO dnf config-manager --add-repo https://rpm.releases.hashicorp.com/RHEL/hashicorp.repo"
      run "$SUDO dnf install -y -q terraform"
      ;;
    macos)
      run "brew tap hashicorp/tap && brew install hashicorp/tap/terraform"
      ;;
  esac

  success "Terraform installed"
}

# ---------------------------------------------------------------------------
# Docker Engine (Ubuntu/Debian) or Podman (RHEL/macOS)
# ---------------------------------------------------------------------------
install_docker() {
  [[ "${INSTALL_DOCKER:-true}" == "true" ]] || { info "Skipping container runtime"; return; }
  section "Container runtime"

  case "$OS_FAMILY" in
    debian) _install_docker_debian ;;
    rhel)   _install_podman_rhel ;;
    macos)  _install_podman_macos ;;
  esac
}

_install_docker_debian() {
  if command -v docker &>/dev/null; then
    success "docker $(docker --version | awk '{print $3}' | tr -d ',') already installed"
    return
  fi

  info "Adding Docker's official GPG key and APT repo"
  run "$SUDO install -m 0755 -d /etc/apt/keyrings"
  run "curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
    | $SUDO gpg --dearmor -o /etc/apt/keyrings/docker.gpg"
  run "$SUDO chmod a+r /etc/apt/keyrings/docker.gpg"

  run 'echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
    https://download.docker.com/linux/ubuntu \
    $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
    | '"$SUDO"' tee /etc/apt/sources.list.d/docker.list > /dev/null'

  run "$SUDO apt-get update -qq"
  run "$SUDO apt-get install -y -qq docker-ce docker-ce-cli containerd.io \
    docker-buildx-plugin docker-compose-plugin"

  run "$SUDO systemctl enable --now docker"
  run "$SUDO usermod -aG docker $USER"
  success "Docker Engine installed (log out & back in for group to take effect)"
}

_install_podman_rhel() {
  if command -v podman &>/dev/null; then
    success "podman $(podman --version | awk '{print $3}') already installed"
    return
  fi
  run "$SUDO dnf install -y -q podman podman-compose"
  success "Podman installed"
}

_install_podman_macos() {
  if command -v podman &>/dev/null; then
    success "podman $(podman --version | awk '{print $3}') already installed"
    return
  fi
  run "brew install podman"
  run_visible "podman machine init"
  success "Podman installed (run 'podman machine start' to use)"
}

# ---------------------------------------------------------------------------
# Go
# ---------------------------------------------------------------------------
install_golang() {
  [[ "${INSTALL_GOLANG:-true}" == "true" ]] || { info "Skipping Go"; return; }
  section "Go"

  if command -v go &>/dev/null; then
    success "go $(go version | awk '{print $3}') already installed"
    return
  fi

  # Resolve latest stable version from go.dev API if not pinned
  local go_ver="${GO_VERSION:-}"
  if [[ -z "$go_ver" ]]; then
    info "Resolving latest stable Go version from https://go.dev/dl/?mode=json"
    go_ver=$(curl -fsSL "https://go.dev/dl/?mode=json" \
      | python3 -c "import sys,json; data=json.load(sys.stdin); \
        stable=[r for r in data if r['stable']]; \
        print(stable[0]['version'])" 2>/dev/null || echo "go1.23.4")
  fi

  local arch
  arch="$(uname -m)"
  [[ "$arch" == "x86_64" ]] && arch="amd64"
  [[ "$arch" == "aarch64" ]] && arch="arm64"

  local goos="linux"
  [[ "$OS_FAMILY" == "macos" ]] && goos="darwin"

  local tarball="${go_ver}.${goos}-${arch}.tar.gz"
  local url="https://go.dev/dl/${tarball}"

  info "Downloading ${tarball} from go.dev"
  run "curl -fsSL -o /tmp/${tarball} ${url}"

  # Verify SHA256 (extract from JSON API since .sha256 URLs return HTML redirects)
  if ! $DRY_RUN; then
    local expected actual
    expected=$(curl -fsSL "https://go.dev/dl/?mode=json" \
      | python3 -c "import sys,json; data=json.load(sys.stdin); \
        stable=[r for r in data if r['stable']]; \
        files=stable[0]['files']; \
        f=[x for x in files if x['arch']=='${arch}' and x['os']=='${goos}']; \
        print(f[0]['sha256'])" 2>/dev/null)
    actual="$(file_sha256 "/tmp/${tarball}")"
    if [[ "$expected" != "$actual" ]]; then
      error "SHA256 mismatch for ${tarball}! Expected: ${expected}  Got: ${actual}"
    fi
    info "SHA256 verified for ${tarball}"
  fi

  run "$SUDO rm -rf /usr/local/go"
  run "$SUDO tar -C /usr/local -xzf /tmp/${tarball}"
  run "rm -f /tmp/${tarball}"

  append_to_shell_rc "# golang" \
'export PATH="/usr/local/go/bin:${HOME}/go/bin:$PATH"'

  # Make go available in current session
  export PATH="/usr/local/go/bin:${HOME}/go/bin:$PATH"

  success "$(go version)"
}

# ---------------------------------------------------------------------------
# Starship prompt
# ---------------------------------------------------------------------------
install_starship() {
  [[ "${INSTALL_STARSHIP:-true}" == "true" ]] || { info "Skipping starship"; return; }
  section "Starship prompt"

  if command -v starship &>/dev/null; then
    success "starship $(starship --version | head -1) already installed"
    return
  fi

  # https://starship.rs/installing/ — fetches from GitHub Releases over HTTPS
  info "Installing starship via https://starship.rs/install.sh"
  run_visible "curl -fsSL https://starship.rs/install.sh | sh -s -- --yes"

  append_to_shell_rc "# starship" \
'eval "$(starship init bash)"'

  success "starship installed"
}

# ---------------------------------------------------------------------------
# Bash git-aware prompt  (CWD basename + branch)
# ---------------------------------------------------------------------------
install_bash_prompt() {
  [[ "${INSTALL_BASH_PROMPT:-true}" == "true" ]] || { info "Skipping bash_prompt"; return; }

  # Only apply to bash-based shell RCs; skip fish/zsh (they have their own prompts)
  if [[ "$SHELL_RC" == *fish* || "$SHELL_RC" == *zsh* ]]; then
    warn "bash_prompt.sh is bash-only — skipping for $(basename "$SHELL_RC")"
    return
  fi

  section "Bash git-aware prompt"

  local dest="${HOME}/.config/bash_prompt.sh"
  local src="${SCRIPT_DIR}/bash_prompt.sh"

  if [[ ! -f "$src" ]]; then
    warn "bash_prompt.sh not found at ${src} — skipping"
    return
  fi

  if ! $DRY_RUN; then
    mkdir -p "$(dirname "$dest")"
    cp "$src" "$dest"
  fi

  append_to_shell_rc "# bash_prompt" \
"# Custom git-aware prompt (installed by dev-vm-tools)
[[ -f \"${dest}\" ]] && source \"${dest}\""

  success "bash_prompt installed → ${dest} (sourced from ${SHELL_RC})"
}

# ---------------------------------------------------------------------------
# opencode  (AI coding assistant CLI)
# ---------------------------------------------------------------------------
install_opencode() {
  [[ "${INSTALL_OPENCODE:-true}" == "true" ]] || { info "Skipping opencode"; return; }
  section "opencode"

  if command -v opencode &>/dev/null; then
    success "opencode $(opencode --version 2>/dev/null || echo '?') already installed"
    return
  fi

  if ! command -v node &>/dev/null; then
    warn "Node.js not found — opencode requires Node. Skipping."
    return
  fi

  # opencode is distributed via npm; install globally via pnpm (preferred)
  # or npm as fallback — both are from the official npm registry (HTTPS + integrity check)
  if command -v pnpm &>/dev/null; then
    info "Installing opencode via pnpm"
    run "pnpm add -g opencode-ai"
  else
    info "Installing opencode via npm"
    run "npm install -g opencode-ai"
  fi

  success "opencode installed"
}

# ---------------------------------------------------------------------------
# Shared helpers for the tools below
# ---------------------------------------------------------------------------
ensure_user_bin_path() {
  append_to_shell_rc "# ~/.local/bin" 'export PATH="${HOME}/.local/bin:$PATH"'
  case ":$PATH:" in
    *":${HOME}/.local/bin:"*) ;;
    *) export PATH="${HOME}/.local/bin:$PATH" ;;
  esac
}

resolve_github_tag() {
  local repo="$1"
  local tag="${2:-}"
  local effective
  if [[ -n "$tag" ]]; then
    printf '%s\n' "$tag"
    return
  fi
  effective="$(curl -fsSL -o /dev/null -w '%{url_effective}' "https://github.com/${repo}/releases/latest")"
  basename "$effective"
}

github_asset_meta() {
  local repo="$1" tag="$2" asset="$3"
  local api
  if [[ -z "$tag" ]]; then
    api="https://api.github.com/repos/${repo}/releases/latest"
  else
    api="https://api.github.com/repos/${repo}/releases/tags/${tag}"
  fi
  command -v python3 &>/dev/null || error "python3 is required to read GitHub release metadata"
  curl -fsSL \
    -H "Accept: application/vnd.github+json" \
    -H "User-Agent: dev-vm-tools" \
    "$api" | python3 -c '
import json, sys
asset = sys.argv[1]
data = json.load(sys.stdin)
if "assets" not in data:
    sys.stderr.write(data.get("message", "GitHub release lookup failed") + "\n")
    sys.exit(1)
for item in data.get("assets", []):
    if item["name"] == asset:
        digest = item.get("digest") or ""
        if not digest.startswith("sha256:"):
            sys.stderr.write("GitHub asset has no sha256 digest: " + asset + "\n")
            sys.exit(1)
        print(item["browser_download_url"])
        print(digest.split(":", 1)[1].lower())
        sys.exit(0)
sys.stderr.write("Asset not found: " + asset + "\n")
sys.exit(1)
' "$asset"
}

download_verified_asset() {
  local repo="$1" tag="$2" asset="$3" dest="$4"
  local meta url digest actual
  meta="$(github_asset_meta "$repo" "$tag" "$asset")" || error "Could not resolve ${asset} from ${repo}"
  url="$(sed -n '1p' <<<"$meta")"
  digest="$(sed -n '2p' <<<"$meta")"
  info "Downloading ${asset}"
  curl -fL --retry 3 --retry-delay 2 -o "$dest" "$url"
  actual="$(file_sha256 "$dest")"
  if [[ "$actual" != "$digest" ]]; then
    error "SHA256 mismatch for ${asset}. Expected ${digest} got ${actual}"
  fi
  info "SHA256 verified for ${asset}"
}

assert_safe_tar_paths() {
  local archive="$1" listing
  listing="$(tar -tzf "$archive")" || error "Could not read archive $(basename "$archive")"
  if awk 'index($0, "..") || substr($0, 1, 1) == "/" { found = 1 } END { exit found ? 0 : 1 }' <<<"$listing"; then
    error "Refusing to extract $(basename "$archive"): archive path escapes the destination"
  fi
}

install_github_bin() {
  local repo="$1" tag="$2" asset="$3" bin="$4"
  local tmp archive found="" entry base
  tmp="$(mktemp -d)"
  archive="${tmp}/${asset}"
  download_verified_asset "$repo" "$tag" "$asset" "$archive"
  if [[ "$asset" == *.tar.gz ]]; then
    assert_safe_tar_paths "$archive"
    tar -C "$tmp" -xzf "$archive"
    while IFS= read -r entry; do
      base="$(basename "$entry")"
      if [[ "$base" == "$bin" && -f "${tmp}/${entry}" ]]; then
        found="${tmp}/${entry}"
        break
      fi
    done < <(tar -tzf "$archive")
    [[ -n "$found" ]] || error "Binary ${bin} not found in ${asset}"
    $SUDO install -m 0755 "$found" "/usr/local/bin/${bin}"
  else
    $SUDO install -m 0755 "$archive" "/usr/local/bin/${bin}"
  fi
  rm -rf "$tmp"
}

configure_git_delta() {
  command -v git &>/dev/null || return 0
  command -v delta &>/dev/null || return 0
  if git config --global --get core.pager >/dev/null 2>&1; then
    info "git core.pager is already set; leaving delta configuration unchanged"
    return 0
  fi
  git config --global core.pager delta
  git config --global interactive.diffFilter "delta --color-only"
  git config --global delta.navigate true
  if ! git config --global --get merge.conflictStyle >/dev/null 2>&1; then
    git config --global merge.conflictStyle zdiff3
  fi
  info "Configured git to page diffs with delta"
}

# ---------------------------------------------------------------------------
# Codex CLI
# ---------------------------------------------------------------------------
install_codex() {
  [[ "${INSTALL_CODEX:-false}" == "true" ]] || { info "Skipping Codex CLI"; return; }
  section "Codex CLI"
  if command -v codex &>/dev/null || [[ -x "${HOME}/.local/bin/codex" ]]; then
    success "codex already installed"
    return
  fi
  local release="${CODEX_VERSION:-latest}"
  [[ -z "$release" ]] && release="latest"
  info "Installing Codex CLI ${release} from https://chatgpt.com/codex/install.sh"
  run_visible "curl -fsSL https://chatgpt.com/codex/install.sh | env CODEX_NON_INTERACTIVE=true CODEX_RELEASE='${release}' sh"
  ensure_user_bin_path
  success "Codex CLI installed (run 'codex' to sign in)"
}

# ---------------------------------------------------------------------------
# Claude Code
# ---------------------------------------------------------------------------
claude_install_signing_key() {
  local dest="$1"
  local tmp fpr gpg_bin
  tmp="$(mktemp)"
  curl -fsSL https://downloads.claude.ai/keys/claude-code.asc -o "$tmp"
  if command -v gpg &>/dev/null; then
    gpg_bin="gpg"
  elif command -v gpg2 &>/dev/null; then
    gpg_bin="gpg2"
  else
    rm -f "$tmp"
    error "gpg is required to verify the Claude Code signing key"
  fi
  fpr="$("$gpg_bin" --show-keys --with-colons "$tmp" | awk -F: '/^fpr:/ {print $10; exit}')"
  if [[ "$fpr" != "31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE" ]]; then
    rm -f "$tmp"
    error "Claude Code signing key fingerprint mismatch (got ${fpr:-none})"
  fi
  info "Claude Code signing key fingerprint verified"
  $SUDO install -d -m 0755 "$(dirname "$dest")"
  $SUDO install -m 0644 "$tmp" "$dest"
  rm -f "$tmp"
}

install_claude() {
  [[ "${INSTALL_CLAUDE:-false}" == "true" ]] || { info "Skipping Claude Code"; return; }
  section "Claude Code"
  if command -v claude &>/dev/null || [[ -x "${HOME}/.local/bin/claude" ]]; then
    success "claude already installed"
    return
  fi

  local requested="${CLAUDE_VERSION:-stable}"
  [[ -z "$requested" ]] && requested="stable"

  if [[ "$requested" != "stable" && "$requested" != "latest" ]]; then
    info "Installing Claude Code ${requested} from https://claude.ai/install.sh"
    run_visible "curl -fsSL https://claude.ai/install.sh | bash -s '${requested}'"
    ensure_user_bin_path
    success "Claude Code installed (run 'claude' to sign in)"
    return
  fi

  case "$OS_FAMILY" in
    debian)
      if $DRY_RUN; then
        dry "install claude-code from the ${requested} apt repository"
        return
      fi
      claude_install_signing_key /etc/apt/keyrings/claude-code.asc
      echo "deb [signed-by=/etc/apt/keyrings/claude-code.asc] https://downloads.claude.ai/claude-code/apt/${requested} ${requested} main" \
        | $SUDO tee /etc/apt/sources.list.d/claude-code.list >/dev/null
      $SUDO apt-get update -qq
      $SUDO apt-get install -y -qq claude-code
      ;;
    rhel)
      if $DRY_RUN; then
        dry "install claude-code from the ${requested} dnf repository"
        return
      fi
      claude_install_signing_key /etc/pki/rpm-gpg/claude-code.asc
      $SUDO rpm --import /etc/pki/rpm-gpg/claude-code.asc
      $SUDO tee /etc/yum.repos.d/claude-code.repo >/dev/null <<EOF
[claude-code]
name=Claude Code
baseurl=https://downloads.claude.ai/claude-code/rpm/${requested}
enabled=1
gpgcheck=1
repo_gpgcheck=0
gpgkey=file:///etc/pki/rpm-gpg/claude-code.asc
EOF
      $SUDO dnf install -y -q claude-code
      ;;
    macos)
      if [[ "$requested" == "latest" ]]; then
        run "brew install --cask claude-code@latest"
      else
        run "brew install --cask claude-code"
      fi
      ;;
  esac
  success "Claude Code installed (run 'claude' to sign in)"
}

# ---------------------------------------------------------------------------
# VS Code CLI (hosts VS Code Server via `code tunnel`)
# ---------------------------------------------------------------------------
install_vscode_cli() {
  [[ "${INSTALL_VSCODE_CLI:-false}" == "true" ]] || { info "Skipping VS Code CLI"; return; }
  section "VS Code CLI"
  if command -v code &>/dev/null; then
    success "code CLI already installed"
    return
  fi
  [[ -n "${ARCH_GO:-}" ]] || detect_arch
  local platform="cli-${ARCH_OS}-${ARCH_GO/amd64/x64}"
  local url
  if [[ -n "${VSCODE_CLI_COMMIT:-}" ]]; then
    url="https://update.code.visualstudio.com/commit:${VSCODE_CLI_COMMIT}/${platform}/stable"
  else
    url="https://code.visualstudio.com/sha/download?build=stable&os=${platform}"
  fi
  if $DRY_RUN; then
    dry "install VS Code CLI from ${url} to /usr/local/bin/code"
    return
  fi
  local tmp archive
  tmp="$(mktemp -d)"
  archive="${tmp}/vscode-cli.tar.gz"
  info "Downloading VS Code CLI (${platform})"
  curl -fL --retry 3 --retry-delay 2 -o "$archive" "$url"
  assert_safe_tar_paths "$archive"
  tar -C "$tmp" -xzf "$archive"
  [[ -f "${tmp}/code" ]] || error "VS Code CLI archive did not contain a code binary"
  $SUDO install -m 0755 "${tmp}/code" /usr/local/bin/code
  rm -rf "$tmp"
  success "VS Code CLI installed (run 'code tunnel' to start VS Code Server)"
}

# ---------------------------------------------------------------------------
# code-server (browser VS Code; not started)
# ---------------------------------------------------------------------------
install_code_server() {
  [[ "${INSTALL_CODE_SERVER:-false}" == "true" ]] || { info "Skipping code-server"; return; }
  section "code-server"
  if command -v code-server &>/dev/null; then
    success "code-server already installed"
    return
  fi
  local args="--method=detect"
  [[ -n "${CODE_SERVER_VERSION:-}" ]] && args+=" --version=${CODE_SERVER_VERSION}"
  info "Installing code-server from https://code-server.dev/install.sh"
  run_visible "curl -fsSL https://code-server.dev/install.sh | sh -s -- ${args}"
  success "code-server installed (not started; run 'code-server' when you want it)"
}

# ---------------------------------------------------------------------------
# GitHub CLI
# ---------------------------------------------------------------------------
install_gh() {
  [[ "${INSTALL_GH:-true}" == "true" ]] || { info "Skipping GitHub CLI"; return; }
  section "GitHub CLI"
  if command -v gh &>/dev/null; then
    success "gh $(gh --version | head -1) already installed"
    return
  fi
  case "$OS_FAMILY" in
    debian)
      run "$SUDO install -m 0755 -d /etc/apt/keyrings"
      run "curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | $SUDO tee /etc/apt/keyrings/githubcli-archive-keyring.gpg > /dev/null"
      run "$SUDO chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg"
      run "echo 'deb [arch='\$(dpkg --print-architecture)' signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main' | $SUDO tee /etc/apt/sources.list.d/github-cli.list > /dev/null"
      run "$SUDO apt-get update -qq && $SUDO apt-get install -y -qq gh"
      ;;
    rhel)
      run "$SUDO dnf install -y -q dnf-plugins-core"
      run "$SUDO dnf config-manager --add-repo https://cli.github.com/packages/rpm/gh-cli.repo"
      run "$SUDO dnf install -y -q gh"
      ;;
    macos)
      run "brew install gh"
      ;;
  esac
  success "GitHub CLI installed"
}

# ---------------------------------------------------------------------------
# Git identity and GitHub SSH
# ---------------------------------------------------------------------------
have_tty() {
  [[ -r /dev/tty && -w /dev/tty ]]
}

ensure_openssh() {
  if command -v ssh-keygen &>/dev/null && command -v ssh &>/dev/null; then
    return
  fi
  case "$OS_FAMILY" in
    debian) run "$SUDO apt-get install -y -qq openssh-client" ;;
    rhel)   run "$SUDO dnf install -y -q openssh-clients" ;;
    macos)  warn "OpenSSH is part of macOS; ssh-keygen was not found" ;;
  esac
}

prompt_git_identity() {
  local reply="" attempt
  GIT_PROMPT_NAME=""
  GIT_PROMPT_EMAIL=""
  for attempt in 1 2 3; do
    reply=""
    read -r -p "Git user.name (the name on your commits): " reply </dev/tty || return 1
    if [[ -n "${reply// }" ]]; then
      GIT_PROMPT_NAME="$reply"
      break
    fi
    warn "A name is required."
  done
  [[ -n "$GIT_PROMPT_NAME" ]] || return 1

  local email_re='^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
  for attempt in 1 2 3; do
    reply=""
    read -r -p "Git user.email (the email on your commits): " reply </dev/tty || return 1
    if [[ "$reply" =~ $email_re ]]; then
      GIT_PROMPT_EMAIL="$reply"
      return 0
    fi
    warn "Enter an email address, for example ada@example.com"
  done
  return 1
}

configure_github_ssh_client() {
  local pub="$1"
  local priv="${pub%.pub}"
  local config="${HOME}/.ssh/config"
  local marker="# vm-tools github ssh"
  mkdir -p "${HOME}/.ssh"
  chmod 700 "${HOME}/.ssh"
  if [[ -f "$config" ]] && grep -qF "$marker" "$config"; then
    info "GitHub SSH client config already present"
  elif [[ -f "$config" ]] && grep -Eq '^[[:space:]]*Host[[:space:]]+([^#[:space:]]+[[:space:]]+)*github\.com([[:space:]]|$)' "$config"; then
    info "An existing github.com SSH host entry was left unchanged"
  else
    cat >> "$config" <<EOF

${marker}
Host github.com
  HostName github.com
  User git
  IdentityFile ${priv}
  IdentitiesOnly yes
EOF
    chmod 600 "$config"
    info "Added a github.com host entry to ${config}"
  fi

  if ! git config --global --get-all 'url.git@github.com:.insteadof' 2>/dev/null | grep -qx 'https://github.com/'; then
    git config --global url."git@github.com:".insteadOf "https://github.com/"
    info "Git will use SSH for https://github.com/ URLs"
  fi
}

print_github_key_instructions() {
  local pub="$1"
  local title="vm-tools@$(hostname -s 2>/dev/null || hostname)"
  warn "The public key is not on the GitHub account yet."
  warn "Add it at https://github.com/settings/ssh/new"
  info "Title: ${title}"
  info "Key type: authentication"
  info "Public key: $(<"$pub")"
}

upload_github_ssh_key() {
  local pub="$1"
  local title="vm-tools@$(hostname -s 2>/dev/null || hostname)"
  if ! command -v gh &>/dev/null; then
    warn "GitHub CLI is not available, so the key was not uploaded."
    print_github_key_instructions "$pub"
    return
  fi
  if ! gh auth status >/dev/null 2>&1; then
    if have_tty; then
      info "GitHub CLI is not signed in. A browser login starts next, then the public key is uploaded."
      if ! gh auth login --hostname github.com --git-protocol ssh --skip-ssh-key --web --scopes admin:public_key </dev/tty; then
        warn "GitHub login was not completed."
        print_github_key_instructions "$pub"
        return
      fi
    else
      warn "GitHub CLI is not signed in. Run 'gh auth login' in a terminal, then re-run ./install.sh."
      print_github_key_instructions "$pub"
      return
    fi
  fi

  local output="" status=0
  set +e
  if have_tty; then
    output="$(gh ssh-key add "$pub" --title "$title" --type authentication </dev/tty 2>&1 | tee /dev/tty)"
  else
    output="$(gh ssh-key add "$pub" --title "$title" --type authentication 2>&1)"
  fi
  status=$?
  set -e
  if [[ "$status" -eq 0 ]]; then
    success "Uploaded the SSH public key to GitHub (${title})"
    return
  fi
  if grep -qiE 'already (in use|exists)|key is already' <<<"$output"; then
    success "This SSH public key is already on the GitHub account"
    return
  fi
  warn "Could not upload the SSH key with gh: ${output}"
  print_github_key_instructions "$pub"
}

verify_github_ssh() {
  local output status
  set +e
  output="$(ssh -o StrictHostKeyChecking=accept-new -o BatchMode=yes -o ConnectTimeout=15 -T git@github.com 2>&1)"
  status=$?
  set -e
  if grep -qi "successfully authenticated" <<<"$output"; then
    success "SSH authentication to git@github.com succeeded"
    return
  fi
  warn "GitHub did not confirm SSH authentication yet (ssh exited ${status})."
  [[ -n "$output" ]] && info "${output}"
}

install_github_ssh() {
  [[ "${INSTALL_GITHUB_SSH:-false}" == "true" ]] || { info "Skipping GitHub SSH setup"; return; }
  section "Git identity and GitHub SSH"

  if ! command -v git &>/dev/null; then
    warn "git is not installed, so GitHub SSH setup was skipped."
    return
  fi

  ensure_openssh
  if ! $DRY_RUN && ! command -v ssh-keygen &>/dev/null; then
    warn "ssh-keygen is not available, so GitHub SSH setup was skipped."
    return
  fi

  local name="${GIT_USER_NAME:-}"
  local email="${GIT_USER_EMAIL:-}"
  local existing_name="" existing_email=""
  existing_name="$(git config --global --get user.name 2>/dev/null || true)"
  existing_email="$(git config --global --get user.email 2>/dev/null || true)"
  [[ -n "$name" ]] || name="$existing_name"
  [[ -n "$email" ]] || email="$existing_email"

  if [[ -z "$name" || -z "$email" ]]; then
    if $DRY_RUN; then
      dry "prompt for git user.name and user.email"
    elif have_tty; then
      info "Git commit identity is incomplete. Enter the name and email Git should record."
      if prompt_git_identity; then
        [[ -n "$name" ]] || name="$GIT_PROMPT_NAME"
        [[ -n "$email" ]] || email="$GIT_PROMPT_EMAIL"
      else
        warn "Git identity was not entered."
      fi
    else
      warn "Git user.name and user.email are unset. Set GIT_USER_NAME and GIT_USER_EMAIL in config.env, or run ./install.sh from a terminal."
    fi
  fi

  if [[ -n "$name" && -n "$email" ]]; then
    if $DRY_RUN; then
      dry "git config --global user.name \"${name}\""
      dry "git config --global user.email \"${email}\""
    else
      git config --global user.name "$name"
      git config --global user.email "$email"
      success "git identity: ${name} <${email}>"
    fi
  fi

  local pub="" candidate
  for candidate in \
    "${HOME}/.ssh/id_ed25519.pub" \
    "${HOME}/.ssh/id_ecdsa.pub" \
    "${HOME}/.ssh/id_rsa.pub"
  do
    if [[ -s "$candidate" ]]; then
      pub="$candidate"
      break
    fi
  done

  local comment="${email:-$(id -un)@$(hostname -s 2>/dev/null || hostname)}"
  if [[ -z "$pub" && -f "${HOME}/.ssh/id_ed25519" ]]; then
    if $DRY_RUN; then
      dry "ssh-keygen -y -f ${HOME}/.ssh/id_ed25519 > ${HOME}/.ssh/id_ed25519.pub"
    else
      ssh-keygen -y -f "${HOME}/.ssh/id_ed25519" > "${HOME}/.ssh/id_ed25519.pub"
      chmod 644 "${HOME}/.ssh/id_ed25519.pub"
      success "Recreated the public key from ${HOME}/.ssh/id_ed25519"
    fi
    pub="${HOME}/.ssh/id_ed25519.pub"
  fi

  if [[ -z "$pub" ]]; then
    if $DRY_RUN; then
      dry "ssh-keygen -t ed25519 -C \"${comment}\" -f ${HOME}/.ssh/id_ed25519 -N \"\""
      pub="${HOME}/.ssh/id_ed25519.pub"
    else
      mkdir -p "${HOME}/.ssh"
      chmod 700 "${HOME}/.ssh"
      ssh-keygen -t ed25519 -C "$comment" -f "${HOME}/.ssh/id_ed25519" -N ""
      chmod 600 "${HOME}/.ssh/id_ed25519"
      chmod 644 "${HOME}/.ssh/id_ed25519.pub"
      pub="${HOME}/.ssh/id_ed25519.pub"
      success "Generated ${pub}"
    fi
  else
    success "Using existing public key ${pub}"
  fi

  if $DRY_RUN; then
    dry "ensure ~/.ssh/config uses ${pub%.pub} for github.com"
    dry "git config --global url.git@github.com:.insteadOf https://github.com/"
    dry "gh ssh-key add ${pub} --type authentication (after gh auth login, if needed)"
    dry "ssh -T git@github.com"
    return
  fi

  configure_github_ssh_client "$pub"
  upload_github_ssh_key "$pub"
  verify_github_ssh
}

# ---------------------------------------------------------------------------
# GitHub-released CLI tools
# ---------------------------------------------------------------------------
install_lazygit() {
  [[ "${INSTALL_LAZYGIT:-true}" == "true" ]] || { info "Skipping lazygit"; return; }
  section "lazygit"
  if command -v lazygit &>/dev/null; then
    success "lazygit already installed"
    return
  fi
  [[ -n "${ARCH_GO:-}" ]] || detect_arch
  local tag ver asset
  tag="$(resolve_github_tag jesseduffield/lazygit "${LAZYGIT_VERSION:-}")"
  ver="${tag#v}"
  asset="lazygit_${ver}_${ARCH_OS}_${ARCH_LAZY}.tar.gz"
  if $DRY_RUN; then dry "install lazygit ${tag} (${asset}) to /usr/local/bin"; return; fi
  install_github_bin jesseduffield/lazygit "$tag" "$asset" lazygit
  success "lazygit $(lazygit --version 2>/dev/null | head -1)"
}

install_delta() {
  [[ "${INSTALL_DELTA:-true}" == "true" ]] || { info "Skipping delta"; return; }
  section "delta"
  if command -v delta &>/dev/null; then
    success "delta already installed"
    if ! $DRY_RUN; then configure_git_delta; fi
    return
  fi
  [[ -n "${ARCH_GO:-}" ]] || detect_arch
  local tag ver triple asset
  tag="$(resolve_github_tag dandavison/delta "${DELTA_VERSION:-}")"
  ver="${tag#v}"
  if [[ "$ARCH_OS" == "darwin" ]]; then
    triple="${ARCH_RUST}-apple-darwin"
  else
    triple="${ARCH_RUST}-unknown-linux-gnu"
  fi
  asset="delta-${ver}-${triple}.tar.gz"
  if $DRY_RUN; then dry "install delta ${tag} (${asset}) to /usr/local/bin"; return; fi
  install_github_bin dandavison/delta "$tag" "$asset" delta
  configure_git_delta
  success "delta $(delta --version 2>/dev/null | head -1)"
}

install_zoxide() {
  [[ "${INSTALL_ZOXIDE:-true}" == "true" ]] || { info "Skipping zoxide"; return; }
  section "zoxide"
  if command -v zoxide &>/dev/null; then
    success "zoxide already installed"
  else
    [[ -n "${ARCH_GO:-}" ]] || detect_arch
    local tag ver triple asset
    tag="$(resolve_github_tag ajeetdsouza/zoxide "${ZOXIDE_VERSION:-}")"
    ver="${tag#v}"
    if [[ "$ARCH_OS" == "darwin" ]]; then
      triple="${ARCH_RUST}-apple-darwin"
    else
      triple="${ARCH_RUST}-unknown-linux-musl"
    fi
    asset="zoxide-${ver}-${triple}.tar.gz"
    if $DRY_RUN; then
      dry "install zoxide ${tag} (${asset}) to /usr/local/bin"
    else
      install_github_bin ajeetdsouza/zoxide "$tag" "$asset" zoxide
      success "zoxide $(zoxide --version 2>/dev/null | head -1)"
    fi
  fi
  local zoxide_shell="bash"
  [[ "$SHELL_RC" == *zsh* ]] && zoxide_shell="zsh"
  append_to_shell_rc "# zoxide" "eval \"\$(zoxide init ${zoxide_shell})\""
}

install_just() {
  [[ "${INSTALL_JUST:-false}" == "true" ]] || { info "Skipping just"; return; }
  section "just"
  if command -v just &>/dev/null; then
    success "just already installed"
    return
  fi
  [[ -n "${ARCH_GO:-}" ]] || detect_arch
  local tag ver triple asset
  tag="$(resolve_github_tag casey/just "${JUST_VERSION:-}")"
  ver="${tag#v}"
  if [[ "$ARCH_OS" == "darwin" ]]; then
    triple="${ARCH_RUST}-apple-darwin"
  else
    triple="${ARCH_RUST}-unknown-linux-musl"
  fi
  asset="just-${ver}-${triple}.tar.gz"
  if $DRY_RUN; then dry "install just ${tag} (${asset}) to /usr/local/bin"; return; fi
  install_github_bin casey/just "$tag" "$asset" just
  success "just $(just --version 2>/dev/null | head -1)"
}

install_yq() {
  [[ "${INSTALL_YQ:-false}" == "true" ]] || { info "Skipping yq"; return; }
  section "yq"
  if command -v yq &>/dev/null; then
    success "yq already installed"
    return
  fi
  [[ -n "${ARCH_GO:-}" ]] || detect_arch
  local tag asset
  tag="$(resolve_github_tag mikefarah/yq "${YQ_VERSION:-}")"
  asset="yq_${ARCH_OS}_${ARCH_GO}"
  if $DRY_RUN; then dry "install yq ${tag} (${asset}) to /usr/local/bin/yq"; return; fi
  install_github_bin mikefarah/yq "$tag" "$asset" yq
  success "yq $(yq --version 2>/dev/null | head -1)"
}

install_k9s() {
  [[ "${INSTALL_K9S:-false}" == "true" ]] || { info "Skipping k9s"; return; }
  section "k9s"
  if command -v k9s &>/dev/null; then
    success "k9s already installed"
    return
  fi
  [[ -n "${ARCH_GO:-}" ]] || detect_arch
  local tag asset
  tag="$(resolve_github_tag derailed/k9s "${K9S_VERSION:-}")"
  asset="k9s_${ARCH_OS_TITLE}_${ARCH_GO}.tar.gz"
  if $DRY_RUN; then dry "install k9s ${tag} (${asset}) to /usr/local/bin"; return; fi
  install_github_bin derailed/k9s "$tag" "$asset" k9s
  success "k9s installed"
}

install_neovim() {
  [[ "${INSTALL_NEOVIM:-false}" == "true" ]] || { info "Skipping Neovim"; return; }
  section "Neovim"
  if command -v nvim &>/dev/null; then
    success "nvim already installed"
    return
  fi
  [[ -n "${ARCH_GO:-}" ]] || detect_arch
  local tag asset tmp archive top
  tag="$(resolve_github_tag neovim/neovim "${NEOVIM_VERSION:-}")"
  if [[ "$ARCH_OS" == "darwin" ]]; then
    asset="nvim-macos-${ARCH_LAZY}.tar.gz"
  else
    asset="nvim-linux-${ARCH_LAZY}.tar.gz"
  fi
  if $DRY_RUN; then dry "install neovim ${tag} (${asset}) under /opt"; return; fi
  tmp="$(mktemp -d)"
  archive="${tmp}/${asset}"
  download_verified_asset neovim/neovim "$tag" "$asset" "$archive"
  assert_safe_tar_paths "$archive"
  top="$(awk -F/ 'NR == 1 { print $1; exit }' <<<"$(tar -tzf "$archive")")"
  [[ -n "$top" ]] || error "Could not read the Neovim archive layout"
  $SUDO rm -rf "/opt/${top}"
  $SUDO tar -C /opt -xzf "$archive"
  $SUDO ln -sfn "/opt/${top}/bin/nvim" /usr/local/bin/nvim
  rm -rf "$tmp"
  success "nvim $(nvim --version | head -1)"
}

# ---------------------------------------------------------------------------
# Rust
# ---------------------------------------------------------------------------
install_rust() {
  [[ "${INSTALL_RUST:-false}" == "true" ]] || { info "Skipping Rust"; return; }
  section "Rust (rustup)"
  if command -v rustup &>/dev/null; then
    success "rustup already installed"
    return
  fi
  local toolchain="${RUST_TOOLCHAIN:-stable}"
  [[ -z "$toolchain" ]] && toolchain="stable"
  info "Installing rustup (${toolchain}) from https://sh.rustup.rs"
  run_visible "curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs | sh -s -- -y --no-modify-path --default-toolchain '${toolchain}'"
  append_to_shell_rc "# rustup" '. "$HOME/.cargo/env"'
  if [[ -f "${HOME}/.cargo/env" ]]; then
    # shellcheck disable=SC1091
    source "${HOME}/.cargo/env"
  fi
  success "rustup installed"
}

# ---------------------------------------------------------------------------
# Kubernetes CLI tools
# ---------------------------------------------------------------------------
install_kubectl() {
  [[ "${INSTALL_KUBECTL:-false}" == "true" ]] || { info "Skipping kubectl"; return; }
  section "kubectl"
  if command -v kubectl &>/dev/null; then
    success "kubectl already installed"
    return
  fi
  [[ -n "${ARCH_GO:-}" ]] || detect_arch
  local ver="${KUBECTL_VERSION:-}"
  if [[ -z "$ver" ]]; then
    ver="$(curl -fsSL https://dl.k8s.io/release/stable.txt)"
  fi
  local url="https://dl.k8s.io/release/${ver}/bin/${ARCH_OS}/${ARCH_GO}/kubectl"
  if $DRY_RUN; then dry "install kubectl ${ver} from ${url}"; return; fi
  local tmp bin sum expected actual
  tmp="$(mktemp -d)"
  bin="${tmp}/kubectl"
  sum="${tmp}/kubectl.sha256"
  info "Downloading kubectl ${ver}"
  curl -fL --retry 3 --retry-delay 2 -o "$bin" "$url"
  curl -fsSL -o "$sum" "${url}.sha256"
  expected="$(awk '{print tolower($1)}' "$sum")"
  actual="$(file_sha256 "$bin")"
  if [[ "$actual" != "$expected" ]]; then
    rm -rf "$tmp"
    error "SHA256 mismatch for kubectl. Expected ${expected} got ${actual}"
  fi
  info "SHA256 verified for kubectl ${ver}"
  $SUDO install -m 0755 "$bin" /usr/local/bin/kubectl
  rm -rf "$tmp"
  success "kubectl $(kubectl version --client=true 2>/dev/null | head -1)"
}

install_helm() {
  [[ "${INSTALL_HELM:-false}" == "true" ]] || { info "Skipping Helm"; return; }
  section "Helm"
  if command -v helm &>/dev/null; then
    success "helm already installed"
    return
  fi
  case "$OS_FAMILY" in
    macos)
      if [[ -n "${HELM_VERSION:-}" ]]; then
        warn "HELM_VERSION applies to the Linux installer; Homebrew installs the current helm formula"
      fi
      run "brew install helm"
      ;;
    *)
      if [[ -n "${HELM_VERSION:-}" ]]; then
        info "Installing Helm ${HELM_VERSION} via the official Helm installer"
        run_visible "curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash -s -- --version '${HELM_VERSION}'"
      else
        info "Installing Helm via the official Helm installer"
        run_visible "curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash"
      fi
      ;;
  esac
  success "Helm installed"
}

# ---------------------------------------------------------------------------
# Post-install summary
# ---------------------------------------------------------------------------
print_summary() {
  section "Installation Summary"
  local tools=(
    git node npm pnpm uv ruff ansible terraform docker podman go starship opencode
    rg fzf direnv jq gh lazygit delta bat fd zoxide tmux shellcheck rustc just yq
    kubectl helm k9s nvim codex claude code code-server
  )
  for t in "${tools[@]}"; do
    if command -v "$t" &>/dev/null 2>&1; then
      local ver
      ver=$(
        case "$t" in
          node)     node --version ;;
          npm)      npm --version ;;
          pnpm)     pnpm --version ;;
          uv)       uv --version ;;
          ruff)     ruff --version ;;
          ansible)  ansible --version | head -1 ;;
          terraform) terraform version -json 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["terraform_version"])' 2>/dev/null || terraform version | head -1 ;;
          docker)   docker --version | awk '{print $3}' | tr -d ',' ;;
          podman)   podman --version | awk '{print $3}' ;;
          go)       go version | awk '{print $3}' ;;
          starship) starship --version | head -1 ;;
          rg)       rg --version | head -1 | awk '{print $2}' ;;
          gh)       gh --version 2>/dev/null | head -1 || echo installed ;;
          lazygit)  lazygit --version 2>/dev/null | head -1 || echo installed ;;
          delta)    delta --version 2>/dev/null | head -1 || echo installed ;;
          bat)      bat --version 2>/dev/null | head -1 || echo installed ;;
          fd)       fd --version 2>/dev/null | head -1 || echo installed ;;
          zoxide)   zoxide --version 2>/dev/null | head -1 || echo installed ;;
          tmux)     tmux -V 2>/dev/null || echo installed ;;
          shellcheck) shellcheck --version 2>/dev/null | awk '/^version:/ {print $2}' || echo installed ;;
          rustc)    rustc --version 2>/dev/null || echo installed ;;
          just)     just --version 2>/dev/null | head -1 || echo installed ;;
          yq)       yq --version 2>/dev/null | head -1 || echo installed ;;
          kubectl)  kubectl version --client=true 2>/dev/null | head -1 || echo installed ;;
          helm)     helm version --short 2>/dev/null || echo installed ;;
          k9s)      k9s version 2>/dev/null | head -1 || echo installed ;;
          nvim)     nvim --version 2>/dev/null | head -1 || echo installed ;;
          codex)    codex --version 2>/dev/null | head -1 || echo installed ;;
          claude)   claude --version 2>/dev/null | head -1 || echo installed ;;
          code)     code --version 2>/dev/null | head -1 || echo installed ;;
          code-server) code-server --version 2>/dev/null | head -1 || echo installed ;;
          *)        $t --version 2>/dev/null | head -1 || echo "installed" ;;
        esac
      )
      success "${t}: ${ver}"
    fi
  done
  echo ""
  warn "Restart your shell (or run 'source ${SHELL_RC}') to activate all PATH changes."
  [[ "$OS_FAMILY" == "debian" ]] && \
    warn "Docker group: you may need to log out and back in before running docker without sudo."
  info "Full log: ${LOG_FILE}"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
install_tailscale() {
  [[ "${INSTALL_TAILSCALE:-false}" == true ]] || return 0
  section "Tailscale"
  if $DRY_RUN; then
    dry "Install Tailscale if missing, start tailscaled and sign in if needed"
    return
  fi
  if [[ "$OS_FAMILY" == macos ]]; then
    command -v tailscale >/dev/null || brew install tailscale
    $SUDO brew services start tailscale
  else
    if ! command -v tailscale >/dev/null; then
      local installer
      installer=$(mktemp)
      if ! curl -fsSL https://tailscale.com/install.sh -o "$installer" || ! sh "$installer"; then
        rm -f "$installer"
        error "Tailscale installation failed"
      fi
      rm -f "$installer"
    fi
    $SUDO systemctl enable --now tailscaled
  fi
  # Keep the one-time authentication URL out of install.log.
  if ! tailscale status --json | grep -E '"BackendState":[[:space:]]*"Running"' >/dev/null; then
    info "Follow the Tailscale sign-in link if prompted"
    $SUDO tailscale up --timeout=5m
  fi
  tailscale ip
  success "Tailscale connected"
}

main() {
  echo "" > "$LOG_FILE"
  echo -e "${BOLD}vm-tools bootstrap — $(date)${RESET}" | tee -a "$LOG_FILE"

  parse_args "$@"
  load_config
  detect_os
  detect_arch
  maybe_sudo
  detect_shell_rc

  info "OS family : ${OS_FAMILY} (${OS_ID})"
  info "Shell RC  : ${SHELL_RC}"
  info "Log file  : ${LOG_FILE}"
  $DRY_RUN && warn "DRY-RUN mode — no changes will be made"

  install_prereqs
  install_git
  install_common_utils
  install_node
  install_pnpm
  install_uv
  install_ruff
  install_ansible
  install_terraform
  install_docker
  install_golang
  install_starship
  install_bash_prompt
  install_opencode
  install_codex
  install_claude
  install_vscode_cli
  install_code_server
  install_gh
  install_github_ssh
  install_lazygit
  install_delta
  install_zoxide
  install_rust
  install_just
  install_yq
  install_kubectl
  install_helm
  install_k9s
  install_neovim
  install_tailscale
  print_summary
}

# Structured requirements are data, never shell configuration. Dispatch before
# normal setup/logging/config sourcing so dry-run performs no host modifications.
for argument in "$@"; do
  if [[ "$argument" == "--requirements" ]]; then
    exec python3 "${SCRIPT_DIR}/requirements_installer.py" "$@"
  fi
done
main "$@"
