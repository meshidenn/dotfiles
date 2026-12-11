"""一時ホームと偽のコマンドで portable セットアップの動作を検証する。"""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[1]


class PortableSetupTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="dotfiles-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.home = self.root / 'home with spaces "quoted" $cash'
        self.home.mkdir()
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.calls = self.root / "calls"
        self.env = {
            "HOME": str(self.home),
            "PATH": f"{self.bin}:/usr/bin:/bin:/usr/sbin:/sbin",
            "LANG": "C",
            "TERM": "xterm-256color",
            "HISTFILE": "/dev/null",
            "GIT_CONFIG_NOSYSTEM": "1",
            "DOTFILES_TEST_CALLS": str(self.calls),
        }
        for name in ("nix", "sudo", "curl", "wget"):
            self.tool(name, f'echo unexpected-{name} >> "$DOTFILES_TEST_CALLS"\nexit 91\n')

    def tool(self, name, body):
        path = self.bin / name
        path.write_text("#!/bin/sh\n" + body)
        path.chmod(0o755)

    def run_command(self, args, success=True):
        result = subprocess.run(
            args, env=self.env, cwd=self.root, text=True, capture_output=True,
            timeout=30,
        )
        if success:
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        return result

    def setup_portable(self, *options, success=True, repo=REPO):
        return self.run_command(
            ["/bin/bash", str(repo / "setup.sh"), "--portable", *options], success,
        )

    def shell(self, command, interactive=True):
        return self.run_command([
            "/bin/bash", "--noprofile", "--norc",
            "-ic" if interactive else "-c", "set -e\n" + command,
        ])

    def git_value(self, key):
        # Git の通常動作と同じく XDG と ~/.gitconfig の両方を読む
        return self.run_command(["/usr/bin/git", "config", "--includes", "--get", key]).stdout.strip()

    def snapshot(self):
        # symlink の先にあるリポジトリやランタイム状態は走査しない
        result = {}
        for directory, directories, files in os.walk(self.home):
            for name in directories + files:
                path = Path(directory) / name
                key = str(path.relative_to(self.home))
                if path.is_symlink():
                    result[key] = ("link", os.readlink(path))
                elif path.is_file():
                    result[key] = ("file", path.read_bytes(), path.stat().st_mode)
                else:
                    result[key] = ("directory",)
        return result

    def test_first_install_without_nix_or_network(self):
        self.setup_portable()
        self.assertTrue((self.home / ".config/dotfiles/bash").is_symlink())
        self.assertEqual(self.git_value("alias.st"), "status")
        self.assertEqual(self.git_value("user.name"), "meshidenn")
        self.assertFalse(self.calls.exists())
        result = self.shell(
            'source "$HOME/.bashrc"; alias ll; '
            'test "$HISTSIZE" = 1000; test "$HISTFILESIZE" = 2000; '
            'shopt -q histappend; [[ -o vi ]]; '
            'test "$DOTFILES_PORTABLE_LOADED" = 1'
        )
        self.assertIn("ls -alF", result.stdout)

    def test_existing_files_backed_up_and_repeat_is_unchanged(self):
        originals = {
            ".bashrc": 'module() { export MODULE_TEST=loaded; }\nmodule load compiler\n',
            ".bash_profile": '# 施設の login 設定\nsource "$HOME/.bashrc"\n',
            ".gitconfig": '[user]\n    name = Cluster User\n    email = cluster@example.com',
            ".tmux.conf": "# 既存設定\nset -g status off",
        }
        for name, contents in originals.items():
            (self.home / name).write_text(contents)
        (self.home / ".bashrc").chmod(0o640)
        self.setup_portable()
        for name, contents in originals.items():
            self.assertIn(contents, (self.home / name).read_text())
            backups = list(self.home.glob(name + ".dotfiles-backup.*"))
            self.assertEqual(len(backups), 1)
            self.assertEqual(backups[0].read_text(), contents)
        self.assertEqual((self.home / ".bashrc").stat().st_mode & 0o777, 0o640)
        self.assertEqual(self.git_value("user.name"), "Cluster User")
        self.assertEqual(self.git_value("user.email"), "cluster@example.com")
        before = self.snapshot()
        self.setup_portable()
        self.assertEqual(before, self.snapshot())
        self.shell('source "$HOME/.bash_profile"; test "$MODULE_TEST" = loaded; alias g')

    def test_login_profile_and_tool_initialization_run_once(self):
        for name in ("mise", "fzf", "zoxide", "starship"):
            self.tool(name, f'echo {name} >> "$DOTFILES_TEST_CALLS"\n'
                      f"echo 'export TEST_{name.upper()}=enabled'\n")
        # Bash が選ぶ .profile を維持し、.bash_profile は新設しない
        (self.home / ".profile").write_text("export SITE_PROFILE=kept\n")
        self.setup_portable()
        self.assertFalse((self.home / ".bash_profile").exists())
        self.shell(
            'source "$HOME/.profile"; source "$HOME/.bashrc"; '
            'test "$SITE_PROFILE" = kept; test "$TEST_STARSHIP" = enabled; '
            'test "$TEST_MISE" = enabled; test "$TEST_FZF" = enabled; '
            'test "$TEST_ZOXIDE" = enabled'
        )
        self.assertEqual(self.calls.read_text().splitlines(), ["mise", "fzf", "zoxide", "starship"])
        self.run_command(["/bin/sh", "-n", str(self.home / ".profile")])

    def test_old_fzf_uses_existing_integration(self):
        self.tool("fzf", "exit 2\n")
        (self.home / ".fzf.bash").write_text("export TEST_OLD_FZF=enabled\n")
        self.setup_portable()
        self.shell('source "$HOME/.bashrc"; test "$TEST_OLD_FZF" = enabled')

    def test_noninteractive_shell_does_not_initialize_tools(self):
        self.tool("starship", 'echo unexpected-starship >> "$DOTFILES_TEST_CALLS"\n')
        self.setup_portable()
        self.shell('source "$HOME/.bashrc"; test -z "${DOTFILES_PORTABLE_LOADED:-}"', interactive=False)
        self.assertFalse(self.calls.exists())

    def test_custom_xdg_and_existing_xdg_configs(self):
        config = self.home / "custom config"
        self.env["XDG_CONFIG_HOME"] = str(config)
        (config / "git").mkdir(parents=True)
        (config / "git/config").write_text("[user]\n    email = site@example.com\n")
        (config / "tmux").mkdir()
        (config / "tmux/tmux.conf").write_text("set -g status off\n")
        self.setup_portable()
        self.assertEqual(self.git_value("user.email"), "site@example.com")
        self.assertFalse((self.home / ".gitconfig").exists())
        self.assertFalse((self.home / ".tmux.conf").exists())
        self.assertIn("source-file", (config / "tmux/tmux.conf").read_text())
        self.shell('source "$HOME/.bash_profile"; alias g')

    def test_conflicts_are_detected_before_any_writes(self):
        config = self.home / ".config"
        config.mkdir()
        (config / "starship.toml").write_text("# 既存設定\n")
        before = self.snapshot()
        self.setup_portable(success=False)
        self.assertEqual(before, self.snapshot())

    def test_both_global_git_configs_keep_existing_precedence(self):
        config = self.home / ".config/git"
        config.mkdir(parents=True)
        (config / "config").write_text("[user]\n    email = site@example.com\n")
        (self.home / ".gitconfig").write_text("[core]\n    editor = nano\n")
        self.setup_portable()
        self.assertEqual(self.git_value("user.email"), "site@example.com")
        self.assertEqual(self.git_value("core.editor"), "nano")

    def test_ai_download_failure_is_reported(self):
        self.setup_portable("--install-ai", success=False)
        self.assertEqual(self.calls.read_text().splitlines(), ["unexpected-curl"])

    def test_symlinked_bashrc_is_not_modified(self):
        original = self.root / "managed-bashrc"
        original.write_text("# Nix / Stow 管理の設定\n")
        (self.home / ".bashrc").symlink_to(original)
        before = self.snapshot()
        self.setup_portable(success=False)
        self.assertEqual(before, self.snapshot())
        self.assertEqual(original.read_text(), "# Nix / Stow 管理の設定\n")

    def test_symlinked_parent_is_not_modified(self):
        shared = self.root / "shared config"
        shared.mkdir()
        (self.home / ".config").symlink_to(shared, target_is_directory=True)
        before = self.snapshot()
        self.setup_portable(success=False)
        self.assertEqual(before, self.snapshot())
        self.assertEqual(list(shared.iterdir()), [])

    def test_incomplete_managed_block_is_rejected(self):
        (self.home / ".bashrc").write_text("# >>> dotfiles portable >>>\n")
        before = self.snapshot()
        self.setup_portable(success=False)
        self.assertEqual(before, self.snapshot())

    def test_dry_run_and_invalid_options_do_not_write(self):
        for options, success in ((["--dry-run", "--install-ai"], True), (["--unknown"], False)):
            self.setup_portable(*options, success=success)
            self.assertEqual(list(self.home.iterdir()), [])
            self.assertFalse(self.calls.exists())
        self.env["XDG_CONFIG_HOME"] = "relative/path"
        self.setup_portable(success=False)
        self.assertEqual(list(self.home.iterdir()), [])

    def test_ai_installers_are_only_called_when_requested(self):
        # ネットワークの代わりにローカルの短いインストーラを返す
        self.tool("curl", 'echo "curl $*" >> "$DOTFILES_TEST_CALLS"\n'
                  "printf '%s\\n' 'echo installed >> \"$DOTFILES_TEST_CALLS\"'\n")
        self.setup_portable("--install-ai")
        calls = self.calls.read_text().splitlines()
        self.assertEqual(sum(line == "installed" for line in calls), 3)
        self.assertEqual(sum(line.startswith("curl ") for line in calls), 3)

    def test_nix_mode_keeps_explicit_profile_and_ai_setup(self):
        self.tool("nix", 'printf "%s\\n" "$*" >> "$DOTFILES_TEST_CALLS"\n')
        for name in ("claude", "codex", "agy"):
            self.tool(name, "exit 0\n")
        self.run_command(["/bin/bash", str(REPO / "setup.sh"), "hiroki-iida@work-linux"])
        self.assertEqual(self.calls.read_text().strip(),
                         f"run home-manager -- switch --flake {REPO}#hiroki-iida@work-linux -b backup")
        self.assertEqual(list(self.home.iterdir()), [])

    def test_repository_path_with_spaces(self):
        repo = self.root / "repo with spaces"
        repo.mkdir()
        shutil.copy2(REPO / "setup.sh", repo)
        shutil.copytree(REPO / "scripts", repo / "scripts")
        shutil.copytree(REPO / "home/files", repo / "home/files")
        self.setup_portable(repo=repo)
        self.shell('source "$HOME/.bashrc"; alias g')
        self.assertEqual(self.git_value("alias.st"), "status")


if __name__ == "__main__":
    unittest.main(verbosity=2)
