# ReviewVim guide

[Quick install](../README.md#install) · [Keyboard shortcuts](#lazyvim-profile-and-keyboard) · [Updating](#update-reviewvim)

ReviewVim is a standalone terminal app for reviewing code on macOS and Linux.
Run `rvim .` inside a Git checkout to browse the project and follow saved
changes. The editor shows removed lines above their replacements. The
`review` command works the same way as `rvim`.

![ReviewVim showing an inline diff in money.ts alongside the Explorer, Recent activity, and Blast Radius panels](screenshots/dashboard.png)

**Local reviews watch saved changes by default.** Remote reviews use isolated worktrees.
Read about the [architecture and roadmap](architecture.md).
New to Lua or Neovim distributions? Start with [the guided code tour](tour.md)
or open [the interactive project map](map/index.html) from your local clone in a browser.

## Install

Follow the [macOS or Linux instructions](../README.md#install).
The installer sets up LazyVim and the review plugins for you. Updates and
remote reviews use Python 3.9+. GitHub reviews also need GitHub CLI
(`gh auth login`).

To try the demo, run these commands from your ReviewVim clone.

```sh
make demo
rvim --demo --trust
```

Put `~/.local/bin` before `/usr/bin` in `PATH`. Check with `type -a rvim nvim`.
macOS also ships a restricted Vim called `/usr/bin/rvim`, still available by
absolute path. The installer uses symlinks to this checkout and refuses to
replace existing commands. It creates profile directories as needed and
offers to [import Neovim settings](#import-neovim-settings) on a fresh install.
Lua changes take effect on restart.

### Update ReviewVim

```sh
rvim --update      # or: review --update
```

Run this from any directory. It checks the **ReviewVim installation's**
`origin` for the highest stable `vX.Y.Z` tag, prepares that release's pinned
LazyVim, plugins and tools, then fast-forwards the installation. Restart `rvim`
afterward. It skips prereleases and untagged commits. A clone without an
`origin` or stable tags has no release to install yet.

Use a clean `main` checkout or a detached release. The updater stops for local
changes or diverged history. If installation fails, the previous checkout
and dependency bundle stay available. For development, run `make deps`
after changing dependency pins locally.

`rvim --setup` manages **your** plugins and language servers separately.
The updater does not edit your profile, its lockfile, or your regular Neovim
installation.

### A one-minute review

1. On `Price.vue`, put the cursor on `price` in `const total = price("12")`
   (`4Gfp`). Once diagnostics appear, `K` shows the numeric parameter.
2. Press `Space |` to split right, then `gd` to follow `price` to `src/money.ts`.
   Both panes show inline changes. Switch with `Ctrl-h` / `Ctrl-l`. In the
   right pane, `Ctrl-o` returns to the exact call site and `gr` finds references.
3. Close the extra pane with `Space wd`. Inspect `debugger` on line 5 with
   `Space cd`. `Space rt` checks the
   whole project. Expect TS2345 in `Price.vue` and TS2322 in `cart.ts`.
   Press Enter on a result to visit it, then `Ctrl-o` to go back.
4. Try `Space rb` to switch explorer tabs, `Tab` for the next change,
   `Space ri` to switch layouts and `Space rh`
   for the review guide. Quit with `Space qq` or `:qa`.

The fixture has two feature commits and a separate target-only commit. The
three changed files should **not** include `target.md`. The errors are deliberate.

## Import Neovim settings

On a fresh install in a terminal, `make install` looks for settings in
`~/.config/nvim`. Press `t` for files marked as themes, enter numbers like
`1,3` to pick individual files, or press Enter to skip. Already installed?
Run `rvim --import-config` to open the same picker.

This is a one-time copy into `~/.config/rvim`. Both paths respect
`XDG_CONFIG_HOME`. Existing files are skipped. Only choose files you trust.
ReviewVim loads them as editor code, and a theme file can also configure
other plugins. Run `rvim --setup` to install missing plugins, then restart.
Use `rvim --clean` to start with the defaults if something breaks.

```sh
rvim --import-config --list                 # preview without copying
rvim --import-config --theme                # copy detected theme files
rvim --import-config --files lua/config/options.lua lua/plugins/ui.lua
rvim --import-config --from ~/.config/nvim-work
```

The picker supports the Lua overrides below, `lua/plugins.lua`, LazyVim
extras in `lazyvim.json`, and color files in `colors/` and `after/colors/`.
It can convert a simple command like `vim.cmd.colorscheme("desert")` in
`init.lua` or `colorscheme desert` in `init.vim` into a LazyVim theme setting.
It skips startup files, plugin managers and lockfiles. Custom Lua modules,
dynamic themes and plugins declared only in startup files may need manual setup.

## Optional customization

ReviewVim starts with LazyVim and adds the review UI, read-only controls and Git
workflow. No personal config is required. To customize it, use your own
`~/.config/rvim/`. `nvim` continues to use `~/.config/nvim/`.

```text
~/.config/rvim/
├── lua/config/options.lua    # e.g. vim.opt.relativenumber = false
├── lua/config/keymaps.lua    # add or replace mappings
├── lua/config/autocmds.lua   # personal events and highlights
├── lua/plugins/*.lua         # lazy.nvim plugin specs and options
└── lazy-lock.json            # versions of personal plugins
```

LazyVim loads ReviewVim's defaults before your overrides. Edit your files
with `nvim`, then restart `rvim`. No second `init.lua` is needed.
`rvim --clean` skips your profile and installed extensions for one
review. Both config and data paths respect the XDG base directories. Compare
the [default demo](map/default.png) with [a custom profile](map/audit.png)
using the same Neovim executable.

For example, create `~/.config/rvim/lua/plugins/preferences.lua`:

```lua
return {
  { "LazyVim/LazyVim", opts = { colorscheme = "tokyonight-day" } },
  { "neovim/nvim-lspconfig", opts = { servers = { pyright = {} } } },
  -- Optional bundled Vue, TypeScript and ESLint integration:
  -- { import = "review.extras.web" },
}
```

Run **`rvim --setup`** to install missing plugins and open `:Lazy`.
For this example use `:MasonInstall pyright`, wait
for installation, then quit. `:Mason` lists other available tools. Setup is a
separate session outside the checkout. Personal plugins and Mason packages
live in `~/.local/share/rvim/{lazy,mason}/`. The distribution keeps its
locked dependencies in `~/.local/share/rvim/review/`.
Use `rvim --trust` in a project to enable configured language servers.

Opening a review does not install or update plugins. Your own Lua and plugins
run as editor code. ReviewVim ignores checkout-local `.lazy.lua` and
`.nvim.lua` files.

## Watch an agent work

Open a second terminal in **the same checkout or worktree the agent is editing**.
Run `rvim .` to follow saved changes against the current local `HEAD`.
The comparison includes staged and unstaged edits together, plus non-ignored
new files. Use `rvim --base HEAD` to override a configured comparison branch.
You can open the project before the agent starts.

- With no changes, **All files** opens with keyboard focus at any terminal
  width. Press `Enter` to open a file or folder, or `Space ff` to find a file.
- The first change opens beside the tree if the code pane is still unused.
  If you're reading a file, it stays open. Press `Tab` to visit the next
  change or `Space re` for the Changes tree.
- Saves to open files and local Git commit events trigger a refresh.
  ReviewVim also checks for changes about every 1.5 seconds to catch other
  files and missed events. Large repositories may take longer.
- A commit clears the edits it includes from Changes and the editor. A
  partial commit leaves the remaining edits visible against the new commit.
  ReviewVim also follows local branch switches. Recent Activity starts
  fresh on each commit, even during a branch comparison.
- To include committed work on your branch, run `rvim --base origin/main`
  or choose another target. Changes then follows the merge base with that
  target and keeps branch commits in view.
- Watch includes non-ignored untracked files. Use `--live` for tracked files
  only, or `--snapshot` to exclude local edits and freeze the review.
  Unsaved editor changes and activity in other worktrees are invisible here.

## Open a GitHub PR or branch

```sh
rvim 'https://github.com/owner/repo/pull/123'
review 'owner/repo#123'
rvim 'https://github.com/owner/repo/tree/feature/cart'
rvim 'https://github.com/owner/repo/tree/feature/cart' --base release

# In a repository with a github.com origin:
rvim 123                         # also: rvim --pr 123
rvim --branch feature/cart
```

- PRs use the head and **actual target** reported by GitHub, including PRs
  from forks. `Space rh` shows the repository, PR number, branches and commit range.
- Branch links look for an open PR in the repository and, for a fork, its
  parent. If none exists, the target is the repository default branch. When
  several PRs match, use a PR link or `--base`. For a branch link `--base`
  names a branch in the linked repository; for a PR it uses the base repository.
- The launcher uses `gh` for lookup and Git credentials. The first fetch downloads
  the history of both tips into `~/.cache/review.nvim/github/`. Each review
  gets a detached checkout under `~/Worktrees/review-*`. Reopening rechecks
  GitHub and reuses a clean checkout of the same revision. A new head or local
  edits get a separate directory. Your original checkout stays on its branch.
- No project installation runs automatically.
  `--trust` enables tools for this invocation; project-local ESLint, type
  checkers and generated types still require a prepared checkout.

## Open a GitLab merge request or Azure DevOps pull request

**Experimental.** We opened a public GitLab.com merge request anonymously
and verified that ReviewVim displayed its diff. Authenticated GitLab,
self-managed GitLab and Azure DevOps still need live testing. Automated
tests use simulated API responses and local Git repositories.

```sh
rvim 'https://gitlab.com/group/subgroup/project/-/merge_requests/42'
rvim 'group/subgroup/project!42'
rvim 'https://gitlab.com/group/project/-/tree/feature/cart'
rvim 'https://dev.azure.com/org/My%20Project/_git/app/pullrequest/42'
rvim 'https://dev.azure.com/org/My%20Project/_git/app?version=GBfeature%2Fcart'

# In a checkout with a supported HTTPS or SSH origin
rvim 42                     # also --mr 42 or --pr 42
rvim --branch feature/cart
rvim --branch feature/cart --base release
```

**GitLab** uses the [merge requests API](https://docs.gitlab.com/api/merge_requests/)
and the target project's [merge request head ref](https://docs.gitlab.com/user/project/merge_requests/merge_request_troubleshooting/).
Public projects can work anonymously. For private projects, set
`GITLAB_TOKEN` to a [personal access token](https://docs.gitlab.com/user/profile/personal_access_tokens/)
with `read_api` and `read_repository` access.
For self-managed GitLab, set `REVIEW_GITLAB_HOST` to the trusted HTTPS
hostname (optionally with port) instead of `gitlab.com`. Use a token for that host.

**Azure Repos** uses the [Azure DevOps Services Git API](https://learn.microsoft.com/en-us/rest/api/azure/devops/git/pull-requests/get-pull-request?view=azure-devops-rest-7.1).
Sign in with [Azure CLI](https://learn.microsoft.com/en-us/azure/devops/repos/git/auth-overview?view=azure-devops)
using `az login`, or set `AZURE_DEVOPS_EXT_PAT` to a personal access token
with Code (Read) access. The token takes precedence. Older `org.visualstudio.com` links
are translated to `dev.azure.com`. Azure DevOps Server installations are outside this adapter's scope.

Both adapters look for an open request from the exact source branch and
repository, then fall back to the default branch. Use a specific request URL
for ambiguous matches. `--base` on a branch skips discovery. On a request
it overrides the target in the destination repository. Historical reviews
require the referenced commits to remain fetchable.

The launcher keeps Git caches under `~/.cache/review.nvim/{github,gitlab,azure}/`
and detached worktrees under `~/Worktrees/`. It passes credentials to the
provider only during lookup and fetch. The launcher removes `GITLAB_TOKEN`
and `AZURE_DEVOPS_EXT_PAT` from the editor environment. Remote sessions
do not poll the provider. Reopen the URL to retrieve a newer revision.

## Review your local branch

Run from any directory inside the checkout:

```sh
rvim .                            # read-only review; no project tools
rvim --trust --base origin/main   # enable configured LSP, lint and checks
rvim --snapshot                   # pin the comparison to Git commits
review --live --trust             # watch only tracked edits
rvim --side-by-side               # opt into two code panes for this session
```

`--base REF` wins over `branch.<name>.reviewBase` and `review.base`.
For example, `git config --local review.base origin/develop` sets a per-repo
default. Without an explicit or configured base, local watch mode follows
`HEAD`. You can browse before the first commit and watching starts automatically
once that commit exists. For `--snapshot`, the default target is `origin/HEAD`,
then the first available `origin/main`, `main`, `origin/master`, `master` or `HEAD`.
Without a remote source, `rvim` uses local refs and the current checkout.
To refresh remote-tracking refs first, run `git fetch origin`.
To keep a specific starting point while watching edits, pass its commit SHA
with `--base`.

| Local mode | Proposed code | Behavior |
| --- | --- | --- |
| Default / `--watch` | Working tree | Follow tracked and non-ignored new files, even when starting with local edits. |
| `--live` | Working tree | Watch tracked files only. |
| `--snapshot` | HEAD snapshot | Pin both commits. `Space rs` switches to the potentially different local file. |

The full tree and change list show the review range. A symlink change displays
its target text. File mode and final-newline changes are labeled in the inline
view and the proposed pane of side-by-side mode. Revision buffers have no
language server. Remote sessions open the isolated checkout by default and
accept the same explicit mode flags.

### Review mode and dependencies

- Source and diff buffers reject in-memory edits and Neovim writes are disabled.
  Select, yank and follow symbols normally. Search prompts and terminal input
  are available. `--edit` has been retired.
- Read-only mode is enforced in the editor. The integrated terminal, plugins
  and external tools use your normal permissions and network access.
- `--trust` is per invocation. It enables configured language servers, linters
  and on-demand project checks. These tools can execute project dependencies
  and config.
- Use an already prepared checkout. ReviewVim never installs packages or
  runs lifecycle scripts in your project. For accurate Vue/Nuxt results,
  install project dependencies and generate any required `.nuxt` types
  through your normal trusted setup before opening the review.
- ESLint and `vue-tsc` (or `tsc`) are resolved from the repository root's
  `node_modules/.bin`. The compiler runs `--noEmit --pretty false` against
  files **on disk**, even in snapshot mode. The diagnostic picker covers
  open buffers; the type check covers the root TS project. Incremental build
  info goes into a temporary file owned by the Neovim session.

## LazyVim profile and keyboard

The default profile uses LazyVim's Tokyo Night theme, Bufferline, Lualine,
Flash, Noice and Snacks. A Nerd Font is recommended. [Compare the same split in personal LazyVim
and a customized ReviewVim profile](map/comparison.png).
Tree-sitter covers Vue, JS/TS, JSX/TSX, HTML, CSS, SCSS, JSON, YAML, TOML,
PHP, Blade and Java. The demo loads `review.extras.web` automatically. Import
it in your own profile to use the same Vue and JS/TS tools in real projects.
Open working files watch for external changes, including atomic replacements.
Use `--snapshot` for a frozen review. Your `~/.config/nvim` is never
loaded. Editing, formatting, staging and session restoration are disabled.

Leader is Space. Pause after it for which-key. Inline review uses regular
Neovim windows. Splits, alternate buffers, the jump list, pickers, and
quickfix work in place. Open a changed working file through any of them
and its diff follows it. Unchanged files open normally, still read-only.

The statusline shows `REVIEW` in normal mode, the source branch or detached
commit → base, the file and the project. Linked checkouts show `WT: <directory>`
and keep the project name when space allows. Click the project or worktree
label or press `Space rh` to see the full paths, refs, commits and trust state.
For local edits, `main (local) → HEAD` compares the working files to the
current commit. With `--base main` on that branch, the label reads
`main (local) → main`.

ReviewVim opens the Explorer and editor above Recent Activity and Blast Radius
by default, even in a small terminal. Explorer and Recent Activity share
the left 30% of the terminal, up to 36 columns. The editor and Blast Radius use
the rest. Press `Space rd` to toggle the bottom row and automatic previews
together. To start compact every time, set `vim.g.review_dashboard = false`
in `~/.config/rvim/lua/config/options.lua`.

The integrated shell (`Ctrl-/` or `Space ft`) opens in a bottom split.
Closing it restores the review panes to their previous heights.

- **Explorer** — highlight a file in All files or Changes to
  preview it in the editor. Focus stays in the tree. Press `Enter` to keep
  the file in your buffer list and move into it. Use `Enter` directly for
  large or binary working files that automatic previews skip.
- **Recent Activity** (bottom left) shows up to 100 local changes since
  the latest commit, newest first. After a commit, the next watch scan
  starts a fresh list with any remaining uncommitted edits. A `~` marks
  an estimated time, such as a deletion first noticed on reopen. Press `Space ra` to focus
  the panel or open it as a floating list in compact mode. `Enter` opens the
  current file or diff.
- **Blast Radius** (bottom right) stays empty for files outside the active diff.
  For a file in Changes, it searches the whole project, including unchanged
  files, for the filename or module name. It groups these approximate
  matches into references and tests. Imports appear immediately
  while Git searches for references. Press `Enter` on a reference or test
  match to preview it in a floating window. Your file and Blast Radius list stay
  in place. Press `Esc` or `q` to return to the same row, or `Enter` again
  to open the preview in the editor at the cursor. Use `Ctrl-o` to return
  to the original file after opening it. Imports jump directly to their
  declaration in the current file.
  In default watch mode, revisiting a file reuses recent results until the
  watcher detects a change.
- **Blast Radius for a symbol** (`Space rp`) looks up the symbol under the cursor in
  a changed file. In trusted working files an attached language server can show definitions,
  references, test uses and direct outgoing calls. Without reference support
  it falls back to whole-word matches. Both views search the pinned
  commit for revision buffers and the checkout for working files. Both skip
  `.md` files regardless of capitalization.

Move through results with `j` and `k`, press `Enter` to select, or use `q`
or `Esc` to leave the panel. Use `Ctrl-o` to return after a jump.

Watch mode saves up to 100 local events per worktree, source branch, base
and watch setting in `~/.local/state/rvim/activity/` (under `XDG_STATE_HOME`
if set). Records contain paths and change metadata only. No background
process runs after you quit. Reopening the same commit restores the feed.
Multiple saves between scans or while closed can appear as one edit.
Snapshots and remote reviews without watch mode show only the latest
commit’s files within the review.

The default sidebar is **Snacks Explorer**.
It shows the whole checkout, including untouched files. When there are changes,
the first changed file opens in the code pane. Press `Space e` to toggle the tree.
Changed files have colored names, status letters and line counts when space
permits. Folder colors point to changes inside collapsed directories.
Both trees use the active theme's Git colors. Local Git status takes priority
over the review range.

Click **All files** or **Changes (N)** at the top of the explorer. Press `t`
with the tree focused, or `Space rb` from the code pane, to switch back and
forth. The Changes tab uses CodeDiff's tree and includes deleted files in red.
Switching tabs keeps the active code file, split sizes and keyboard focus.

| Keys | Action |
| --- | --- |
| `Space rh` / `g?` | Review guide, full paths and session details |
| `Space rd` | Toggle bottom panels and automatic Explorer previews |
| `Space ra` | Focus or open Recent Activity |
| `Space rp` | Show Blast Radius for the symbol under the cursor |
| `Space ?` / `Space sk` | Buffer-local which-key / search all keymaps |
| `Space e` / `Space fe` | Toggle the full project tree |
| `t` in the tree / `Space rb` anywhere in normal mode | Switch between All files and Changes |
| `Space re` | Open and focus the Changes tab |
| `Enter`, `l`, `o` / `Ctrl-v`, `Ctrl-s` | In either tree, open in the last active code pane / split right or below |
| `/` / `M` | In the project tree, filter files / maximize explorer |
| `Space -` / `Space \|` / `Space wd` | Split below / right / close the current window |
| `Ctrl-h/j/k/l` / `Ctrl-w p` / `Space wm` | Focus adjacent / previous window / toggle zoom |
| `Ctrl-o` | Go back after a jump, including a definition or picker result |
| `Tab` / `Shift-Tab` · `[F` / `]F` | Next / previous · first / last changed file in review |
| `H` / `L` or `[b` / `]b` | Previous / next open buffer in the active pane |
| `Space bb` / `Space bj` / `Space bp` | Alternate buffer / pick by letter / pin |
| `Space bd` / `Space bD` / `Space bo` | Delete buffer preserving splits / delete buffer and window / delete other buffers |
| `[f` / `]f` · `[a` / `]a` | Previous / next function · parameter |
| `[c` / `]c` | Previous / next hunk in a diff, class in regular source |
| `[h` / `]h` · `[H` / `]H` | Previous / next · first / last hunk. Review uses cumulative changes; regular source uses Gitsigns |
| `Space ri` or `g Ctrl-x` · `Space rc` | Toggle inline ↔ side by side · collapse unchanged context |
| `Space rs` | Hide/show inline changes in this pane. On a snapshot, switch between HEAD and the working file |
| `K` · `gd` · `gr` · `gI` · `gy` | Hover · definition · references · implementation · type definition |
| `Space ss` / `Space sS` | Document / workspace symbols |
| `Space ff` / `Space /` | Files / ripgrep search |
| `Space Space` / `Space ,` / `Space sg` | Find files / buffers / grep |
| `Space sw` / `Space sb` / `Space sB` | Grep word or selection / current buffer lines / grep open buffers |
| `Space fg` / `Space fr` / `Space sR` | Git files / recent files / resume last picker |
| `s` / `S` | Flash jump / syntax selection |
| `Ctrl-Space` / `Backspace` | Expand / shrink syntax selection |
| `vif` / `yif` · `vih` / `yih` | Select / yank a function body · select / yank a hunk |
| `Space fy` / `Space fY` | `:CopyRelFilePath` / `:CopyAbsFilePath` (host path) |
| `Space gd` | Git hunk picker for the review range in review, local changes in source |
| `Space gh` / `Space gH` | Current file / repository history. Enter copies the commit ID |
| `Space gb` / `Space gs` / `Space gg` | Line history / Git status / repository status picker |
| `Space ghb` / `Space ghp` / `Space ghd` | Blame line / preview hunk / compare against the index in source |
| `Space uw` / `Space uL` / `Space ud` | Toggle line wrap / relative numbers / diagnostics |
| `Space xx` / `Space xX` · `Space sd` / `Space sD` | All / buffer diagnostics in Trouble · same in Snacks |
| `Space cd` · `[d` / `]d` · `[q` / `]q` | Diagnostic details · previous / next diagnostic · Trouble or quickfix item |
| `[e` / `]e` · `[w` / `]w` | Previous / next error · previous / next warning |
| `Space rl` / `Space rt` / `Space rq` | Lint file / type-check project / reopen results (`review.extras.web` with `--trust`) |
| `Ctrl-/` / `Space ft` | Focus terminal / toggle terminal at project root |
| `Esc` / `Space qq` | Dismiss preview and clear search / quit |

Normal yanks and the path commands also send a copy to the host terminal
using OSC 52. Clipboard support depends on the terminal settings.
Customize bindings in `~/.config/rvim/lua/config/keymaps.lua`.

<details>
<summary>One more shortcut for watching an agent work</summary>

Press `Space rm` to toggle **Code Rain**. Background streams use your
Neovim theme. Recent files glow brighter, frequently changed files move
faster, and larger patches leave wider trails. Foreground text decodes
in place, stays still for reading, then dissolves back into the rain.

While **idle**, Code Rain cycles through Source, Connections, History
and Hotspots. Use `[` and `]` to browse. Connections shows whole-word
matches for a symbol in other files, excluding Markdown. Test counts
are matching test files. Hotspots samples up to 60 recent non-merge
commits. Historical patches show the commit ID, author and age.

**Live** saves take over the foreground for 15 seconds after the latest
observed edit. New hunks occupy separate spots while space allows.
Another save at the same file and line updates that spot. When the screen
fills, the oldest hunk gives way to the newest. A ripple marks a change
to HEAD. Any process saving a file can trigger the animation.
Rapid saves can appear together, large edits
are abbreviated, and binary files and files over 128 KiB are skipped.
Snapshot reviews stay on the selected revision and its history.

- `Space` pauses or resumes. `Tab` selects a visible file.
- `Enter` opens a read-only preview. `Esc` returns to the frozen frame.
- `Esc` resumes paused rain or exits running rain. `q` exits the canvas.

</details>

## Development

```sh
make deps          # install or refresh locked native dependencies
make test          # create a temporary fixture and run headless Neovim
make demo          # create .demo once for the interactive walkthrough
bin/rvim --demo --trust
```

`make test` exercises all three remote adapters with simulated API responses and
real local Git worktrees, tests release updates against a temporary Git
remote, then installs locked fixture dependencies with
npm scripts disabled. The editor tests use temporary XDG directories and verify
the merge base and file list, Tree-sitter's TypeScript injection, LSP hover,
references and definition, exact cursor restoration, ESLint, quickfix jumps,
split sizes and focus, Explorer previews, live Blast Radius results, buffer deletion, read-only
enforcement, both layouts, invalid/empty bases, dirty checkouts, mode and newline changes, symlinks, and watch updates.
They exercise both stock LazyVim and a separate profile with a theme, plugin,
keymap and language tools, including a restricted run with that same profile.
For an interactive smoke test, use the walkthrough above and resize the
terminal. `make demo` refuses to overwrite `.demo`; move it first to keep edits.

To uninstall, remove the `rvim` and `review` symlinks **if they point at this
checkout**, then remove the generated `~/.local/share/rvim/review/` directory.
The demo stays in the project directory. Your profile and personal tools remain
in `~/.config/rvim` and `~/.local/share/rvim`. Remote worktrees and caches persist; remove finished clean
worktrees with `git --git-dir="$HOME/.cache/review.nvim/github/<owner>/<repo>/.git" worktree remove "$HOME/Worktrees/<review-directory>"`
before removing their shared Git metadata.
