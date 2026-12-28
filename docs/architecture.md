# ReviewVim architecture

The unit of work is a change. A local review already has most of the inputs
of a remote PR: a checkout, a target, a source commit and a merge base.
The provider adapter resolves those inputs before handing off to the local editor.

```text
macOS or Linux terminal                   Native Neovim
PR / MR link → provider API + Git → worktree
                         │
rvim / review ── checkout + flags ───────► Neovim 0.12+ · NVIM_APPNAME=rvim
~/.config/rvim ── optional overrides ───► LazyVim → ReviewVim → user profile
                                                  │
nvim ── optional personal setup             resolve refs and merge base
                                                  │
                                         Git changes + file explorer
                                       ┌──────────┴─────────────────┐
                                  original blob             proposed file / HEAD
                                  Tree-sitter               Tree-sitter
                                                                  │ trusted files
                                                         configured LSP + linters
                                                                  │
                                                  active split / picker / quickfix
```

## Boundaries

| Path | Responsibility |
| --- | --- |
| `bin/rvim` | Parse local or remote inputs, change to the checkout root and launch native Neovim. |
| `libexec/resolve.py` | Dispatch URLs and origin-relative inputs, then pass checkout details to the launcher. |
| `libexec/github.py`, `libexec/providers.py` | Resolve GitHub, GitLab and Azure Repos branches and requests. |
| `libexec/remote.py` | Fetch pinned commits and prepare clean detached worktrees. |
| `libexec/update.py`, `libexec/site.sh` | Resolve stable distribution releases and select a dependency bundle for the installed code. |
| `libexec/import_config.py` | Detect Neovim overrides and copy selected files into the ReviewVim profile without executing them. |
| `libexec/install.sh`, `libexec/parsers.lua` | Install locked plugins, the native CodeDiff library, parsers and JS language tools. |
| `nvim/init.lua` | Editor entry point, Git safeguards and early read-only controls. |
| `nvim/lua/review/config/` | lazy.nvim bootstrap, review options, file monitoring and keymaps. |
| `nvim/lua/review/plugins/` | LazyVim overrides for review navigation, UI, read-only actions and tool gating. |
| `nvim/lua/review/extras/web.lua` | Optional Vue, TypeScript and ESLint plugin specs and check shortcuts. |
| `~/.config/rvim/` | User-owned LazyVim overrides, extra plugin specs and their lockfile. |
| `nvim/lua/review/audit.lua` | Disable writes and lock real and virtual code buffers without blocking prompts. |
| `nvim/lua/review/init.lua` | Resolve session settings and index the comparison by path. |
| `nvim/lua/review/diff.lua` | Apply inline decorations to opened files, handle snapshot buffers and optional paired diffs. |
| `nvim/lua/review/explorer.lua` | Full project explorer, optional changes-only tree and routing to the last active code pane. |
| `nvim/lua/review/decorations.lua` | Shared status colors for CodeDiff and Snacks, including review-range changes in a clean checkout. |
| `nvim/lua/review/git.lua` | Choose the review mode, resolve live comparisons and pin snapshot commits. |
| `nvim/lua/review/changes.lua` | Read paths, modes and counts from Git and schedule local refreshes. |
| `nvim/lua/review/activity.lua` | Track up to 100 local changes since the latest commit and reset when HEAD moves. |
| `nvim/lua/review/history.lua` | Read the latest pinned commit and atomically store per-worktree event metadata under Neovim’s state directory. |
| `nvim/lua/review/impact.lua` | Group project references and outgoing calls or search the displayed revision with Git. |
| `nvim/lua/review/reference.lua` | Preview a file reference in a temporary read-only window at the matching line. |
| `nvim/lua/review/dashboard.lua` | Manage per-tab bottom splits, Explorer previews and Blast Radius updates. |
| `nvim/lua/review/rain.lua`, `rain_feed.lua` | Animate project text, compare successive saves in memory and handle pause, selection and preview while Code Rain is open. |
| `nvim/lua/review/rain_cards.lua` | Position stationary discoveries and live hunks, animate their text and dim nearby background streams. |
| `nvim/lua/review/rain_insights.lua` | Sample source, whole-word matches, historical patches and commit co-occurrence with bounded asynchronous Git reads. |
| `nvim/lua/review/panel.lua` | Shared navigation and selection in floating and pinned review windows. |
| `nvim/lua/review/tools.lua` | Web preset's server settings, working-file lint and asynchronous type checks. |
| `nvim/lua/review/ui.lua`, `keys.lua` | Pane labels, status, review guide and configurable keys. |
| `nvim/lua/review/navigation.lua`, `pickers.lua` | Route motions and picker results to review panes or real source buffers. |
| `tests/` | Synthetic divergent Git history and integration checks against the actual plugins. |

Lua owns the editor and asynchronous work via `vim.system`. Python handles
remote inputs and explicit release updates. Node runs the web preset's language tools.

### Distribution and profile

The launcher sets `NVIM_APPNAME=rvim` for the child process. On Linux, the
installer adds a private Neovim build if the system lacks Neovim 0.12+.
The launcher runs `nvim -u <distribution>/nvim/init.lua`. The shared
`review.*` modules load directly from that installation. Neovim's
`stdpath("config")` belongs to the reviewer and may be empty. Plain `nvim`
continues to load `~/.config/nvim`.

1. lazy.nvim imports `lazyvim.plugins`, then `review.plugins`, then the user's
   `plugins` namespace. `--demo` also imports `review.extras.web` before any
   user specs. Normal reviews choose servers through the profile.
2. LazyVim emits `LazyVimOptionsDefaults`, `LazyVimAutocmdsDefaults` and
   `LazyVimKeymapsDefaults` after loading its own defaults. ReviewVim adds
   its settings there; LazyVim then loads the user's `lua/config/*.lua`.
3. Without `--trust`, the final plugin specs disable nvim-lspconfig and
   nvim-lint even if a profile enables them. Project `.lazy.lua`, `.nvim.lua`,
   modelines and Lua module lookup in the current directory are disabled.
   Personal Lua and plugins are trusted editor code.

`make deps` installs the distribution under `~/.local/share/rvim/review/`.
lazy.nvim treats the pinned plugins there as local dependencies. Personal
plugins and Mason tools live alongside that directory in `lazy/` and `mason/`.
`rvim --setup` manages them outside the checkout. Opening a review never
installs missing plugins. `rvim --clean` points the config and data lookups
at a temporary directory while keeping the pinned distribution available.

Read-only mode applies inside Neovim. Code buffers use `readonly` and
`nomodifiable`; `nowrite` blocks editor saves. The terminal, plugins and
trusted tools have ordinary filesystem and network access. Watchers
reload files changed by other processes. Use snapshots for a fixed revision.

### Release updates

`rvim --update` runs outside Neovim. The trusted release source is `origin`
in the clone containing the launcher. The updater ignores the calling
checkout and clears inherited Git directory and index overrides. It takes a
lock in the distribution's Git directory and selects the highest numeric
`vMAJOR.MINOR.PATCH` tag advertised by `origin`. Publishing that tag is the
release step: run `make test` before tagging. A push to `main` alone is not a
release.

The updater fetches that tag without forcing it, checks its object ID and
resolves annotated and lightweight tags to commits. It requires a clean
checkout and a fast-forward. A temporary Git archive supplies the candidate
installer, so changes to dependency pins are prepared before updating the
checkout. `site.sh` hashes the architecture, install scripts, parser list
and lockfiles to select a directory under `~/.local/share/rvim/review/`.
The installer writes `.ready` only after validating the parsers. Releases
with identical inputs reuse a bundle. A failed build leaves the old bundle
selected and can be retried. The updater rechecks the branch, commit and
working tree before the final fast-forward. It never stashes or resets.

### Remote handoff

`resolve.py` accepts a request link, branch link or origin-relative number or
branch. Adapters return the two commit IDs, branch labels and credential-free
HTTPS fetch URLs. The GitLab and Azure Repos adapters are experimental.
GitLab uses the target project's merge request ref for open
requests. Azure Repos resolves active branch tips by exact ref name and can
fetch the source repository separately for forks. Credentials for these two
adapters are supplied through process-local Git configuration during fetch.
The cache stores verified commits under `refs/review/` and protects edited
worktrees from reuse. See the [provider examples](guide.md#open-a-gitlab-merge-request-or-azure-devops-pull-request).

#### GitHub

The adapter parses GitHub.com links, `owner/repo#number` or a number relative to
the checkout's `origin`. A branch looks for an open PR by exact head
repository and ref, including the parent of a fork. Missing PRs fall back to
the linked repository's default branch. Ambiguous matches require a PR or
explicit target. `gh api` resolves the target and source commits; the host
fetches missing objects over HTTPS using `gh auth git-credential` for that
Git invocation only. Git configuration in the cache stores no token.

The bare cache at `~/.cache/review.nvim/github/<owner>/<repo>/.git` owns
detached worktrees under `~/Worktrees/`. The Git commands disable checkout
hooks, global/system config and submodule recursion. Only a registered,
clean, detached worktree at the same commit can be reused. The editor checks
the expected head again, then uses the same merge-base and review path as a
local review. Neovim uses the checkout's real paths and Git metadata directly.

## Why this diff

Local watch mode compares the working tree with the current `HEAD` by default.
For branch reviews, `git merge-base <target SHA> <source SHA>` gives the
original revision, excluding target-only work. The Git adapter compares that
SHA with either the working tree or a second pinned commit. Only the
working file has a real proposed-side URI for language servers. `--snapshot`
selects the pinned source even when files on disk change. Remote reviews
start with an isolated checkout.

A single NUL-delimited Git diff supplies raw paths, modes, rename pairs and
line counts. Blob reads retain final-newline information. Symlinks use
virtual buffers with the target text. Saves to open files and changes to
the worktree's HEAD, index or reflog trigger a fresh scan. A 1.5-second
poll catches other edits and missed events. Scans never overlap.
`--live` skips the non-ignored untracked file scan. The editor
applies the range and its file list together, invalidating cached base
blobs even if a partial commit leaves the working file and line counts intact.

Recent Activity checks HEAD on every watch scan, even if the review diff
hasn't changed. If HEAD differs from the review ancestor, a separate raw
diff identifies local edits. A new HEAD resets the feed and its fingerprints
before recording any remaining edits. Watch sessions restore a bounded
MessagePack file keyed by checkout, branch, base and untracked-file setting
only when its saved HEAD still matches. Events without a surviving file
timestamp use detection time, marked as approximate after a gap. Sessions
without a watcher show only the pinned tip's changes within the review.

The dashboard keeps the two bottom splits in a separate row. Both explorers
preview the latest selection on the next event loop turn.
New previews stay unlisted and are wiped when replaced. Entering the editor
keeps the buffer. Blast Radius only runs for files in the review diff. Its search
still includes unchanged callers. The panel starts its Git search before loading the
preview, shows imports as soon as the buffer is ready, and discards late
results when the user changes files. Each panel reuses
up to 16 recent results for pinned revisions and fully watched working trees.
Watch updates clear the cache and refresh both panels even when a reference
changes outside the active file.

Selecting a reference or test match opens a floating scratch buffer using
the same working tree or pinned revision as the search. The editor keeps its
original buffer, and watch refreshes of the Blast Radius list wait until focus
leaves the list and its preview. Enter in the preview uses the normal review
jump so Ctrl-o returns to the original file.

Inline review uses the Git, tree, diff and rendering modules from the pinned
CodeDiff version directly. Its full session API would own a single pair of
windows and reclaim the layout when changing files. Instead, each changed
buffer receives its own extmarks, including virtual rows for deleted lines.
Navigation and diagnostics use the proposed file's real line numbers.
Asynchronous Git reads are checked against the current buffer before painting.
The window-scoped namespace API is specific to the pinned Neovim version;
`Space rs` hides decorations independently in one split. Only `Space ri` or
`--side-by-side` requests a native diff pair with a read-only original buffer.

When the initial comparison is empty, the project tree takes focus even
in narrow terminals. Watch mode opens the first change in the original
landing pane only while that pane is unused. Before the first commit,
the tree opens for browsing and the watcher waits for HEAD to exist.

`Tab` changes files in the active pane; `H` and `L` cycle Bufferline.
There is no special source tab. Pickers and jumps use normal window selection
and `Ctrl-o` goes back. `Space e` and `Space fe` toggle the default Snacks
project tree. It combines filesystem entries with the review range, including
on clean PR worktrees. Selecting a changed path uses the review loader so a
snapshot opens the committed version. Both trees share a clickable winbar.
`Space rb` or `t` inside the tree switches between Snacks and the changes-only
CodeDiff tree, including deletions. `Space re` focuses Changes. Git
history confirmation copies an ID. Stage, restore and reset actions are
omitted from editor mappings.

[Diffview's documented PR workflow](https://github.com/sindrets/diffview.nvim/blob/main/USAGE.md#review-a-pr)
is `:DiffviewOpen origin/main...HEAD --imply-local`. It substitutes a working
file when a range endpoint matches HEAD, with the same dirty-tree caveat.
It fits the basic requirement, but its
upstream has been quiet since 2024. [CodeDiff](https://github.com/esmuellert/codediff.nvim#usage)
adds a supported session API, inline layout, compact context and line stats
in the explorer. The installer verifies the native library checksum for
v4.2.2. Its PR fetch mode alone would still show virtual revisions, so
the launcher prepares a separate worktree.

## Plugin decisions

Upstream repository and release review, December 2026. Activity below refers
to repository pushes, not guarantees of compatibility. Exact revisions
live in [`lazy-lock.json`](../nvim/lazy-lock.json), [`install.sh`](../libexec/install.sh) and the
[tools lockfile](../libexec/package-lock.json).

| Project | Observed activity | Decision |
| --- | --- | --- |
| [LazyVim](https://github.com/LazyVim/LazyVim) / [lazy.nvim](https://github.com/folke/lazy.nvim) | Dec / Jun 2026 | Import upstream LazyVim and extend its defaults through plugin specs and lifecycle hooks. |
| [CodeDiff](https://github.com/esmuellert/codediff.nvim) / [Diffview](https://github.com/sindrets/diffview.nvim) | Dec 2026 / Aug 2024 | CodeDiff with staging, restore and hunk mutation shortcuts disabled. |
| [Snacks](https://github.com/folke/snacks.nvim) / [Telescope](https://github.com/nvim-telescope/telescope.nvim) | Dec 2026 | Snacks covers pickers, notifications and terminal. A second picker duplicates the UI. |
| [which-key](https://github.com/folke/which-key.nvim), [mini.icons](https://github.com/nvim-mini/mini.icons) | Pinned and exercised on 0.12 | Key hints and file icons, including a web-devicons compatibility layer. |
| [Bufferline](https://github.com/akinsho/bufferline.nvim), [Lualine](https://github.com/nvim-lualine/lualine.nvim) | Locked | Keep original revisions unlisted and label snapshots. Use the selected colorscheme. |
| [Gitsigns](https://github.com/lewis6991/gitsigns.nvim) | Locked | Local Git signs, blame and read-only comparisons. Route Git status shortcuts to Snacks without staging or restore actions. |
| [Trouble](https://github.com/folke/trouble.nvim), [todo-comments](https://github.com/folke/todo-comments.nvim), [Noice](https://github.com/folke/noice.nvim) | Locked | Diagnostic lists, TODO navigation, message history and LSP documentation scrolling. |
| [Flash](https://github.com/folke/flash.nvim), [mini.ai](https://github.com/nvim-mini/mini.ai), [Tree-sitter text objects](https://github.com/nvim-treesitter/nvim-treesitter-textobjects) | Locked | Keep structural navigation, selection and yanking available in review mode. |
| [nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter) | Dec 2026 | Use the rewritten `main` API with Neovim 0.12 and CLI 0.27.3. Compile parsers during installation, preserve queries and injections. |
| [nvim-lspconfig](https://github.com/neovim/nvim-lspconfig) / [Mason](https://github.com/mason-org/mason.nvim) | Dec / Jun 2026 | LazyVim configures servers in trusted reviews. Mason installs additional tools during `--setup`. |
| [Vue Language Tools](https://github.com/vuejs/language-tools/wiki/Neovim) / [vtsls](https://github.com/yioneko/vtsls) | Dec 2026 | Vue 3.4.4 tooling uses hybrid mode; load the matching TS plugin into vtsls. The editor uses its bundled TS 5.9.3; project compiler versions can differ. |
| [nvim-lint](https://github.com/mfussenegger/nvim-lint) | Dec 2026 | Parse project ESLint JSON via stdin without a third persistent server. No auto-fix on save. |

## Next milestones

1. **Local review (implemented):** validate cumulative Git changes, real-buffer
   intelligence, safe source navigation and asynchronous checks in a fixture.
2. **Remote PRs:** GitHub, GitLab and Azure Repos share the worktree cache logic.
   Verify private GitLab and Azure Repos with live accounts and add dashboard entry. Gate
   dependency preparation, cache by lockfile and platform, then run validation.
3. **Review intelligence:** store reviewed revisions and content identities,
   invalidate affected hunks, expose full/since-last/commit ranges. Match
   diagnostics across baseline and proposed checkouts by tool, rule, path,
   normalized message and mapped code context, including unchanged files.
   Add discussion and vote actions behind the provider adapter.
4. **Agent feedback:** send selected source, path, range, SHA and instructions
   to a separate agent workspace. Notify on a new revision and offer a safe
   incremental review. Use Blast Radius matches to point reviewers to related files.
