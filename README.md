<p align="center">
  <img src="docs/review-vim.png" width="148" alt="ReviewVim owl with a minus and a plus for eyes">
</p>

<h1 align="center">ReviewVim</h1>

ReviewVim is a standalone, read-only code review tool for macOS and Linux.
Follow local edits as your agent saves files, or review changes from GitHub,
GitLab, and Azure Repos. Browse diffs and preview references without losing
your place.

## Install

### 1. Ask your agent

```text
Install ReviewVim using https://github.com/mezawebdev/ReviewVim/blob/main/INSTALL.md
Follow the steps for my operating system and verify that rvim works.
```

### 2. Install manually

#### macOS

Use [Homebrew](https://brew.sh). If the Xcode Command Line Tools are missing,
run `xcode-select --install` first.

```sh
brew install neovim node ripgrep fd python
git clone https://github.com/mezawebdev/ReviewVim.git "$HOME/.local/opt/review-vim"
make -C "$HOME/.local/opt/review-vim" install
export PATH="$HOME/.local/bin:$PATH"
rvim --version
```

Keep the clone in place and add the `export` line to `~/.zshrc` for new terminals.

#### Linux (Ubuntu or Debian)

ReviewVim installs a private copy of Neovim if needed.

```sh
sudo apt update
sudo apt install build-essential git curl ca-certificates openssl ripgrep fd-find libgomp1 nodejs npm python3
git clone https://github.com/mezawebdev/ReviewVim.git "$HOME/.local/opt/review-vim"
make -C "$HOME/.local/opt/review-vim" install
export PATH="$HOME/.local/bin:$PATH"
rvim --version
```

Keep the clone in place and add the `export` line to `~/.bashrc` or `~/.zshrc`
for new terminals.

## Start reviewing

Run `rvim .` in your Git checkout. Highlight a file to preview it, press
`Tab` for the next change, or use `Space rh` for help. Quit with `Space qq`.

### Already use Neovim?

ReviewVim keeps its settings in `~/.config/rvim`. Your existing `~/.config/nvim`
and plugins stay untouched.

[User guide](docs/guide.md) · [Keyboard shortcuts](docs/guide.md#lazyvim-profile-and-keyboard) · [Release notes](CHANGELOG.md)
