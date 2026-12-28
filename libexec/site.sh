# Sourced by the launcher, installer and tests with $app set to the distribution.
# The same release resolves to the same bundle in staging and in the checkout.
# Keep paths stable: Tree-sitter query symlinks point inside this directory.
bundle=$(
  cd "$app" || exit 1
  inputs=$(/usr/bin/openssl dgst -sha256 -r nvim/lazy-lock.json libexec/site.sh \
    libexec/install.sh libexec/parsers.lua libexec/package.json libexec/package-lock.json) || exit 1
  printf '%s\n' "$(uname -s)" "$(uname -m)" "$inputs" | /usr/bin/openssl dgst -sha256 -r
)
export REVIEW_SITE="${XDG_DATA_HOME:-$HOME/.local/share}/rvim/review/${bundle%% *}"
export PATH="$REVIEW_SITE/nvim/bin:$REVIEW_SITE/bin:$PATH"
