# Release notes

## v0.4.0

Bring your Neovim theme and settings into ReviewVim. Fresh installs in a
terminal now offer a picker when ReviewVim finds compatible settings.
Press Enter to skip or run `rvim --import-config` anytime.

- Preview available files with `rvim --import-config --list`. Choose the
  detected theme files, individual files or all supported settings.
- Import LazyVim extras, plugin specs, options, keymaps and autocommands.
  ReviewVim also recognizes simple colorscheme commands in Neovim startup files.
- Imports copy whole files into the separate ReviewVim profile. Your original
  Neovim profile stays untouched and existing ReviewVim files are skipped.
  Choose files you trust and run `rvim --setup` for missing plugins.

Run `rvim --update`, restart ReviewVim and check `rvim --version`.

## v0.3.1

Local reviews now follow the current `HEAD` by default. Committed edits
clear from the Explorer and editor without a restart. After a partial
commit, the diff shows what remains against the new commit.

- Saves to open files and Git events trigger a refresh. A periodic check
  catches other edits and missed events.
- ReviewVim follows branch switches and starts tracking edits after the
  first commit in a new repository.
- To include committed branch changes, use `rvim --base origin/main` or
  configure a review base. To override that setting and follow only local
  edits, use `rvim --base HEAD`. Snapshot reviews stay pinned.

Run `rvim --update`, restart ReviewVim and check `rvim --version`.

## v0.3.0

Press `Space rm` to try **Code Rain**, a full-screen view that uses your
Neovim theme. Text streams move in the background while code snippets
stay still long enough to read.

- Follow saved edits as they arrive. A ripple marks a change to HEAD.
- During quiet periods, browse Source, Connections, History and Hotspots
  with `[` and `]`. Connections finds matching words in other files.
  Hotspots shows which files changed together over up to 60 recent
  non-merge commits.
- Press `Space` to pause, `Tab` to select a file and `Enter` to preview it.
  Press `Esc` to go back or `Space rm` to return to your review.

Run `rvim --update` from any directory, then restart ReviewVim.
Use `rvim --version` to verify the installed version.

## v0.2.0

ReviewVim now supports macOS and glibc-based Linux on x86-64 and ARM64.

- The Linux installer includes a private copy of Neovim if the system lacks Neovim 0.12 or newer.
- The Impact panel is now **Blast Radius**. Press `Enter` on a possible reference to preview it, then `Esc` to return or `Enter` again to open it in the editor.
- The README includes standalone installation steps for each platform and screenshots of the dashboard, reference preview and side-by-side diff.
- ReviewVim is now available under the MIT license.

**Experimental providers.** We verified a public GitLab.com merge request
end to end without signing in. Authenticated GitLab, self-managed GitLab
and Azure Repos still need live testing. Automated tests cover simulated
API responses, credential handling and local Git worktrees.

Run `rvim --update` from any directory, then restart ReviewVim.
Use `rvim --version` to verify the installed version.

## v0.1.0

The first release of ReviewVim brings live code review to Neovim on macOS.

- Follow saved changes in a local checkout and browse the whole project, even when the working tree is clean.
- Preview files from the Explorer, switch between inline and side-by-side diffs, and trace references without losing your place.
- See recent activity since the last commit. Partial commits keep the remaining local edits in view.
- Open GitHub pull requests, GitLab merge requests, and Azure Repos pull requests in separate worktrees.

GitLab and Azure Repos support is experimental. Tests use simulated provider
responses and local Git repositories. Live account testing is still pending.
