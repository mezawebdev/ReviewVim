# ReviewVim

Open a local branch, GitHub branch link or pull request as a read-only audit workspace.
`rvim` runs your native Neovim with a separate LazyVim profile,
with a full project tree and a cumulative inline diff. On clean checkouts you
review the real file, with removed lines displayed above their replacements.
`review` is the same launcher. Use `nvim` for editing with your existing
configuration, plugins, cache and state.

![Default ReviewVim demo with a full file tree, highlighted changes, Vue inline diff and TypeScript diagnostic](docs/map/default.png)

**Available now:** local Git reviews and GitHub PRs in isolated worktrees.
Azure lookup, review progress and agent feedback are on the [roadmap](docs/architecture.md).
New to Lua or Neovim distributions? Start with [the guided code tour](docs/tour.md)
or open [the interactive project map](docs/map/index.html) in a browser.

## Install on macOS

Use Neovim 0.12+, Git, Node.js with npm, ripgrep, fd and the Xcode Command
Line Tools (Make and a C compiler). Updates and GitHub reviews need Python 3.
GitHub reviews also need GitHub CLI (`gh auth login`). Apple Silicon and Intel
Macs are supported.

```sh
make install       # install pinned dependencies and link ~/.local/bin/{rvim,review}
make demo          # once: create a separate, ignored Git repository in .demo
rvim --demo --trust
```

Put `~/.local/bin` before `/usr/bin` in `PATH`. Check with `type -a rvim nvim`.
macOS also ships a restricted Vim called `/usr/bin/rvim`, still available by
absolute path. The installer uses symlinks to this checkout and refuses to
replace existing commands. It creates empty profile directories as needed and
preserves existing settings. Lua changes take effect on restart.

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

## Your own LazyVim profile

ReviewVim starts with LazyVim and adds the review UI, audit controls and Git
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
the [default demo](docs/map/default.png) with [a custom profile](docs/map/audit.png)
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

## Review your local branch

Run from any directory inside the checkout:

```sh
rvim .                            # read-only review; no project tools
rvim --trust --base origin/main   # enable configured LSP, lint and checks
rvim --snapshot                   # pin the comparison to Git commits
review --live --trust             # include tracked edits
rvim --side-by-side               # opt into two code panes for this session
```

`--base REF` wins over `branch.<name>.reviewBase`, `review.base`, `origin/HEAD`,
then the first existing `origin/main`, `main`, `origin/master` or `master`.
For example, `git config --local review.base origin/develop` sets a per-repo
default. Without a GitHub source, `rvim` uses local refs and the current checkout.
To refresh remote-tracking refs first, run `git fetch origin`.
The base is the **target** of the comparison, not the feature branch.

| At launch | Proposed code | Meaning |
| --- | --- | --- |
| Clean | Working file | Merge base → current checkout. Language tools available with `--trust`. |
| Tracked edits present | HEAD snapshot | Exact committed changes. `Space rs` opens the potentially different local file. |
| `--live` | Working file | Includes staged and unstaged changes reflected on disk. |
| `--snapshot` | HEAD snapshot | Review fixed revisions even if someone else changes the checkout. |

Untracked files are excluded from the review list. Inline mode starts with
one code pane. Original lines are drawn as virtual rows on each changed buffer.
No language server attaches to revision buffers. The live file is **not frozen**
after startup. Reopen after a new commit to recompute the range.

### Audit mode and dependencies

- Source and diff buffers reject in-memory edits and Neovim writes are disabled.
  Select, yank and follow symbols normally. Search prompts and terminal input
  are available. `--edit` has been retired.
- Read-only mode is enforced in the editor. The integrated terminal, plugins
  and external tools use your normal macOS permissions and network access.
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
Flash, Noice and Snacks. A Nerd Font is recommended. `Space rh` shows the
range, revision and trust state. [Compare the same split in personal LazyVim
and a customized ReviewVim profile](docs/map/comparison.png).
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

The default sidebar is **Snacks Explorer**.
It shows the whole checkout, including untouched files, with the first changed
file open in the code pane. Under 110 columns, press `Space e` to show it.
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
| `Space rh` / `g?` | Review guide and session details |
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

## Development

```sh
make deps          # install or refresh locked native dependencies
make test          # create a temporary fixture and run headless Neovim
bin/rvim --demo --trust
```

`make test` exercises the GitHub adapter with simulated API responses and
real local Git worktrees, tests release updates against a temporary Git
remote, then installs locked fixture dependencies with
npm scripts disabled. The editor tests use temporary XDG directories and verify
the merge base and file list, Tree-sitter's TypeScript injection, LSP hover,
references and definition, exact cursor restoration, ESLint, quickfix jumps,
split sizes and focus, picker and explorer targets, buffer deletion, read-only
enforcement, both layouts, invalid/empty bases, and dirty checkout behavior.
They exercise both stock LazyVim and a separate profile with a theme, plugin,
keymap and language tools, including a restricted run with that same profile.
For an interactive smoke test, use the walkthrough above and resize the
terminal. `make demo` refuses to overwrite `.demo`; move it first to keep edits.

To uninstall, remove the `rvim` and `review` symlinks **if they point at this
checkout**, then remove the generated `~/.local/share/rvim/review/` directory.
The demo stays in the project directory. Your profile and personal tools remain
in `~/.config/rvim` and `~/.local/share/rvim`. GitHub worktrees and caches persist; remove finished clean
worktrees with `git --git-dir="$HOME/.cache/review.nvim/github/<owner>/<repo>/.git" worktree remove "$HOME/Worktrees/<review-directory>"`
before removing their shared Git metadata.
