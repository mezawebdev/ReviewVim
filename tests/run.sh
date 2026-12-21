#!/bin/sh
set -eu
image=review-nvim:local
temp=$(mktemp -d "${TMPDIR:-/tmp}/review-nvim.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
repo="$temp/checkout with spaces"
mkdir "$repo"

docker run --rm --entrypoint sh \
  --mount "type=bind,src=$repo,dst=/workspace" \
  --mount "type=bind,src=$PWD/tests/fixture,dst=/fixture,readonly" \
  --mount "type=bind,src=$PWD/tests/fixture.sh,dst=/fixture.sh,readonly" \
  "$image" /fixture.sh

run() {
  scenario=$1
  shift
  docker run --rm --init --network none --cap-drop ALL --security-opt no-new-privileges \
    --mount "type=bind,src=$repo,dst=/workspace,readonly" \
    --mount "type=bind,src=$PWD/tests/session.lua,dst=/session.lua,readonly" \
    -e "SCENARIO=$scenario" "$@" "$image" --headless --cmd 'set columns=155 lines=40' \
    -c 'luafile /session.lua'
  printf '\n'
}

run trusted -e REVIEW_TRUST=1
run restricted -e REVIEW_LAYOUT=inline
run invalid -e REVIEW_BASE=does-not-exist
run empty -e REVIEW_BASE=HEAD
echo 'untracked' > "$repo/scratch.ts"
echo '// local work' >> "$repo/src/Price.vue"
run snapshot -e REVIEW_TRUST=1
run live -e REVIEW_MODE=live
grep -q 'local work' "$repo/src/Price.vue"
test -f "$repo/scratch.ts"
