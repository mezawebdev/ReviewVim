#!/bin/sh
set -eu

case "$1" in
  arm64)
    arch=arm64 nvim_arch=arm64
    nvim_sum=ceb7e88c6b681f0515d135dcdfad54f5eb4373b25ce6172197cd9a69c758063f
    ts_sum=e6f441fac912f570d5acb20102207d72ed7dd45ce4f14db6396e1a72efbbb1e5
    diff_sum=518bb3afa70c155b56972132c2eef574d4183663685dbcbf57e1acdc4f976a20
    ;;
  amd64)
    arch=x64 nvim_arch=x86_64
    nvim_sum=012bf3fcac5ade43914df3f174668bf64d05e049a4f032a388c027b1ebd78628
    ts_sum=7e2749220beb2aa6cfdde777b71539bd6dfbbcaf6ad5ecf5c2fe19eeeabb2c6e
    diff_sum=8ba9d355a947a034a7822ab9557304a75c15f4bd5c7ecb09b8678a4c39b11afe
    ;;
  *) echo "Unsupported architecture: $1" >&2; exit 1 ;;
esac

fetch() {
  curl -fsSL --retry 3 "$1" -o "$2"
  echo "$3  $2" | sha256sum -c -
}

fetch "https://github.com/neovim/neovim/releases/download/v0.12.4/nvim-linux-$nvim_arch.tar.gz" /tmp/nvim.tgz "$nvim_sum"
mkdir -p /opt/nvim
tar xzf /tmp/nvim.tgz -C /opt/nvim --strip-components=1
fetch "https://github.com/tree-sitter/tree-sitter/releases/download/v0.27.3/tree-sitter-linux-$arch.gz" /tmp/ts.gz "$ts_sum"
gzip -dc /tmp/ts.gz > /usr/local/bin/tree-sitter
chmod +x /usr/local/bin/tree-sitter

# Native start packages. All downloads happen here, never when opening a review.
pack=/opt/site/pack/review/start
plugin() {
  dir="$pack/${1##*/}"
  mkdir -p "$dir"
  curl -fsSL --retry 3 "https://codeload.github.com/$1/tar.gz/$2" -o /tmp/plugin.tgz
  tar xzf /tmp/plugin.tgz -C "$dir" --strip-components=1
}
plugin esmuellert/codediff.nvim 5e9cbc13c5b542813a43217cb2d8d4cd30854899
fetch "https://github.com/esmuellert/codediff.nvim/releases/download/v4.2.2/libvscode_diff_linux_${arch}_4.2.2.so" \
  "$pack/codediff.nvim/libvscode_diff_4.2.2.so" "$diff_sum"
plugin folke/snacks.nvim c3c86b1f7bd0b5da81f04d6a36b137ae50f2f44e
plugin folke/which-key.nvim 3aab2147e74890957785941f0c1ad87d0a44c15a
plugin folke/tokyonight.nvim 590951094a8f0b422b17c45788500fd719de86aa
plugin nvim-mini/mini.icons 5d58117d176c133f4cb5585ec8cb3450881c89a0
plugin neovim/nvim-lspconfig 69e09c3172550c5c345ebdde6e57e9967733c0d9
plugin mfussenegger/nvim-lint 232133d6aac0863e839abd81260c37da4c03f051
plugin nvim-treesitter/nvim-treesitter ac130d8d0b6bbcd7e1bb77c350790739557b224b
/opt/nvim/bin/nvim --headless -u NONE -l /build/parsers.lua
