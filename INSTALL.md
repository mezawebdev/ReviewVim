# Install Review Vim on macOS

These instructions are for an agent installing Review Vim for the current
user on an Apple Silicon or Intel Mac. Leave the user's Neovim configuration
and existing Review Vim settings intact.

## 1. Check prerequisites

Check for Git, Make, a C compiler, curl, Neovim 0.12+, Node.js with npm,
ripgrep and fd. Python 3.9+ is needed for updates and remote reviews.
If the Xcode Command Line Tools are missing, run `xcode-select --install`
and let the user complete the macOS installer.

With Homebrew available, install only the missing packages from this list.

```sh
brew install neovim node ripgrep fd python
```

Check `nvim --version`. If Homebrew's Neovim is older than 0.12, upgrade it
with `brew upgrade neovim`. If Homebrew is missing, ask the user before
installing a package manager.

## 2. Download and install

Check whether `~/.local/bin/rvim` or `~/.local/bin/review` already exists.
Preserve unrelated commands. If the destination is already a Review Vim
clone, verify its origin and reuse it. Keep local changes intact.

```sh
git clone https://github.com/mezawebdev/ReviewVim.git "$HOME/.local/opt/review-vim"
make -C "$HOME/.local/opt/review-vim" install
```

Keep this clone in place. Both commands link to its launcher. The installer
downloads pinned dependencies and creates a separate `rvim` profile.

## 3. Verify the installation

```sh
export PATH="$HOME/.local/bin:$PATH"
command -v rvim
rvim --version
rvim --help
```

Confirm that `rvim` resolves to the installed launcher and the version
starts with `Review Vim`. macOS also ships `/usr/bin/rvim`, which runs
restricted Vim. Ensure the user's interactive shell puts `~/.local/bin`
first. Preserve existing shell settings and avoid duplicate entries.

Tell the user which version was installed and how to start a review with
`rvim .` inside their Git checkout. Remote reviews have additional
[authentication requirements](docs/guide.md#open-a-github-pr-or-branch).
