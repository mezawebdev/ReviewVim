<p align="center">
  <img src="docs/review-vim.png" width="148" alt="Review Vim owl with a minus and a plus for eyes">
</p>

<h1 align="center">Review Vim</h1>

<p align="center">
  Watch your agent work. Review the diff as it changes.
</p>

Review Vim is a read-only Neovim workspace for macOS. Open it beside your
agent to follow saved edits, preview references, and see what changed since
the last commit. Your regular Neovim setup stays separate.

You can also review pull requests from GitHub and Azure Repos or merge
requests from GitLab.

## Install on macOS

### 1. Ask your agent

Copy this prompt into your coding agent.

```text
Install Review Vim on my Mac using the instructions at
https://github.com/mezawebdev/ReviewVim/blob/main/INSTALL.md
Keep my existing Neovim setup intact and verify that rvim works.
```

### 2. Install manually

With [Homebrew](https://brew.sh) and the Xcode Command Line Tools installed,
run these commands in Terminal. Review Vim requires Neovim 0.12 or later.

```sh
brew install neovim node ripgrep fd
git clone https://github.com/mezawebdev/ReviewVim.git "$HOME/.local/opt/review-vim"
make -C "$HOME/.local/opt/review-vim" install
export PATH="$HOME/.local/bin:$PATH"
rvim --version
```

Add the `export` line to `~/.zshrc` so new terminals find Review Vim before
macOS’s built-in `rvim`. Keep the clone in place. The launcher links to it.

## Start reviewing

Run `rvim .` in the same Git checkout as your agent. Highlight a file to
preview it, press `Tab` for the next change, or use `Space rh` for help.
Quit with `Space qq`.

[User guide](docs/guide.md) · [Keyboard shortcuts](docs/guide.md#lazyvim-profile-and-keyboard) · [Release notes](CHANGELOG.md)
