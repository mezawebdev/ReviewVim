# Review-first architecture

The unit of work is a change. A local review already has most of the inputs
of a remote PR: a checkout, a target, a source commit and a merge base.
The provider should eventually resolve those inputs, not own the UI.

```text
macOS shell                               Docker: disposable Linux environment
rvim / review ── checkout + flags ───────► Neovim 0.12.4 · NVIM_APPNAME=review
                                                  │
nvim ── personal LazyVim                    resolve refs and merge base
                                                  │
                                         CodeDiff changed-file explorer
                                       ┌──────────┴─────────────────┐
                                  original blob             proposed file / HEAD
                                  Tree-sitter               Tree-sitter
                                                                  │ trusted files
                                                         vtsls + vue_ls + ESLint
                                                                  │
                                                  source tab / picker / quickfix
```

## Boundaries

| Path | Responsibility |
| --- | --- |
| `bin/rvim` | Parse local CLI options, find the checkout, constrain mounts and start Docker. |
| `Dockerfile`, `docker/` | Pin the runtime, native libraries, parsers, plugins and JS language tools. |
| `nvim/init.lua` | Isolated editor defaults and shared UI plugins. |
| `nvim/lua/review/init.lua` | Session lifecycle, CodeDiff adapter and full-source navigation. |
| `nvim/lua/review/git.lua` | Resolve the configured base, pin the commits, check for local edits. |
| `nvim/lua/review/tools.lua` | Highlighting, real-buffer LSP gating, lint and project validation. |
| `nvim/lua/review/ui.lua`, `keys.lua` | Pane labels, status, review guide and configurable keys. |
| `tests/` | Synthetic divergent Git history and integration checks against the actual plugins. |

Lua can own the editor and asynchronous work via `vim.system`. The small host
launcher exists because Neovim itself runs in Docker. No separate TypeScript
CLI, daemon, database or plugin manager is necessary. Node is for Vue/TS tools.
Native Neovim packages are built into `/opt/site`; no plugin sync or code
downloads occur when opening a repository.

The container costs a cold image build, some launch latency and slower bind
mount I/O. In return the editor is reproducible and independent of the personal
configuration. Multiple sessions get separate processes, caches and state.
This does **not** isolate two writers pointed at the same checkout. Keep
agent-owned checkouts read-only and use snapshots when the exact SHA matters.

## Why this diff

`git merge-base <target SHA> <source SHA>` gives the left revision, excluding
target-only work. An explicit resolved SHA is passed into CodeDiff's public
Lua API. With one revision CodeDiff compares to the working tree (equivalent
to `:CodeDiff main...`); supplying a second revision compares two commits
(`:CodeDiff main...HEAD`). The distinction is essential: the latter cannot
give a language server a real proposed-side file URI. In a dirty checkout
correctness wins by default. The implementation checks tracked changes
against the pinned source and uses snapshots unless `--live` was requested.

[Diffview's documented PR workflow](https://github.com/sindrets/diffview.nvim/blob/main/USAGE.md#review-a-pr)
is `:DiffviewOpen origin/main...HEAD --imply-local`. It substitutes a working
file when a range endpoint matches HEAD, with the same dirty-tree caveat.
It fits the basic requirement and is already in the personal config, but its
upstream has been quiet since 2024. [CodeDiff](https://github.com/esmuellert/codediff.nvim#usage)
adds a supported session API, inline layout, compact context and line stats
in the explorer. The native library is the cost: build-time checksums pin it
to v4.2.2. Its PR fetch mode alone would still show virtual revisions, so it
doesn't replace future isolated workspace preparation.

## Plugin decisions

Upstream repository and release review, December 2026. Activity below refers
to repository pushes, not guarantees of compatibility. The local LazyVim
config and lockfile established familiarity, not per-user usage statistics.
Exact image revisions live in [`plugins.sh`](../docker/plugins.sh) and the
[tools lockfile](../docker/package-lock.json).

| Project | Observed activity | Decision |
| --- | --- | --- |
| [LazyVim](https://github.com/LazyVim/LazyVim) / [lazy.nvim](https://github.com/folke/lazy.nvim) | Dec / Jun 2026 | Reuse individual plugins and leader conventions. Native packages avoid another update/lock lifecycle. |
| [CodeDiff](https://github.com/esmuellert/codediff.nvim) / [Diffview](https://github.com/sindrets/diffview.nvim) | Dec 2026 / Aug 2024 | CodeDiff with staging, restore and hunk mutation shortcuts disabled. |
| [Snacks](https://github.com/folke/snacks.nvim) / [Telescope](https://github.com/nvim-telescope/telescope.nvim) | Dec 2026 | Snacks covers pickers, notifications and terminal. A second picker duplicates the UI. |
| [which-key](https://github.com/folke/which-key.nvim), [mini.icons](https://github.com/nvim-mini/mini.icons), [Tokyo Night](https://github.com/folke/tokyonight.nvim) | which-key last push Oct 2025; pinned and exercised on 0.12 | Familiar hints, icon provider and high-contrast dark colors. A Nerd Font helps with glyphs. |
| [Gitsigns](https://github.com/lewis6991/gitsigns.nvim) / [Trouble](https://github.com/folke/trouble.nvim) | Dec 2026 | Defer. Index-relative signs compete with PR hunks; the diagnostic picker and quickfix cover current validation needs. |
| [nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter) | Dec 2026 | Use the rewritten `main` API with Neovim 0.12 and CLI 0.27.3. Compile parsers during build, preserve queries and injections. |
| [nvim-lspconfig](https://github.com/neovim/nvim-lspconfig) / [Mason](https://github.com/mason-org/mason.nvim) | Dec / Jun 2026 | Native `vim.lsp.config` and `enable` with lspconfig definitions. Locked npm installs replace runtime Mason downloads. |
| [Vue Language Tools](https://github.com/vuejs/language-tools/wiki/Neovim) / [vtsls](https://github.com/yioneko/vtsls) | Dec 2026 | Vue 3.4.4 tooling uses hybrid mode; load the matching TS plugin into vtsls. The editor uses its bundled TS 5.9.3; project compiler versions can differ. |
| [nvim-lint](https://github.com/mfussenegger/nvim-lint) | Dec 2026 | Parse project ESLint JSON via stdin without a third persistent server. No auto-fix on save. |

## Next milestones

1. **Local review (implemented):** validate cumulative Git changes, real-buffer
   intelligence, safe source navigation and asynchronous checks in a fixture.
2. **Remote PRs:** let an Azure adapter return immutable source/target SHAs,
   metadata and fetch inputs for an ID, URL or dashboard entry. Keep credentials
   outside the editor. Reuse clean detached worktrees under `~/Worktrees/`
   by repository/PR/revision. Never reset dirty ones. Gate preparation, cache
   by lockfile and platform, then run background validation.
3. **Review intelligence:** store reviewed revisions and content identities,
   invalidate affected hunks, expose full/since-last/commit ranges. Match
   diagnostics across baseline and proposed checkouts by tool, rule, path,
   normalized message and mapped code context, including unchanged files.
   Add discussion and vote actions behind the provider adapter.
4. **Agent feedback:** send selected source, path, range, SHA and instructions
   to a separate agent workspace. Notify on a new revision and offer a safe
   incremental review. Add impact analysis only when it informs a decision.
