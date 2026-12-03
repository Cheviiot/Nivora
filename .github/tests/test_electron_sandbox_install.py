from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
PACKAGES = {"opencode": "OpenCode", "yandex-music": "YandexMusic"}


class ElectronSandboxInstallTest(unittest.TestCase):
    def run_hook(self, package, install_dir, *, change=None, rejected_path=""):
        with tempfile.TemporaryDirectory() as temp_dir:
            root = Path(temp_dir)
            tools = root / "bin"
            tools.mkdir()
            (tools / "chmod").symlink_to(shutil.which("chmod"))
            # Simulate installed RPM ownership without requiring root. Use real modes.
            stat = tools / "stat"
            real_stat = shlex.quote(shutil.which("stat"))
            stat.write_text(
                "#!/bin/bash\n"
                'if [[ "$4" == "${REJECTED_PATH}" ]]; then\n'
                f'    printf "1000:1000:%s\\n" "$({real_stat} -c %a -- "$4")"\n'
                "else\n"
                f'    printf "0:0:%s\\n" "$({real_stat} -c %a -- "$4")"\n'
                "fi\n"
            )
            stat.chmod(0o755)

            application = root / "opt" / install_dir
            application.mkdir(parents=True)
            sandbox = application / "chrome-sandbox"
            application.parent.chmod(0o755)
            application.chmod(0o755)
            sandbox.touch()
            sandbox.chmod(0o755)
            if change == "sandbox link":
                target = application / "unrelated"
                sandbox.rename(target)
                sandbox.symlink_to(target)
            elif change == "directory link":
                target = root / "unrelated"
                application.rename(target)
                application.symlink_to(target, target_is_directory=True)
                target /= "chrome-sandbox"
            elif change == "writable directory":
                application.chmod(0o775)
                target = sandbox
            elif change == "writable file":
                sandbox.chmod(0o775)
                target = sandbox
            else:
                target = sandbox

            hook = (ROOT / package / "postinstall.sh").read_text()
            hook = hook.replace(
                f"sandbox=/opt/{install_dir}/chrome-sandbox",
                f"sandbox={shlex.quote(str(sandbox))}",
            )
            mode_before = target.stat().st_mode & 0o7777
            result = subprocess.run(
                ["/bin/bash", "-c", hook, "postinstall", "2"],
                env={
                    "PATH": str(tools),
                    "REJECTED_PATH": str(application / rejected_path) if rejected_path else "",
                },
                text=True,
                capture_output=True,
            )
            return result, mode_before, target.stat().st_mode & 0o7777

    def test_upgrade_sets_the_mode_on_the_regular_packaged_helper(self):
        for package, install_dir in PACKAGES.items():
            with self.subTest(package=package):
                result, _, mode = self.run_hook(package, install_dir)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(mode, 0o4755)

    def test_upgrade_rejects_untrusted_files_and_parents(self):
        for package, install_dir in PACKAGES.items():
            for change in ("sandbox link", "directory link", "writable directory", "writable file"):
                with self.subTest(package=package, change=change):
                    result, mode_before, mode = self.run_hook(package, install_dir, change=change)
                    self.assertEqual(result.returncode, 1, result.stderr)
                    self.assertEqual(mode, mode_before)
            with self.subTest(package=package, change="unprivileged owner"):
                result, mode_before, mode = self.run_hook(
                    package, install_dir, rejected_path="chrome-sandbox"
                )
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertEqual(mode, mode_before)
