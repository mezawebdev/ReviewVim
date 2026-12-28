#!/bin/sh
# Install the distribution independently of both Neovim user profiles.
set -eu
app=$(cd "$(dirname "$0")/.." && pwd -P)
export NVIM_APPNAME=rvim
. "$app/libexec/site.sh"
site=$REVIEW_SITE
for cmd in git curl node npm rg cc; do
  command -v "$cmd" >/dev/null || { echo "Missing required command: $cmd" >&2; exit 1; }
done
platform=macos
ext=dylib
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
  Linux-aarch64|Linux-arm64)
    platform=linux
    ext=so
    arch=arm64
    nvim_arch=arm64
    nvim_sum=ceb7e88c6b681f0515d135dcdfad54f5eb4373b25ce6172197cd9a69c758063f
    ts_sum=e6f441fac912f570d5acb20102207d72ed7dd45ce4f14db6396e1a72efbbb1e5
    diff_sum=518bb3afa70c155b56972132c2eef574d4183663685dbcbf57e1acdc4f976a20
    ;;
  Linux-x86_64)
    platform=linux
    ext=so
    arch=x64
    nvim_arch=x86_64
    nvim_sum=012bf3fcac5ade43914df3f174668bf64d05e049a4f032a388c027b1ebd78628
    ts_sum=7e2749220beb2aa6cfdde777b71539bd6dfbbcaf6ad5ecf5c2fe19eeeabb2c6e
    diff_sum=8ba9d355a947a034a7822ab9557304a75c15f4bd5c7ecb09b8678a4c39b11afe
    ;;
  *) echo "ReviewVim supports macOS and Linux on x86_64 and ARM64" >&2; exit 1 ;;
esac

if [ "${1:-}" = --if-missing ] && [ -f "$site/.ready" ] &&
   [ -f "$site/lazy/lazy.nvim/lua/lazy/init.lua" ]; then
  exit 0
fi

mkdir -p "$site/lazy" "$site/bin" "$site/tools"
cd "$site"
temp=$(mktemp -d "$site/install.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT

verify() {
  digest=$(/usr/bin/openssl dgst -sha256 -r "$2") || return 1
  [ "${digest%% *}" = "$1" ]
}

fetch() {
  curl -fsSL --retry 3 "$1" -o "$temp/download"
  verify "$2" "$temp/download" || { echo "Checksum mismatch: $1" >&2; exit 1; }
}

# Debian and Ubuntu package fd as fdfind. Keep the alias private to rvim.
if ! command -v fd >/dev/null; then
  command -v fdfind >/dev/null || { echo "Missing required command: fd or fdfind" >&2; exit 1; }
  ln -s "$(command -v fdfind)" bin/fd
fi

has_nvim() {
  command -v nvim >/dev/null && nvim --clean --headless -c 'if !has("nvim-0.12") | cquit | endif' -c qa
}

# Distribution packages on Linux can lag several Neovim releases.
if ! has_nvim && [ "$platform" = linux ]; then
  fetch "https://github.com/neovim/neovim/releases/download/v0.12.4/nvim-linux-$nvim_arch.tar.gz" "$nvim_sum"
  tar xzf "$temp/download" -C "$temp"
  mv "$temp/nvim-linux-$nvim_arch" "$site/nvim"
fi
has_nvim || { echo "Neovim 0.12+ required" >&2; exit 1; }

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

lib="lazy/codediff.nvim/libvscode_diff_4.2.2.$ext"
if ! verify "$diff_sum" "$lib" 2>/dev/null; then
  fetch "https://github.com/esmuellert/codediff.nvim/releases/download/v4.2.2/libvscode_diff_${platform}_${arch}_4.2.2.$ext" "$diff_sum"
  mv "$temp/download" "$lib"
fi
if [ ! -x bin/tree-sitter ] || ! bin/tree-sitter --version | grep -q '^tree-sitter 0\.27\.3 '; then
  fetch "https://github.com/tree-sitter/tree-sitter/releases/download/v0.27.3/tree-sitter-$platform-$arch.gz" "$ts_sum"
  gzip -dc "$temp/download" > "$temp/tree-sitter"
  chmod +x "$temp/tree-sitter"
  mv "$temp/tree-sitter" bin/
fi
if ! cmp -s "$app/libexec/package-lock.json" tools/package-lock.json ||
   [ ! -x tools/node_modules/.bin/vtsls ] || [ ! -x tools/node_modules/.bin/vue-language-server ]; then
  cp "$app/libexec/package.json" "$app/libexec/package-lock.json" tools/
  npm ci --prefix "$site/tools" --ignore-scripts --no-audit --no-fund
fi
nvim --clean --headless -l "$app/libexec/parsers.lua"
touch "$site/.ready"
