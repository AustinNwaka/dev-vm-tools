from __future__ import annotations

import contextlib
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("installer", ROOT / "requirements_installer.py")
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


def manifest(packages=None):
    return {"schema_version": 1, "kind": "dev-vm-tools.requirements",
            "target": {"os_family": "debian"}, "unresolved": [],
            "packages": packages or [{"name": "postgresql", "mode": "native", "version": "16"}]}


class RequirementsTests(unittest.TestCase):
    def test_native_plan_has_versioned_server_and_client(self):
        data = installer.validate(manifest())
        packages = installer.plan(data, Path("/prefix"))["actions"][0]["packages"]
        self.assertIn("postgresql-16", packages)
        self.assertIn("postgresql-client-16", packages)

    def test_client_does_not_install_server(self):
        data = installer.validate(manifest([{"name": "postgresql", "mode": "client", "version": "16"}]))
        self.assertNotIn("postgresql-16", installer.plan(data, Path("/prefix"))["actions"][0]["packages"])

    def test_docker_pulls_only_and_requires_runtime(self):
        packages = [{"name": "postgresql", "mode": "docker", "version": "16-alpine"}]
        with self.assertRaises(ValueError):
            installer.validate(manifest(packages))
        data = installer.validate(manifest(packages + [{"name": "docker", "version": "system"}]))
        actions = installer.plan(data, Path("/prefix"))["actions"]
        self.assertEqual(actions[-1], {"operation": "pull", "image": "postgres:16-alpine"})
        self.assertFalse(any("postgresql-16" in x for x in actions[0]["packages"]))
        self.assertFalse(any(x["operation"] in {"run", "restore", "discover"} for x in actions))

    def test_docker_nginx_pulls_image_without_installing_native_service(self):
        packages = [{"name": "nginx", "mode": "docker", "version": "1.27.5-alpine"}]
        with self.assertRaises(ValueError):
            installer.validate(manifest(packages))
        data = installer.validate(manifest(packages + [{"name": "docker", "version": "system"}]))
        actions = installer.plan(data, Path("/prefix"))["actions"]
        self.assertNotIn("nginx", actions[0]["packages"])
        self.assertEqual(actions[-1], {"operation": "pull", "image": "nginx:1.27.5-alpine"})

    def test_native_nginx_contract_remains_compatible(self):
        data = installer.validate(manifest([{"name": "nginx", "version": "system"}]))
        self.assertIn("nginx", installer.plan(data, Path("/prefix"))["actions"][0]["packages"])

    def test_native_redis_exact_apt_pin(self):
        data = installer.validate(manifest([{"name": "redis", "mode": "native", "version": "7.0.15",
                                             "package_version": "5:7.0.15-1~deb12u5"}]))
        self.assertIn("redis-server=5:7.0.15-1~deb12u5", installer.plan(data, Path("/prefix"))["actions"][0]["packages"])

    def test_unresolved_or_wrong_schema_rejected(self):
        for changes in [{"unresolved": ["choose DB mode"]}, {"schema_version": True},
                        {"schema_version": 2}, {"commands": ["echo bad"]},
                        {"target": {"os_family": "rhel"}}]:
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                installer.validate(manifest() | changes)

    def test_injection_and_unpinned_versions_rejected(self):
        for value in ["latest", "16;touch /tmp/oops", "$(id)", "--help", "16\nRUN=x", "16 && id"]:
            with self.subTest(value=value), self.assertRaises(ValueError):
                installer.validate(manifest([{"name": "postgresql", "mode": "native", "version": value}]))
        with self.assertRaises(ValueError):
            installer.validate(manifest([{"name": "node", "version": "22"}]))

    def test_dependencies_duplicates_and_unknown_fields(self):
        cases = [[{"name": "python", "version": "3.14.0"}],
                 [{"name": "pnpm", "version": "11.0.0"}],
                 [{"name": "git", "version": "system", "command": "id"}],
                 [{"name": "git", "version": "system"}] * 2,
                 [{"name": "redis", "version": "7", "mode": "native"}],
                 [{"name": "postgresql", "version": "16", "mode": "native", "package_version": "17.2-1"}]]
        for packages in cases:
            with self.subTest(packages=packages), self.assertRaises(ValueError):
                installer.validate(manifest(packages))

    def test_duplicate_json_keys_rejected(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "requirements.json"
            path.write_text('{"schema_version":1,"schema_version":2}')
            with self.assertRaises(ValueError):
                installer.load_manifest(path)

    def test_default_and_dry_run_never_apply_or_write(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "requirements.json"
            path.write_text(json.dumps(manifest()))
            prefix = Path(temporary) / "must-not-exist"
            for args in [[], ["--dry-run"]]:
                with patch.object(installer, "apply") as apply, contextlib.redirect_stdout(io.StringIO()):
                    self.assertEqual(installer.main(["--requirements", str(path), "--prefix", str(prefix), *args]), 0)
                    apply.assert_not_called()
                self.assertFalse(prefix.exists())

    def test_shell_entrypoint_does_not_load_config_or_write_log(self):
        with tempfile.TemporaryDirectory() as temporary:
            temporary = Path(temporary)
            script = temporary / "install.sh"
            script.write_text((ROOT / "install.sh").read_text())
            (temporary / "requirements_installer.py").write_text((ROOT / "requirements_installer.py").read_text())
            (temporary / "config.env").write_text("exit 42\n")
            path = temporary / "requirements.json"
            path.write_text(json.dumps(manifest()))
            result = subprocess.run(["bash", script, "--requirements", path, "--dry-run"], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse((temporary / "install.log").exists())

    def test_apply_preview_uses_same_validated_plan(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "requirements.json"
            path.write_text(json.dumps(manifest()))
            with patch.object(installer, "apply") as apply, contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(installer.main(["--requirements", str(path), "--apply"]), 0)
                self.assertEqual(apply.call_count, 1)
                self.assertEqual(apply.call_args.args[1]["actions"][0]["operation"], "apt")


if __name__ == "__main__":
    unittest.main()
