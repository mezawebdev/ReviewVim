#!/bin/sh
# Runs inside a disposable container in an empty demo directory.
set -eu
test ! -e .git || exit 1
cp /fixture/* .
printf 'node_modules/\n' > .gitignore
mkdir src
git init -q -b main
git config user.name "Review fixture"
git config user.email fixture@example.invalid
git config review.base main
cat > src/Price.vue <<'EOF'
<script setup lang="ts">
import { price } from './money'

const total = price(12)
</script>

<template>
  <span>{{ total }}</span>
</template>
EOF
cat > src/money.ts <<'EOF'
export function price(amount: number) {
  return '$' + amount.toFixed(2)
}
EOF
git add .
git commit -qm 'Render the unit price'
git branch feat/pricing
echo 'Target branch only' > target.md
git add target.md
git commit -qm 'Document target after divergence'
git switch -q feat/pricing
cat > src/Price.vue <<'EOF'
<script setup lang="ts">
import { price } from './money'

const total = price("12")
debugger
</script>

<template>
  <span>{{ total }}</span>
</template>
EOF
git commit -qam 'Display the cart total'
cat > src/cart.ts <<'EOF'
import { price } from './money'

export const amount: number = '42'
export const label = price(amount)
EOF
cat > src/money.ts <<'EOF'
export function price(amount: number) {
  return new Intl.NumberFormat('en-US', {
    style: 'currency',
    currency: 'USD',
  }).format(amount)
}
EOF
git add src
git commit -qm 'Share currency formatting with the cart'
npm ci --ignore-scripts --no-audit --no-fund
