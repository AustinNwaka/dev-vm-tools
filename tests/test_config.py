import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


class ConfigTests(unittest.TestCase):
    def test_example_is_never_sourced(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            shutil.copy(Path(__file__).resolve().parents[1] / "install.sh", root)
            (root / ".env.example").write_text("exit 42\n")
            (root / "alias.env").symlink_to(".env.example")

            def run(*args):
                return subprocess.run(
                    ["bash", "install.sh", "--dry-run", "--only", "tailscale", *args],
                    cwd=root, capture_output=True, text=True,
                )

            fallback = run()
            self.assertEqual(fallback.returncode, 0, fallback.stderr)
            self.assertIn("using built-in defaults", fallback.stdout)
            for path in (".env.example", "alias.env"):
                result = run("--config", path)
                self.assertEqual(result.returncode, 1)
                self.assertIn("documentation only", result.stdout)
            (root / "config.env").write_text("echo local-config-loaded\n")
            self.assertIn("local-config-loaded", run().stdout)
