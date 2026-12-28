# Install ReviewVim

ReviewVim runs on macOS and Linux on x86-64 and ARM64. Detect the system with
`uname -sm` and follow the matching steps below. You can start on a fresh
machine. ReviewVim sets up its own LazyVim configuration and plugins.

## 1. Install missing dependencies

### macOS

Check `xcode-select -p`. If the Command Line Tools are missing, run
`xcode-select --install` and let the user complete the installer. Use
[Homebrew](https://brew.sh) for missing packages. If Homebrew is missing,
ask the user before installing a package manager.

```sh
brew install neovim node ripgrep fd python
```

Check `nvim --version`. If Homebrew's Neovim is older than 0.12, upgrade it
with `brew upgrade neovim`.

### Linux

Use a glibc-based distribution. On Ubuntu or Debian, install the missing
packages from this list.

```sh
sudo apt update
sudo apt install build-essential git curl ca-certificates openssl ripgrep fd-find libgomp1 nodejs npm python3
```

On other distributions, use the equivalent packages, including Make, a C
compiler and the GNU OpenMP runtime. The installer recognizes both `fd`
and `fdfind`. If Neovim 0.12 or later is unavailable, the installer downloads
a verified Linux build into ReviewVim's own dependency directory.

## 2. Download and install

Run as the current user. Preserve unrelated commands at `~/.local/bin/rvim`
and `~/.local/bin/review`. If the destination is already a ReviewVim clone,
verify its origin and reuse it. Keep local changes intact.

```sh
git clone https://github.com/mezawebdev/ReviewVim.git "$HOME/.local/opt/review-vim"
make -C "$HOME/.local/opt/review-vim" install
```

Keep the clone in place. Both commands link to its launcher.

## 3. Verify the installation

```sh
export PATH="$HOME/.local/bin:$PATH"
command -v rvim
rvim --version
rvim --help
```

Confirm that `rvim` resolves to the installed launcher and reports the
ReviewVim version. Some systems ship a different `rvim` for restricted Vim.
Ensure the user's interactive shell puts `~/.local/bin` first. Preserve
existing shell settings and avoid duplicate entries.

Tell the user which version was installed, how to start a local review with
`rvim .` inside their Git checkout, and how to update with `rvim --update`.

## Optional remote reviews

Local reviews need no provider account. For GitHub pull requests, install
[GitHub CLI](https://cli.github.com/) and let the user sign in with
`gh auth login`. GitLab and Azure Repos (Azure DevOps) are experimental.
See the [provider setup instructions](docs/guide.md#open-a-gitlab-merge-request-or-azure-devops-pull-request)
if requested. Keep credentials out of chat and shell history.

## Existing Neovim installations

Leave existing Neovim and LazyVim profiles intact. If the installer finds
a profile, skip the prompt with Enter and run `rvim --import-config --list`
to preview the available files. Offer to import the theme or selected files.
Only import files the user chooses. They can run code and may include other
plugins. With their selection, use `rvim --import-config --theme` or
`rvim --import-config --files lua/config/options.lua` with the requested paths.
Existing files in `~/.config/rvim` are preserved. If plugins are missing,
tell the user to run `rvim --setup` in a terminal.
