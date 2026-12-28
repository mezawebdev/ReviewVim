#!/bin/sh
set -eu
temp=$(mktemp -d "${TMPDIR:-/tmp}/review-nvim.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
repo="$temp/checkout with spaces"
sh tests/fixture.sh "$repo"
app=$PWD
. "$app/libexec/site.sh"
export REVIEW_RUNTIME="$PWD/nvim" NVIM_APPNAME=rvim
export XDG_CONFIG_HOME="$temp/config" XDG_DATA_HOME="$temp/data"
export XDG_CACHE_HOME="$temp/cache" XDG_STATE_HOME="$temp/state"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset REVIEW_SETUP REVIEW_CLEAN REVIEW_TRUST REVIEW_DEMO REVIEW_BASE REVIEW_MODE REVIEW_LAYOUT REVIEW_EXPECTED_HEAD
unset GIT_DIR GIT_COMMON_DIR GIT_WORK_TREE GIT_INDEX_FILE
export REVIEW_TEST="$PWD/tests/session.lua"
cd "$repo"

run() {
  scenario=$1
  shift
  # Keep the compact layout covered for split navigation and floating activity.
  panels=nil
  case "$scenario" in restricted|watch) panels=false ;; esac
  env SCENARIO="$scenario" "$@" nvim -n -i NONE -u "$REVIEW_RUNTIME/init.lua" \
    --headless --cmd "lua vim.g.review_dashboard=$panels" --cmd "set columns=${columns:-155} lines=${rows:-40}" -c 'lua dofile(vim.env.REVIEW_TEST)'
  printf '\n'
}

profile="$XDG_CONFIG_HOME/nvim"
extensions="$XDG_DATA_HOME/rvim"
mkdir -p "$profile/lua/config" "$profile/lua/plugins" "$extensions/lazy/example/plugin"
echo 'vim.g.custom_plugin = true' > "$extensions/lazy/example/plugin/example.lua"
echo 'vim.opt.wrap = true' > "$profile/lua/config/options.lua"
echo 'vim.keymap.set("n", "<leader>rh", "<cmd>let g:custom_key = 1<cr>")' > "$profile/lua/config/keymaps.lua"
echo 'vim.g.custom_events = 1' > "$profile/lua/config/autocmds.lua"
cat > "$profile/lua/plugins/profile.lua" <<'EOF'
return {
  { import = "review.extras.web" },
  { "test/example", lazy = false },
  { "LazyVim/LazyVim", opts = { colorscheme = "catppuccin" } },
  { "neovim/nvim-lspconfig", enabled = true, opts = { inlay_hints = { enabled = false } } },
}
EOF
echo 'error("unexpected Neovim bootstrap")' > "$profile/init.lua"
echo 'error("unexpected LazyVim bootstrap")' > "$profile/lua/config/lazy.lua"
"$app/bin/rvim" --import-config --all
echo 'vim.g.checkout_config = true; return {}' > "$repo/.lazy.lua"
echo 'vim.g.checkout_config = true' > "$repo/.nvim.lua"
echo 'vim.g.checkout_config = true' > "$repo/checkout_probe.lua"
echo 'The money module exports price.' > "$repo/README.md"
echo 'See money and price.' > "$repo/src/NOTES.MD"

run dashboard REVIEW_CLEAN=1
(columns=65 rows=19 run dashboard_small REVIEW_CLEAN=1)
(columns=60 rows=16 run resize REVIEW_CLEAN=1)
run dashboard_snapshot REVIEW_CLEAN=1 REVIEW_MODE=snapshot
run trusted REVIEW_MODE=live REVIEW_TRUST=1
run restricted REVIEW_MODE=live REVIEW_LAYOUT=side-by-side
run invalid REVIEW_CLEAN=1 REVIEW_BASE=does-not-exist
run empty REVIEW_MODE=snapshot REVIEW_CLEAN=1 REVIEW_BASE=HEAD
echo 'price()' > "$repo/scratch.ts"
echo 'price()' > "$repo/price.test.ts"
echo '// local work' >> "$repo/src/Price.vue"
run snapshot REVIEW_MODE=snapshot REVIEW_CLEAN=1 REVIEW_TRUST=1 REVIEW_DEMO=1
run live REVIEW_CLEAN=1 REVIEW_MODE=live REVIEW_TRUST=1
grep -q 'local work' "$repo/src/Price.vue"
test -f "$repo/scratch.ts"
run rain REVIEW_CLEAN=1 REVIEW_WRITER="$repo"
run rain_snapshot REVIEW_CLEAN=1 REVIEW_MODE=snapshot

# Isolated fixture for Git metadata, unusual paths and a background writer.
mkdir "$temp/edges"
cd "$temp/edges"
git init -q -b main --template=
git config user.name "Review fixture"
git config user.email fixture@example.invalid
git config core.filemode true
git config review.base main
printf 'old\n' > original
printf 'new content\n' > destination
printf 'line\n' > newline
printf 'script\n' > script
printf 'moved\n' > before
printf 'gone\n' > removed
printf 'ignore-me\n' > .gitignore
ln -s original link
git add .
git commit -qm baseline
git switch -qc topic
ln -sf destination link
printf 'line' > newline
chmod +x script
git mv before 'café file'
git rm -q removed
printf '\000\001\002' > binary
git add .
git commit -qm metadata
export REVIEW_TEST="$app/tests/edges.lua"
run metadata REVIEW_CLEAN=1
run metadata_snapshot REVIEW_CLEAN=1 REVIEW_MODE=snapshot
run watch REVIEW_CLEAN=1 REVIEW_BASE=HEAD REVIEW_WRITER="$temp/edges"

# Browsing also works before the first commit and without main or master.
mkdir "$temp/browse"
cd "$temp/browse"
git init -q -b trunk --template=
git config user.name "Review fixture"
git config user.email fixture@example.invalid
echo "Project overview" > README.md
echo "Existing file" > example.txt
export REVIEW_TEST="$app/tests/session.lua"
columns=80
run unborn REVIEW_CLEAN=1 REVIEW_WRITER="$temp/browse"
run browse REVIEW_CLEAN=1 REVIEW_WRITER="$temp/browse"
run local_label REVIEW_CLEAN=1 REVIEW_BASE=trunk

# Isolate the linked checkout and its Git metadata in the fixture home.
export HOME="$temp/home"
mkdir -p "$HOME/Worktrees"
git worktree add -q --detach "$HOME/Worktrees/pricing" HEAD
cd "$HOME/Worktrees/pricing"
run linked REVIEW_CLEAN=1 REVIEW_REPO="$temp/browse"

# Check activity across restarts, commits and isolated worktrees.
columns=155
export REVIEW_TEST="$app/tests/activity.lua"
mkdir "$temp/history"
cd "$temp/history"
git init -q -b main --template=
git config user.name "Review fixture"
git config user.email fixture@example.invalid
git config review.base main
echo "base" > untouched
git add .
git commit -qm base
git switch -qc feature
echo "first" > first
git add first
GIT_COMMITTER_DATE="2020-01-01T10:00:00Z" git commit -qm first
echo "committed" > second
git add second
GIT_COMMITTER_DATE="2020-01-02T10:00:00Z" git commit -qm second
echo "local content" > second
echo "an untracked file" > "z new"
touch -t 202101011200 second
touch -t 202101021200 "z new"
touch first
run backfill REVIEW_CLEAN=1
run restored REVIEW_CLEAN=1
run commits REVIEW_CLEAN=1 REVIEW_MODE=snapshot
echo "offline" > first
mv "z new" "$temp/removed"
run offline REVIEW_CLEAN=1
run offline REVIEW_CLEAN=1
git worktree add -q --detach "$HOME/Worktrees/history" HEAD
cd "$HOME/Worktrees/history"
run isolated REVIEW_CLEAN=1 REVIEW_EXPECTED_HEAD="$(git rev-parse HEAD)" REVIEW_BRANCH=feature REVIEW_TARGET=main REVIEW_MODE=watch
cd "$temp/history"
git add first
GIT_COMMITTER_DATE="2020-01-03T10:00:00Z" git commit -qm next
run advanced REVIEW_CLEAN=1
echo "committed" > second
run reverted REVIEW_CLEAN=1
run commit_while_watching REVIEW_CLEAN=1 REVIEW_WRITER="$temp/history"
run after_commit REVIEW_CLEAN=1

# A local feature branch can be ahead of origin/main even with a clean checkout.
mkdir "$temp/watch-head"
cd "$temp/watch-head"
git init -q -b main --template=
git config user.name "Review fixture"
git config user.email fixture@example.invalid
echo "initial" > tracked.txt
git add tracked.txt
git commit -qm initial
git update-ref refs/remotes/origin/main HEAD
git switch -qc feature
echo "baseline" > tracked.txt
git commit -qam baseline
echo "committed" > tracked.txt
git add tracked.txt
echo "remaining" > tracked.txt
export REVIEW_TEST="$app/tests/watch_head.lua"
run watch_head REVIEW_CLEAN=1 REVIEW_WRITER="$temp/watch-head"
