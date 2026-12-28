"""Offer a one-time copy of personal overrides without starting Neovim."""

import argparse
import os
import re
import sys
from pathlib import Path


def linked(root, relative):
    return any((root / part).is_symlink() for part in (relative, *relative.parents))


def candidates(source):
    for name in ("options", "keymaps", "autocmds"):
        yield Path("lua/config", name + ".lua")
    yield Path("lazyvim.json")
    yield Path("lua/plugins.lua")
    for folder in ("lua/plugins", "colors", "after/colors"):
        directory = source / folder
        suffixes = (".lua",) if folder == "lua/plugins" else (".vim", ".lua")
        if not linked(source, Path(folder)) and directory.is_dir():
            for path in sorted(directory.iterdir()):
                if not path.name.startswith(".") and path.suffix in suffixes and path.name.isprintable():
                    yield path.relative_to(source)


def init_theme(source):
    # Recognize standalone literal commands only. Never source an init file.
    for filename, pattern in (
        ("init.lua", r"""vim\.cmd(?:\.colorscheme\s*\(?\s*['"]|\s*\(?\s*['"]colorscheme\s+)([\w.-]+)['"]\s*\)?"""),
        ("init.vim", r"colorscheme\s+([\w.-]+)"),
    ):
        path = source / filename
        if not path.is_symlink() and path.is_file():
            for line in path.read_text(errors="replace").splitlines():
                match = re.fullmatch(pattern, line.strip())
                if match:
                    return match[1]


def is_theme(path, data):
    if "colors" in path.parts or re.search("theme|colorscheme|^colors$", path.stem, re.I):
        return True
    for line in data.splitlines():
        # The LazyVim starter includes inactive sample specs after an early return.
        if line.strip() == b"if true then return {} end":
            break
        if re.search(rb"\bcolorscheme\b", line.partition(b"--")[0]):
            return True
    return False


def discover(source):
    for path in candidates(source):
        if linked(source, path) or not (source / path).is_file():
            continue
        data = (source / path).read_bytes()
        yield str(path), data, "theme" if is_theme(path, data) else ""

    path = "lua/plugins/imported-theme.lua"
    name = init_theme(source)
    if name and not (source / path).exists():
        spec = 'return { { "LazyVim/LazyVim", opts = { colorscheme = "%s" } } }\n' % name
        yield path, spec.encode(), "theme from init: " + name


def blocked(dest, name):
    path = Path(name)
    return linked(dest, path) or (dest / path).exists() or any(
        (dest / parent).exists() and not (dest / parent).is_dir() for parent in path.parents
    )


def choose(files, themes):
    choices = "[t] themes, " if themes else ""
    while True:
        answer = input("Copy " + choices + "[a] all, file numbers (1,3), or Enter to skip: ").strip().lower()
        if not answer:
            return []
        if answer == "a":
            return files
        if themes and answer == "t":
            return themes
        numbers = [part.strip() for part in answer.split(",")]
        if all(n.isdecimal() and 1 <= int(n) <= len(files) for n in numbers):
            return [files[int(n) - 1] for n in numbers]
        print("Choose from the listed files.")


def run(args, parser):
    config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config").resolve()
    source = (args.source or config / "nvim").expanduser().resolve()
    dest = config / "rvim"
    if not source.is_dir():
        if not args.install:
            parser.error(f"no Neovim profile at {source}")
        return
    if dest.is_symlink() or source == dest or dest in source.parents or source in dest.parents:
        raise ValueError("use separate Neovim and ReviewVim profiles with a non-symlink ReviewVim directory")

    interactive = sys.stdin.isatty() and sys.stdout.isatty()
    if args.install and (not interactive or any(p.is_symlink() or p.is_file() for p in dest.rglob("*"))):
        print("Found a Neovim profile. Run rvim --import-config to choose settings later.")
        return

    files = {}
    themes = []
    for path, data, theme in discover(source):
        if blocked(dest, path):
            print(f"Skipping {path} (existing file or linked path)")
            continue
        files[path] = data
        if theme:
            themes.append(path)
            theme = f" [{theme}]"
        if len(files) == 1:
            print(f"Neovim settings in {source}")
        print(f"  {len(files):2}. {path}{theme}")
    if args.files:
        for name in args.files:
            if name not in files:
                parser.error(f"unavailable file: {name}")
    if not files:
        if not args.install:
            print("No new supported settings found.")
        return
    print(f"Copies whole files into {dest}. Theme files can include other plugins.")
    print("Only import settings you trust. They run as code when ReviewVim starts.")
    if args.list:
        return
    if args.files:
        selected = args.files
    elif args.theme:
        selected = themes
        if not themes:
            print("No theme files detected. Use --files to choose a plugin spec.")
    elif args.all:
        selected = files
    elif interactive:
        selected = choose(list(files), themes)
    else:
        print("Run rvim --import-config in a terminal to choose files.")
        return

    os.umask(0o077)
    for name in dict.fromkeys(selected):
        if blocked(dest, name):
            raise ValueError(f"destination changed during import: {name}")
        target = dest / name
        target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        with target.open("xb") as stream:
            stream.write(files[name])
        print(f"Imported {name}")
    if selected:
        print("Run rvim --setup to install missing plugins, then restart ReviewVim.")


def main():
    parser = argparse.ArgumentParser(prog="rvim --import-config", description=__doc__)
    parser.add_argument("--from", dest="source", type=Path, metavar="DIR", help="alternate Neovim config directory")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--install", action="store_true", help=argparse.SUPPRESS)
    action.add_argument("--list", action="store_true", help="preview available settings")
    action.add_argument("--theme", action="store_true", help="copy files marked as themes")
    action.add_argument("--all", action="store_true", help="copy all listed files")
    action.add_argument("--files", nargs="+", metavar="PATH", help="copy specific paths from --list")
    args = parser.parse_args()
    try:
        run(args, parser)
    except EOFError:
        print()
    except (OSError, ValueError) as error:
        if not args.install:
            parser.error(str(error))
        print(f"Skipped optional Neovim import: {error}", file=sys.stderr)


if __name__ == "__main__":
    main()
