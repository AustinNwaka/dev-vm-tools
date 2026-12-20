#!/usr/bin/env python3
"""Install a reviewed package manifest. No source discovery or migration operations."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import posixpath
import re
import shlex
import shutil
import subprocess
import sys
import tarfile
import tempfile
import urllib.request

VERSION = "1.5.0"
EXACT = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+")
PG = re.compile(r"[1-9][0-9]")
IMAGE = re.compile(r"[0-9]+(?:\.[0-9]+){0,2}(?:-alpine(?:[0-9.]+)?)?")
DEB = re.compile(r"[0-9][A-Za-z0-9.+:~\-]*")
UTILITY = {name: name for name in ["git", "rsync", "nginx", "tesseract-ocr", "build-essential", "libpq-dev"]}
ALLOWED = set(UTILITY) | {"uv", "python", "node", "pnpm", "postgresql", "redis", "docker"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def load_manifest(path):
    require(path.stat().st_size <= 1_048_576, "Manifest exceeds 1 MiB")
    def unique(pairs):
        result = {}
        for key, value in pairs:
            require(key not in result, f"Duplicate JSON key: {key}")
            result[key] = value
        return result
    data = json.loads(path.read_text(), object_pairs_hook=unique)
    return validate(data)


def validate(data):
    require(isinstance(data, dict), "Expected a JSON object")
    require(set(data) <= {"schema_version", "kind", "target", "packages", "unresolved", "origin"},
            "Unknown top-level field (commands/configuration are not supported)")
    require(type(data.get("schema_version")) is int and data["schema_version"] == 1,
            "Unsupported schema_version")
    require(data.get("kind") == "dev-vm-tools.requirements", "Wrong manifest kind")
    require(data.get("target") == {"os_family": "debian"},
            "Requirements mode currently supports Debian/Ubuntu Linux targets only")
    require(data.get("unresolved") == [], "Resolve every unresolved package requirement first")
    packages = data.get("packages")
    require(isinstance(packages, list) and 0 < len(packages) <= len(ALLOWED),
            "Expected a nonempty package list")
    seen = set()
    for item in packages:
        require(isinstance(item, dict) and set(item) <= {"name", "version", "mode", "package_version"},
                "Invalid package fields; arbitrary commands and repositories are not accepted")
        name, version = item.get("name"), item.get("version")
        require(isinstance(name, str) and name in ALLOWED, "Unsupported package name")
        require(name not in seen, f"Duplicate package: {name}")
        seen.add(name)
        require(isinstance(version, str), f"{name}: version must be a string")
        if name in {"uv", "python", "node", "pnpm"}:
            require(EXACT.fullmatch(version), f"{name}: exact x.y.z version required")
            require(set(item) == {"name", "version"}, f"{name}: mode/package_version unsupported")
        elif name == "nginx" and item.get("mode") == "docker":
            require(set(item) == {"name", "version", "mode"} and IMAGE.fullmatch(version),
                    "nginx Docker mode requires a numeric official image tag")
        elif name == "postgresql":
            require(item.get("mode") in {"native", "client", "docker"},
                    "postgresql: select native, client or docker")
            pattern = IMAGE if item["mode"] == "docker" else PG
            require(pattern.fullmatch(version), "postgresql: use a major version for APT or numeric Docker tag")
        elif name == "redis":
            require(item.get("mode") in {"native", "docker"}, "redis: select native or docker")
            require(IMAGE.fullmatch(version), "redis: numeric version/tag required")
            if item["mode"] == "native":
                require("package_version" in item, "Native Redis requires an exact APT package_version")
        else:
            require(version == "system" and set(item) == {"name", "version"},
                    f"{name}: only version=system is supported")
        if "package_version" in item:
            require(name in {"postgresql", "redis"} and item.get("mode") != "docker",
                    "package_version is only supported for native/client database packages")
            require(isinstance(item["package_version"], str) and DEB.fullmatch(item["package_version"]),
                    "Invalid APT package_version")
            upstream = item["package_version"].split(":", 1)[-1]
            require(upstream.startswith(version + ".") or upstream.startswith(version + "-"),
                    "package_version does not match requested database version")
    require("python" not in seen or "uv" in seen, "Python installation requires a pinned uv entry")
    require("pnpm" not in seen or "node" in seen, "pnpm installation requires a pinned Node entry")
    require(not any(p.get("mode") == "docker" for p in packages) or "docker" in seen,
            "Docker database images require an explicit docker package entry")
    return data


def plan(data, prefix):
    """Return only tool-owned actions; no executable content is taken from input."""
    items = {p["name"]: p for p in data["packages"]}
    actions = []
    apt = {"ca-certificates", "curl", "xz-utils"}
    for name, pkg in items.items():
        if name in UTILITY and pkg.get("mode") != "docker":
            apt.add(UTILITY[name])
        if name == "postgresql" and pkg["mode"] in {"native", "client"}:
            suffix = "=" + pkg["package_version"] if "package_version" in pkg else ""
            apt.add(f"postgresql-client-{pkg['version']}{suffix}")
            if pkg["mode"] == "native":
                apt.add(f"postgresql-{pkg['version']}{suffix}")
        if name == "redis" and pkg["mode"] == "native":
            apt.add("redis-server=" + pkg["package_version"])
            apt.add("redis-tools=" + pkg["package_version"])
    actions.append({"operation": "apt", "packages": sorted(apt)})
    for name in ["docker", "uv", "node", "python", "pnpm"]:
        if name in items:
            actions.append({"operation": name, "version": items[name]["version"]})
    for name in ["postgresql", "redis", "nginx"]:
        if name in items and items[name].get("mode") == "docker":
            image = "postgres" if name == "postgresql" else name
            actions.append({"operation": "pull", "image": f"{image}:{items[name]['version']}"})
    return {"installer_version": VERSION, "prefix": str(prefix), "actions": actions,
            "notes": ["Installs packages and pulls images only; no containers, DB roles, restores or app launches.",
                      "APT versions must be available in already-configured authenticated repositories.",
                      "Major-only PostgreSQL requests select that major's available patch version.",
                      "APT maintainer scripts may start native services; review target ports before applying.",
                      "Docker Engine version=system uses the existing official-repository installer.",
                      "Application lockfile dependency installation remains an application workflow."]}


def run(argv, env=None):
    print("+ " + shlex.join(map(str, argv)), flush=True)
    subprocess.run(list(map(str, argv)), check=True, env=env)


def download(url, destination):
    require(url.startswith("https://"), "HTTPS required")
    with urllib.request.urlopen(url, timeout=90) as response:
        require(response.url.startswith("https://"), "Refusing non-HTTPS redirect")
        with destination.open("wb") as output:
            shutil.copyfileobj(response, output)


def apply(data, execution, repo, prefix):
    require(platform.system() == "Linux", "Requirements apply is Linux-only")
    release = platform.freedesktop_os_release()
    ids = (release.get("ID", "") + " " + release.get("ID_LIKE", "")).split()
    require(any(x in ids for x in ["ubuntu", "debian"]), "Apply supports Debian/Ubuntu only")
    require(platform.machine() in {"x86_64", "aarch64", "arm64"}, "Unsupported architecture")
    require(os.geteuid() != 0, "Run as the intended runtime user; system packages use sudo")
    require(shutil.which("sudo"), "sudo required for system package installation")
    # Resolve all requested APT packages before invoking any installer.
    run(["sudo", "apt-get", "update"])
    apt_packages = execution["actions"][0]["packages"]
    run(["apt-get", "--simulate", "install", "--no-install-recommends", *apt_packages])
    run(["sudo", "apt-get", "install", "-y", "--no-install-recommends", *apt_packages])
    prefix.mkdir(parents=True, exist_ok=True)
    runtime_bin = prefix / "bin"
    runtime_bin.mkdir(exist_ok=True)
    env = os.environ.copy()
    env["PATH"] = str(runtime_bin) + os.pathsep + env.get("PATH", "")
    node_version = next((p["version"] for p in data["packages"] if p["name"] == "node"), None)
    for action in execution["actions"][1:]:
        kind = action["operation"]
        version = action.get("version")
        if kind == "docker":
            # Reuse only the existing container-runtime installer. No dev tool defaults.
            with tempfile.TemporaryDirectory() as temporary:
                config = Path(temporary) / "docker.env"
                config.write_text("INSTALL_DOCKER=true\n")
                run(["bash", repo / "install.sh", "--config", config, "--only", "docker"], env)
            require(shutil.which("docker"), "Docker not installed")
            run(["docker", "--version"])
        elif kind == "uv":
            uv = runtime_bin / "uv"
            matched = False
            if uv.exists():
                observed = subprocess.check_output([uv, "--version"], text=True).split()
                matched = len(observed) > 1 and observed[1] == version
            if not matched:
                with tempfile.TemporaryDirectory() as temporary:
                    script = Path(temporary) / "install.sh"
                    download(f"https://astral.sh/uv/{version}/install.sh", script)
                    uv_env = env | {"UV_INSTALL_DIR": str(runtime_bin), "UV_NO_MODIFY_PATH": "1"}
                    run(["sh", script], uv_env)
            observed = subprocess.check_output([uv, "--version"], text=True).split()
            require(len(observed) > 1 and observed[1] == version, "Installed uv version mismatch")
        elif kind == "node":
            arch = "x64" if platform.machine() == "x86_64" else "arm64"
            directory = prefix / f"node-{version}"
            executable = directory / "bin/node"
            if not executable.exists():
                with tempfile.TemporaryDirectory() as temporary:
                    temporary = Path(temporary)
                    filename = f"node-v{version}-linux-{arch}.tar.xz"
                    archive, sums = temporary / filename, temporary / "SHASUMS256.txt"
                    base = f"https://nodejs.org/dist/v{version}"
                    download(f"{base}/{filename}", archive)
                    download(f"{base}/SHASUMS256.txt", sums)
                    entries = {line.split()[1]: line.split()[0] for line in sums.read_text().splitlines()}
                    with archive.open("rb") as source:
                        actual = hashlib.file_digest(source, "sha256").hexdigest()
                    require(entries.get(filename) == actual, "Node archive checksum mismatch")
                    # Verified official archive; reject traversal/devices before extraction.
                    with tarfile.open(archive) as tar:
                        for member in tar.getmembers():
                            parts = Path(member.name).parts
                            require(not member.name.startswith("/") and ".." not in parts,
                                    "Unsafe Node archive path")
                            require(member.isfile() or member.isdir() or member.issym() or member.islnk(),
                                    "Unsafe Node archive member")
                            if member.issym() or member.islnk():
                                link = member.linkname if member.islnk() else posixpath.join(posixpath.dirname(member.name), member.linkname)
                                resolved = posixpath.normpath(link)
                                require(not member.linkname.startswith("/") and resolved.startswith(parts[0] + "/"),
                                        "Unsafe Node archive link")
                    staging = temporary / "node"
                    staging.mkdir()
                    run(["tar", "-xJf", archive, "--strip-components=1", "-C", staging])
                    shutil.move(str(staging), directory)
            require(subprocess.check_output([executable, "--version"], text=True).strip() == f"v{version}",
                    "Installed Node version mismatch")
            env["PATH"] = str(directory / "bin") + os.pathsep + env["PATH"]
        elif kind == "python":
            run([runtime_bin / "uv", "python", "install", version], env)
            run([runtime_bin / "uv", "python", "find", "--managed-python", version], env)
        elif kind == "pnpm":
            npm = prefix / f"node-{node_version}" / "bin/npm"
            run([npm, "install", "--global", "--prefix", prefix, f"pnpm@{version}"], env)
            observed = subprocess.check_output([runtime_bin / "pnpm", "--version"], env=env, text=True).strip()
            require(observed == version, "Installed pnpm version mismatch")
        elif kind == "pull":
            # Docker group membership may require a new login after installation.
            run(["sudo", "docker", "pull", action["image"]], env)
    paths = [str(prefix / f"node-{node_version}" / "bin")] if node_version else []
    paths.append(str(runtime_bin))
    activation = prefix / "env.sh"
    activation.write_text("# Generated runtime PATH; source explicitly in the target service environment.\n"
                          + "export PATH=" + shlex.quote(os.pathsep.join(paths)) + ':"$PATH"\n')
    print(f"Installed requirements. Activate runtime paths: source {shlex.quote(str(activation))}")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--requirements", type=Path, required=True)
    parser.add_argument("--prefix", type=Path, default=Path.home() / ".local/share/dev-vm-tools/requirements")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--dry-run", action="store_true", help="Print validated plan (also the default)")
    group.add_argument("--apply", action="store_true", help="Install the reviewed requirements on this target")
    parser.add_argument("--version", action="version", version=VERSION)
    args = parser.parse_args(argv)
    try:
        data = load_manifest(args.requirements)
        prefix = args.prefix.expanduser().resolve()
        require(prefix != Path("/"), "Invalid installation prefix")
        execution = plan(data, prefix)
        print(json.dumps(execution, indent=2), flush=True)
        if args.apply:
            apply(data, execution, Path(__file__).resolve().parent, prefix)
        return 0
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"Requirements error: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
