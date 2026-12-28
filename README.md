<p align="center">
  <img src="docs/review-vim.png" width="148" alt="ReviewVim owl with a minus and a plus for eyes">
</p>

<h1 align="center">ReviewVim</h1>

ReviewVim is a standalone, read-only Neovim distribution for code review on
macOS and Linux. Follow local edits as files are saved, review GitHub pull
requests, and preview references in Blast Radius without leaving the diff.

![ReviewVim showing an inline diff in money.ts alongside the Explorer, Recent activity, and Blast Radius panels](docs/screenshots/dashboard.png)

<details>
<summary>More screenshots · Reference preview and side-by-side diff</summary>

**Reference preview** · Press `Enter` on a reference in Blast Radius to peek at the
code. Press `Esc` to return to the list or `Enter` again to open the file.

![A floating preview highlights where Price.vue imports money.ts while the original diff stays open](docs/screenshots/reference.png)

**Side-by-side diff** · Press `Space ri` to compare the base and working tree
side by side. Press it again to return to the inline diff.

![The Changes tab lists modified files while the base and working tree versions of Price.vue appear side by side](docs/screenshots/comparison.png)

</details>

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

# For future sessions, uncomment the line for your shell.
# echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
# echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
```

#### Linux (Ubuntu or Debian)

ReviewVim installs a private copy of Neovim if needed.

```sh
sudo apt update
sudo apt install build-essential git curl ca-certificates openssl ripgrep fd-find libgomp1 nodejs npm python3
git clone https://github.com/mezawebdev/ReviewVim.git "$HOME/.local/opt/review-vim"
make -C "$HOME/.local/opt/review-vim" install

export PATH="$HOME/.local/bin:$PATH"
rvim --version

# For future sessions, uncomment the line for your shell.
# echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
# echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
```

## Start reviewing

Run `rvim .` in your Git checkout to follow uncommitted changes. Committed
edits clear automatically. To include branch commits, use `rvim --base origin/main`.
Highlight a file to preview it, press `Tab` for the next change, or use
`Space rh` for help. Quit with `Space qq`.

- For [GitHub reviews](docs/guide.md#open-a-github-pr-or-branch), install the
  [GitHub CLI](https://cli.github.com/) and run `gh auth login` first.
- Support for [GitLab and Azure Repos (Azure DevOps)](docs/guide.md#open-a-gitlab-merge-request-or-azure-devops-pull-request) is experimental.

### Already use Neovim?

On a fresh install, ReviewVim offers to copy your theme or selected settings
from Neovim into `~/.config/rvim`. Press Enter to skip, or run
[`rvim --import-config`](docs/guide.md#import-neovim-settings) anytime.
Your original profile stays untouched. Run `rvim --setup` for missing plugins.

## Update ReviewVim

Run these commands from any directory to install the latest stable release
and check the installed version. Restart ReviewVim afterward.

```sh
rvim --update
rvim --version
```

If the updater says your checkout is ahead, try again after the next release.

[User guide](docs/guide.md) · [Keyboard shortcuts](docs/guide.md#lazyvim-profile-and-keyboard) · [Release notes](CHANGELOG.md) · [MIT license](LICENSE)
