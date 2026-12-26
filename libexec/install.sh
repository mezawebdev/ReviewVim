#!/bin/sh
# Install the distribution independently of both Neovim user profiles.
set -eu
app=$(cd "$(dirname "$0")/.." && pwd -P)
export NVIM_APPNAME=rvim
. "$app/libexec/site.sh"
site=$REVIEW_SITE
for cmd in nvim git curl node npm rg fd cc; do
  command -v "$cmd" >/dev/null || { echo "Missing required command: $cmd" >&2; exit 1; }
done
nvim --clean --headless -c 'if !has("nvim-0.12") | echoerr "Neovim 0.12+ required" | cquit | endif' -c qa

case "$(uname -s)-$(uname -m)" in
  Darwin-arm64)
    arch=arm64
    ts_sum=81bf1414c73c7256cf30bf4c82a9f962b1aee49fa610ff540c5459d02fffba28
    diff_sum=440e0957c24796722fa9125fc4ed8929767ac1f6c26ac00c58888fc6dbb12510
    ;;
  Darwin-x86_64)
    arch=x64
    ts_sum=453ba0fee336703215130066b346b12912b15146bedb9fe16d72dbc02b2bdc10
    diff_sum=5c8b544f1cf342756196bcccf93883b1fc8a491e90d4bd69bd6a9ca967745b2b
    ;;
  *) echo "ReviewVim currently supports Apple Silicon and Intel Macs" >&2; exit 1 ;;
esac

if [ "${1:-}" = --if-missing ] && [ -f "$site/.ready" ] &&
   [ -f "$site/lazy/lazy.nvim/lua/lazy/init.lua" ]; then
  exit 0
fi

mkdir -p "$site/lazy" "$site/bin" "$site/tools"
cd "$site"
temp=$(mktemp -d "$site/install.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT

fetch() {
  curl -fsSL --retry 3 "$1" -o "$temp/download"
  echo "$2  $temp/download" | shasum -a 256 -c - >/dev/null
}

plugin() {
  name=${2:-${1##*/}}
  commit=$(node -p 'require(process.argv[1])[process.argv[2]].commit' "$app/nvim/lazy-lock.json" "$name")
  dir="$site/lazy/$name"
  if [ -d "$dir" ]; then
    [ -f "$dir/.review-pin" ] || { echo "Unmanaged directory: $dir" >&2; exit 1; }
    if [ "$(cat "$dir/.review-pin")" = "$commit" ]; then return; fi
  fi
  echo "Installing $name"
  mkdir "$temp/plugin"
  curl -fsSL --retry 3 "https://codeload.github.com/$1/tar.gz/$commit" -o "$temp/plugin.tgz"
  tar xzf "$temp/plugin.tgz" -C "$temp/plugin" --strip-components=1
  echo "$commit" > "$temp/plugin/.review-pin"
  if [ -d "$dir" ]; then mv "$dir" "$temp/$name"; fi
  mv "$temp/plugin" "$dir"
}

plugin folke/lazy.nvim
plugin LazyVim/LazyVim
plugin esmuellert/codediff.nvim
plugin folke/snacks.nvim
plugin folke/which-key.nvim
plugin nvim-mini/mini.icons
plugin folke/tokyonight.nvim
plugin catppuccin/nvim catppuccin
plugin mason-org/mason.nvim
plugin nvim-lualine/lualine.nvim
plugin akinsho/bufferline.nvim
plugin folke/flash.nvim
plugin MunifTanjim/nui.nvim
plugin folke/noice.nvim
plugin folke/trouble.nvim
plugin nvim-lua/plenary.nvim
plugin folke/todo-comments.nvim
plugin lewis6991/gitsigns.nvim
plugin nvim-mini/mini.ai
plugin nvim-treesitter/nvim-treesitter-textobjects
plugin neovim/nvim-lspconfig
plugin mfussenegger/nvim-lint
plugin nvim-treesitter/nvim-treesitter

lib=lazy/codediff.nvim/libvscode_diff_4.2.2.dylib
if ! echo "$diff_sum  $lib" | shasum -a 256 -c - >/dev/null 2>&1; then
  fetch "https://github.com/esmuellert/codediff.nvim/releases/download/v4.2.2/libvscode_diff_macos_${arch}_4.2.2.dylib" "$diff_sum"
  mv "$temp/download" "$lib"
fi
if [ ! -x bin/tree-sitter ] || ! bin/tree-sitter --version | grep -q '^tree-sitter 0\.27\.3 '; then
  fetch "https://github.com/tree-sitter/tree-sitter/releases/download/v0.27.3/tree-sitter-macos-$arch.gz" "$ts_sum"
  gzip -dc "$temp/download" > "$temp/tree-sitter"
  chmod +x "$temp/tree-sitter"
  mv "$temp/tree-sitter" bin/
fi
if ! cmp -s "$app/libexec/package-lock.json" tools/package-lock.json ||
   [ ! -x tools/node_modules/.bin/vtsls ] || [ ! -x tools/node_modules/.bin/vue-language-server ]; then
  cp "$app/libexec/package.json" "$app/libexec/package-lock.json" tools/
  npm ci --prefix "$site/tools" --ignore-scripts --no-audit --no-fund
fi
PATH="$site/bin:$PATH" nvim --clean --headless -l "$app/libexec/parsers.lua"
touch "$site/.ready"
