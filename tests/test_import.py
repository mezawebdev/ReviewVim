"""Exercise the installer and launcher with disposable editor profiles."""

import os
from pathlib import Path
import pty
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
CLI = [ROOT / "bin/rvim", "--import-config"]
INSTALL = ["make", "-o", "deps", "install"]
THEME = "lua/plugins/ui.lua"
OPTIONS = "lua/config/options.lua"


class ImportTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        config = self.home / "my config"
        self.source = config / "nvim"
        self.dest = config / "rvim"
        self.env = dict(os.environ, HOME=str(self.home), XDG_CONFIG_HOME=str(config),
                        BINDIR=str(self.home / "bin"), MAKEFLAGS="", MAKEOVERRIDES="")

    def write(self, path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def command(self, command, success=True):
        result = subprocess.run(command, cwd=ROOT, env=self.env, capture_output=True,
                                input="", text=True, timeout=10)
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result.stdout

    def install(self, answer):
        master, slave = pty.openpty()
        try:
            os.write(master, (answer + "\n").encode())
            subprocess.run(INSTALL, cwd=ROOT, env=self.env, stdin=slave, stdout=slave,
                           stderr=slave, check=True, timeout=10)
        finally:
            os.close(master)
            os.close(slave)

    def test_theme_preview_and_copy(self):
        theme = 'return { { "LazyVim/LazyVim", opts = { colorscheme = "catppuccin" } } }'
        self.write(self.source / THEME, theme)
        self.write(self.source / OPTIONS, '-- colorscheme example\nvim.opt.wrap = true')
        self.write(self.source / "lazyvim.json", '{"extras":[]}')
        self.assertIn(THEME + " [theme]", self.command(CLI + ["--list"]))
        self.command(CLI)
        self.assertFalse(self.dest.exists())
        self.command(CLI + ["--theme"])
        self.assertEqual((self.dest / THEME).read_text(), theme)
        self.assertFalse((self.dest / OPTIONS).exists())
        self.assertFalse((self.dest / "lazyvim.json").exists())
        self.write(self.dest / THEME, "local")
        self.command(CLI + ["--all"])
        self.assertEqual((self.dest / THEME).read_text(), "local")
        self.assertEqual((self.source / THEME).read_text(), theme)
        self.assertTrue((self.dest / OPTIONS).is_file())
        self.assertTrue((self.dest / "lazyvim.json").is_file())

    def test_interactive_install(self):
        self.write(self.source / OPTIONS, "settings")
        self.write(self.source / THEME, 'colorscheme = "catppuccin"')
        self.install("")
        self.assertFalse((self.dest / OPTIONS).exists())
        self.install("2")
        self.assertTrue((self.dest / THEME).exists())
        self.assertFalse((self.dest / OPTIONS).exists())
        self.install("a")  # existing profile suppresses the installer prompt
        self.assertFalse((self.dest / OPTIONS).exists())

    def test_unattended_install_then_choose_files(self):
        self.command(INSTALL)
        self.write(self.source / OPTIONS, "settings")
        self.write(self.source / THEME, "plugins")
        self.assertIn("rvim --import-config", self.command(INSTALL))
        self.assertFalse((self.dest / OPTIONS).exists())
        cli = [self.home / "bin/rvim", "--import-config", "--files", OPTIONS]
        self.command(cli + ["../init.lua"], success=False)
        self.assertFalse((self.dest / OPTIONS).exists())
        self.command(cli)
        self.assertTrue((self.dest / OPTIONS).exists())
        self.assertFalse((self.dest / THEME).exists())

    def test_plain_neovim_custom_location(self):
        source = self.home / "dotfiles"
        for name in ("lua/config/lazy.lua", "lazy-lock.json", "plugin/unrelated.lua"):
            self.write(source / name, "excluded")
        self.write(source / "init.vim", "colorscheme ocean\ncall OtherCode()")
        self.write(source / "colors/ocean.vim", "let g:colors_name='ocean'")
        self.command(CLI + ["--from", str(source), "--all"])
        self.assertEqual(sorted(str(p.relative_to(self.dest)) for p in self.dest.rglob("*") if p.is_file()),
                         ["colors/ocean.vim", "lua/plugins/imported-theme.lua"])
        self.assertIn('colorscheme = "ocean"', (self.dest / "lua/plugins/imported-theme.lua").read_text())

    def test_theme_from_lua_without_running_init(self):
        self.write(self.source / "init.lua", 'error("do not run")\nvim.cmd.colorscheme("desert")')
        self.write(self.source / "lua/plugins/example.lua", 'if true then return {} end\ncolorscheme = "other"')
        self.install("t")
        target = self.dest / "lua/plugins/imported-theme.lua"
        self.assertIn('colorscheme = "desert"', target.read_text())
        self.assertEqual(target.stat().st_mode & 0o077, 0)
        self.assertFalse((self.dest / "init.lua").exists())
        self.assertFalse((self.dest / "lua/plugins/example.lua").exists())

    def test_symlink_boundaries(self):
        dotfiles = self.home / "dotfiles"
        self.write(dotfiles / OPTIONS, "settings")
        self.source.parent.mkdir()
        self.source.symlink_to(dotfiles)
        self.dest.symlink_to(dotfiles)
        self.command(INSTALL)
        self.assertFalse((dotfiles / "lua/plugins").exists())
        self.command(CLI + ["--all"], success=False)
        self.dest.unlink()
        self.dest.mkdir()
        (self.dest / "lua").symlink_to(self.home)
        self.write(dotfiles / "private", "secret")
        (dotfiles / "lazyvim.json").symlink_to(dotfiles / "private")
        self.command(CLI + ["--all"])
        self.assertFalse((self.home / "config/options.lua").exists())
        self.assertFalse((self.dest / "lazyvim.json").exists())
        (self.dest / "lua").unlink()
        self.command(CLI + ["--all"])
        self.assertTrue((self.dest / OPTIONS).exists())


if __name__ == "__main__":
    unittest.main()
