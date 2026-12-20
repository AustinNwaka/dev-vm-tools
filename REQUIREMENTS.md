# Package requirements interface — v1

`dev-vm-tools` installs software on a target machine. It does not discover source
applications, copy application code/data, evaluate application configuration,
create DB users, restore databases, launch containers, run migrations or cut over
traffic. An independent discovery tool (or a human) produces this JSON contract.
Reports containing unresolved package choices are deliberately not installable.

## Target usage

Requirements mode needs Python 3.11+ and Bash. It initially supports Debian/Ubuntu
Linux with x86_64/arm64, sudo access, authenticated APT repositories and internet
access. The existing general developer bootstrap still has its original OS support.
Run as the intended runtime user, not root. Do not apply on the production source.

```bash
# On a fresh target: bootstrap Python/Git using the target OS's package manager.
# Debian/Ubuntu administrator example:
sudo apt-get update
sudo apt-get install -y python3 git

# Pin a reviewed dev-vm-tools release/commit before installation.
git clone https://github.com/AustinNwaka/dev-vm-tools.git
cd dev-vm-tools
git checkout REVIEWED_COMMIT

# Copy only the reviewed package requirements here, not production secrets.
./install.sh --requirements /secure/requirements.json --dry-run

# Same plan, explicitly authorized host installation:
./install.sh --requirements /secure/requirements.json --apply

# Runtime paths are explicit, without replacing system Python or shell rc files:
source ~/.local/share/dev-vm-tools/requirements/env.sh
```

Omitting both `--apply` and `--dry-run` prints the plan and makes no changes.
Requirements mode bypasses `config.env`, shell configuration, developer-tool
selection and normal installer logging. Do not combine it with `--only`, `--skip`
or `--config`: unknown arguments are rejected rather than ignored. `--prefix`
selects another user-owned runtime directory. Keep the plan with your target
provisioning record; stdout/stderr report the commands and failures.

## Contract

See [the example](examples/requirements.json). JSON is the initial wire format;
YAML is not executed or implicitly interpreted. Schema version and installer
release version are independent. Backward-incompatible data changes increment
`schema_version`. No Python third-party modules are required to parse/validate it.

```json
{
  "schema_version": 1,
  "kind": "dev-vm-tools.requirements",
  "target": {"os_family": "debian"},
  "unresolved": [],
  "packages": [
    {"name": "postgresql", "version": "16", "mode": "native"},
    {"name": "rsync", "version": "system"}
  ]
}
```

Optional `origin` metadata identifies the producer; it is not executable and does
not affect installation. Unknown fields, duplicate JSON keys/packages, unresolved
inputs, unsupported modes and invalid version strings cause validation to fail
before installation. The interface accepts no commands, URLs, arbitrary repository
locations, credentials or shell configuration from a report. The allowlist is
intentionally extensible through reviewed installer code, not report commands.

| Package | Version | Behavior |
|---|---|---|
| `uv` | Exact `x.y.z` | Official version-specific HTTPS standalone installer; installed version checked |
| `python` | Exact `x.y.z` | `uv python install`; requires a pinned `uv` entry; leaves OS Python in place |
| `node` | Exact `x.y.z` | Official Node archive and matching SHA256 list; user-owned version directory; installed version checked |
| `pnpm` | Exact `x.y.z` | npm under the selected Node runtime; requires pinned `node`; installed version checked |
| `postgresql`, `native` | Major, e.g. `16` | APT `postgresql-16` and `postgresql-client-16`; no database configuration |
| `postgresql`, `client` | Major, e.g. `16` | APT client only; use for a remote DB or a host-side dump/restore client |
| `postgresql`, `docker` | Numeric official image tag, e.g. `16-alpine` | Pulls `postgres:16-alpine`; requires explicit `docker` entry |
| `redis`, `native` | Numeric version plus exact `package_version` | APT `redis-server` and `redis-tools` pinned to the supplied distro package version |
| `redis`, `docker` | Numeric official image tag | Pulls `redis:<version>`; requires explicit `docker` entry |
| `docker` | `system` | Existing official-repository Docker Engine installer, not a pinned Engine version |
| `nginx`, `docker` mode | Numeric official image tag, e.g. `1.27.5-alpine` | Pulls the Nginx image only; requires a Docker entry; does not install native nginx |
| `git`, `rsync`, `nginx` (native/system), `tesseract-ocr`, `build-essential`, `libpq-dev` | `system` | Target distribution packages from configured APT repositories |

PostgreSQL native/client accepts optional `package_version` to pin both server and
client to an exact distro version. Without it, a major request intentionally uses
the available patch release in that major. Docker tags are not immutable digests;
record resolved image digests for reproducible release management. This contract
does not yet accept digest-pinned images. `system` packages are intentionally not
promised to reproduce source distro package revisions on a different target OS.

Native Redis example (use a version actually present in target APT, not this example blindly):

```json
{"name":"redis","mode":"native","version":"7.0.15","package_version":"5:7.0.15-1~deb12u5"}
```

Major-specific PostgreSQL packages must exist in the target's configured repos.
If the requested major is absent, configure the authenticated
[official PostgreSQL repository](https://www.postgresql.org/download/linux/ubuntu/)
for the actual target distro first, then retry. There is no fallback to a different
DB major and no automatic addition of a repository URL from the report. Native
Redis package pins may need adjustment for the target distribution. APT simulation
runs before runtime installation, and an unavailable version fails the apply.

APT maintainer scripts can start native PostgreSQL/Redis/nginx services. Review
existing ports and service ownership on the target before applying. Use Docker
mode if you only want images downloaded for later independent provisioning; no
`docker run`, Compose deployment or data-volume initialization occurs here. Docker
pulls use sudo, so fresh group membership does not require a re-login for pulls.

After application source transfer, its own workflow installs locked dependencies
(e.g. `uv sync --frozen`, `pnpm install --frozen-lockfile`) and performs builds,
secret provisioning, DB/file/Redis transfer, checks and traffic cutover. These
remain outside `dev-vm-tools`. An installation failure can leave already-installed
packages; inspect the error and rerun the reviewed request. Installation is not a
transactional rollback mechanism and has not yet been exercised on fresh VMs here.

## Validation

```bash
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s tests -v
bash -n install.sh
./install.sh --requirements examples/requirements.json --dry-run
```

Offline tests cover contract rejection, package/version mappings, runtime dependencies,
Docker image-only plans and read-only dispatch. A real disposable Debian/Ubuntu
VM installation remains necessary before production provisioning approval.

Docker Nginx support requires installer 1.5.0 or newer. The schema remains v1;
older installers reject this new package mode. Shared proxy configuration and
virtual hosts must be provisioned by the migration workflow, not the installer.
