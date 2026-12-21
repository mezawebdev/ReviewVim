# Review.nvim

Open a branch as a review workspace. `rvim` runs an isolated Neovim in Docker,
with a changed-file tree, a cumulative diff, and a real proposed-side buffer
on clean checkouts. `review` is the same launcher. `nvim` keeps its existing
configuration, plugins, cache and state.

**Phase 1: local Git reviews.** Azure lookup, automatic PR worktrees, review
progress and agent feedback are on the [roadmap](docs/architecture.md).
Open [the interactive project map](docs/map/index.html) in a browser.

## Install on macOS

Start Docker Desktop. You need Git, Make and a terminal; Neovim, Node and the
language servers are provided by the image. The build downloads dependencies.
The review session itself runs offline.

```sh
make install       # build review-nvim:local and link ~/.local/bin/{rvim,review}
make demo          # once: create a separate, ignored Git repository in .demo
rvim --demo --trust
```

Put `~/.local/bin` before `/usr/bin` in `PATH`. Check with `type -a rvim nvim`.
macOS also ships a restricted Vim called `/usr/bin/rvim`, still available by
absolute path. The installer uses symlinks to this checkout and refuses to
replace existing commands. After pulling changes run `make build`.

### A one-minute review

1. On `Price.vue`, put the cursor on `price` in `const total = price("12")`
   (`4Gfp`). Wait for `LSP 2` on wide screens. `K` shows the numeric parameter.
2. `gd` opens `src/money.ts`. `Space rs` returns to the review cursor. `gr`
   finds references, including `src/cart.ts`.
3. Inspect the `debugger` on line 5 with `Space cd`. `Space rt` checks the
   whole project. Expect TS2345 in `Price.vue` and TS2322 in `cart.ts`.
   Press Enter on a result to visit it, then `Space rs` to return.
4. Try `]f`, `Space ri` and `Space rh`. Quit with `Space qq` or `:qa`.

The fixture has two feature commits and a separate target-only commit. The
three changed files should **not** include `target.md`. The errors are deliberate.

## Review your own branch

Run from any directory inside the checkout:

```sh
rvim .                            # read-only review; no project tools
rvim --trust --base origin/main   # real buffers + LSP, ESLint, type checks
rvim --trust --edit               # also allow writes to this checkout
rvim --snapshot                   # pin both panes to Git commits
review --live --trust --inline    # include tracked edits, use one pane
```

`--base REF` wins over `branch.<name>.reviewBase`, `review.base`, `origin/HEAD`,
then the first existing `origin/main`, `main`, `origin/master` or `master`.
For example, `git config --local review.base origin/develop` sets a per-repo
default. No fetch or branch switch happens. Update remote refs yourself.

| At launch | Proposed pane | Meaning |
| --- | --- | --- |
| Clean | Working file | Merge base → current checkout. Language tools available with `--trust`. |
| Tracked edits present | HEAD snapshot | Exact committed changes. `Space rs` opens the potentially different local file. |
| `--live` | Working file | Includes staged and unstaged changes reflected on disk. |
| `--snapshot` | HEAD snapshot | Review fixed revisions even if someone else changes the checkout. |

Untracked files are excluded from the review list. Added/deleted files can
occupy a single pane. The old revision and committed snapshots are virtual
buffers: no language server attaches there. The live pane is **not frozen**
after startup. Reopen after a new commit to recompute the range.

### Trust and dependencies

- The launcher mounts the selected checkout at `/workspace`, read-only by
  default. Standard linked worktrees also mount their shared Git metadata
  read-only. The host home, personal Neovim directories, SSH agent and Docker
  socket are not forwarded. Sessions are disposable and can run concurrently.
- `--trust` is per invocation. It enables language servers, ESLint on file
  open/save and on-demand project checks. These tools can execute project
  dependencies and config. `--edit` additionally lets the editor, tools and
  terminal write to the checkout; the Git metadata mount stays read-only.
  The integrated shell is inside the container.
- Use an already prepared checkout. Review.nvim never installs packages or
  runs lifecycle scripts in your project. For accurate Vue/Nuxt results,
  install project dependencies and generate any required `.nuxt` types
  through your normal trusted setup before opening the review.
- ESLint and `vue-tsc` (or `tsc`) are resolved from the repository root's
  `node_modules/.bin`. The compiler runs `--noEmit --pretty false` against
  files **on disk**, even in snapshot mode. The diagnostic picker covers
  open buffers; the type check covers the root TS project. Save edits first.
  An incremental build configured to write cache files may need `--edit`.
- The container runs Linux. macOS-native modules, absolute host symlinks,
  custom monorepo scripts, nested package-only tooling and external config
  paths may need a dedicated Linux dependency setup. No automatic preparation
  or baseline comparison is included in this version.

## Keyboard

Leader is Space. Pause after it for which-key. The file tree starts hidden
under 110 columns. Edit [`keys.lua`](nvim/lua/review/keys.lua) and run
`make build` to change the defaults.

| Keys | Action |
| --- | --- |
| `Space rh` / `Space ?` / `g?` | Review guide / all mappings / CodeDiff help |
| `Space e` / `Space re` | Toggle / focus changed files; Enter selects |
| `[f` / `]f` · `[c` / `]c` | Previous / next file · previous / next hunk |
| `Space ri` / `Space rc` | Inline split toggle / collapse unchanged context |
| `Space rs` | Proposed file in source tab / return to review |
| `K` · `gd` · `gr` · `gI` · `gy` | Hover · definition · references · implementation · type definition |
| `Space ss` / `Space sS` | Document / workspace symbols |
| `Space ff` / `Space /` | Files / ripgrep search |
| `Space xx` / `Space cd` · `[d` / `]d` | Diagnostics / details · previous / next diagnostic |
| `Space rl` / `Space rt` / `Space rq` | Lint file / type-check project / reopen results |
| `Ctrl-\` / `jk` / `Space qq` | Toggle terminal / leave insert mode / quit with confirmation |

## Development

```sh
make build         # rebuild the image, reusing tool and parser layers
make test          # build, create a temporary fixture, run headless Neovim
bin/rvim --demo --trust
```

`make test` fetches locked fixture dependencies in a separate container with
npm scripts disabled. The editor tests run with networking off. They verify
the merge base and file list, Tree-sitter's TypeScript injection, LSP hover,
references and definition, exact cursor restoration, ESLint, quickfix jumps,
restricted and inline modes, invalid/empty bases, and dirty checkout behavior.
For an interactive smoke test, use the walkthrough above and resize the
terminal. `make demo` refuses to overwrite `.demo`; move it first to keep edits.

To uninstall, remove the `rvim` and `review` symlinks **if they point at this
checkout**, then `docker image rm review-nvim:local`. The demo stays in the
project directory.
