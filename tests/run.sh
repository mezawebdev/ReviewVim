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
  env SCENARIO="$scenario" "$@" nvim -n -i NONE -u "$REVIEW_RUNTIME/init.lua" \
    --headless --cmd 'set columns=155 lines=40' -c 'lua dofile(vim.env.REVIEW_TEST)'
  printf '\n'
}

profile="$XDG_CONFIG_HOME/rvim"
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
echo 'vim.g.checkout_config = true; return {}' > "$repo/.lazy.lua"
echo 'vim.g.checkout_config = true' > "$repo/.nvim.lua"
echo 'vim.g.checkout_config = true' > "$repo/checkout_probe.lua"

run trusted REVIEW_TRUST=1
run restricted REVIEW_LAYOUT=side-by-side
run invalid REVIEW_CLEAN=1 REVIEW_BASE=does-not-exist
run empty REVIEW_CLEAN=1 REVIEW_BASE=HEAD
echo 'untracked' > "$repo/scratch.ts"
echo '// local work' >> "$repo/src/Price.vue"
run snapshot REVIEW_CLEAN=1 REVIEW_TRUST=1 REVIEW_DEMO=1
run live REVIEW_CLEAN=1 REVIEW_MODE=live REVIEW_TRUST=1
grep -q 'local work' "$repo/src/Price.vue"
test -f "$repo/scratch.ts"
