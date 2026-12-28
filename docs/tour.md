# A first walk through Review Vim

Start with one question: **how can `Price.vue` show a deleted line and still
know where the TypeScript function `price` is defined?** We'll follow the
command that opens the file, then trace a keypress back to its Lua function.

If you have run `make install` and `make demo`, open a terminal and try:

```sh
rvim --clean --demo --trust
```

`--clean` skips your personal settings, `--demo` chooses the sample Git
repository and enables the web preset, and `--trust` allows the language
tools to run. The errors in this demo are intentional.

## 1. What is a Neovim distribution?

Neovim is the executable. It knows how to display text, split the screen,
run Lua and talk to language servers. A **distribution** is a curated set of
plugins, settings and code that tells Neovim how to behave at startup.

| Name | Job in this project |
| --- | --- |
| `lazy.nvim` | The plugin manager. Reads plugin descriptions, combines settings and loads plugins. |
| LazyVim | An upstream distribution. Supplies navigation, search, keybindings, UI and language tooling defaults. |
| Review Vim | Builds on LazyVim. Adds Git comparisons, read-only files and review controls. |
| `~/.config/rvim/` | Your choices, such as the theme and additional language servers. |

The [Makefile](../Makefile) links both `rvim` and `review` to
[`bin/rvim`](../bin/rvim). That small shell script changes to the repository
root and starts the same `nvim` you use for editing, with two important choices:

- `NVIM_APPNAME=rvim` gives this process its own configuration, data and cache
  directories. Plain `nvim` still has its usual profile.
- `-u …/nvim/init.lua` chooses the distribution's startup file explicitly.
  You don't need to maintain a second `init.lua` in your home directory.

## 2. Read the first Lua file

Open [`nvim/init.lua`](../nvim/init.lua). Near the bottom you'll see:

```lua
if not vim.env.REVIEW_SETUP then require("review.audit").setup() end
require("review.config.lazy")
```

`vim` is an object Neovim provides. `vim.env` reads environment variables.
`if … then … end` is a conditional. So the first line turns on the read-only
controls unless you're in the plugin setup screen.

`require` loads a module the first time and returns its cached value after
that. Neovim looks for modules in `lua/` on its **runtime path**, the list
of folders it searches for editor code. The startup file puts this repo's
`nvim/` directory on that list.

| Lua expression | File it loads |
| --- | --- |
| `require("review.audit")` | [`nvim/lua/review/audit.lua`](../nvim/lua/review/audit.lua) |
| `require("review.config.lazy")` | [`nvim/lua/review/config/lazy.lua`](../nvim/lua/review/config/lazy.lua) |
| `require("review")` | [`nvim/lua/review/init.lua`](../nvim/lua/review/init.lua) |

The last row explains the two `init.lua` files. One boots the editor. The
other is the entry point for a Lua module named `review`.

## 3. Find the point where LazyVim and Review Vim meet

In [`config/lazy.lua`](../nvim/lua/review/config/lazy.lua), start at `local spec`:

```lua
local spec = {
  { "LazyVim/LazyVim", import = "lazyvim.plugins" },
  { import = "review.plugins" },
}
```

`local` creates a variable limited to the current scope. `{}` creates a
**table**, Lua's way to represent both a list and an object. Here the outer
table is a list. Each inner table describes plugins to load. The first
imports LazyVim's real plugin definitions. The second adds the specs in
[`review/plugins/`](../nvim/lua/review/plugins/).

Below that, the demo adds [`extras/web.lua`](../nvim/lua/review/extras/web.lua)
and the launcher can load your own `lua/plugins/` files. The same plugin can
appear in multiple specs: `lazy.nvim` combines their settings. For example,
your theme spec can change LazyVim's `colorscheme` option without copying
LazyVim. A final check disables language tooling unless you passed `--trust`.

## 4. Follow the first file onto the screen

1. [`plugins/review.lua`](../nvim/lua/review/plugins/review.lua) configures
   CodeDiff and calls `require("review").setup()`.
2. [`review/init.lua`](../nvim/lua/review/init.lua) registers a function to
   run at `VimEnter`, the event Neovim emits when startup finishes. Neovim
   calls these event handlers **autocommands**.
3. [`git.lua`](../nvim/lua/review/git.lua) finds the target branch and the
   **merge base**, the common ancestor of the two branches. That's why the
   demo excludes `target.md`, added only on `main`. Local changes appear as they are saved.
   Use `--snapshot` for committed `HEAD`.
4. Back in `review/init.lua`, `compare` starts [Git scans](../nvim/lua/review/changes.lua). `ready`
   runs when the result arrives, indexes the files, and opens the first one.
   In the demo, that's `src/Price.vue`.

Try these in the command line inside `rvim` after the demo opens:

```vim
:lua print(require("review").branch)
:lua print(require("review").files[1].path)
```

Both commands read the same cached table. Lua lists usually start at **1**.
You'll see the branch `feat/pricing` and the path `src/Price.vue`.

## 5. Why the deleted line doesn't break navigation

A **buffer** holds text. A **window** displays a buffer. Two windows can
show the same buffer at different positions.

On a clean checkout, [`diff.lua`](../nvim/lua/review/diff.lua) opens the real
file in a buffer. CodeDiff draws the removed `price(12)` as a **virtual
line**: visible on screen, absent from the buffer. The new `price("12")`
is still on line 4, exactly where the language server expects it.

Try `4Gfp` (go to line 4, then find `p`), then `gd` to go to the definition
in `money.ts`. `Ctrl-o` returns to the call. Press `Space rs` to hide the
diff in this window and again to bring it back.

[`audit.lua`](../nvim/lua/review/audit.lua) makes code buffers
`nomodifiable` and `readonly` and turns off editor writes. Picker inputs
and terminals can still accept text. The terminal uses your normal permissions.

## 6. Trace a keypress: `Space ri`

In the code pane, press `Space ri` twice. The first press opens the base
version beside the proposed file; the second closes it.

In [`keys.lua`](../nvim/lua/review/keys.lua), look for:

```lua
map(K.layout, diff.layout, "Inline / side by side")
```

- `K.layout` holds `"<leader>ri"`. LazyVim sets the leader key to Space.
- `diff.layout` passes the function itself. Writing `diff.layout()` would
  call it immediately, while the shortcuts are being registered.
- `map` wraps Neovim's `vim.keymap.set`. On the keypress, `M.layout()` in
  [`diff.lua`](../nvim/lua/review/diff.lua) chooses `beside` or `stop`.

`M` is just a conventional name for a module's table. `return M` at the
bottom of `diff.lua` makes it available to the code that calls
`local diff = require("review.diff")`.

## 7. Make one change that's only yours

Quit with `:qa` and run `rvim --demo --trust` without `--clean`. That loads
your profile. To experiment with a shortcut, add this to
`~/.config/rvim/lua/config/keymaps.lua` using your regular editor:

```lua
vim.keymap.set("n", "<leader>r?", function()
  print(require("review").branch)
end, { desc = "Print review branch" })
```

Restart the demo and press `Space r?`. The `"n"` means normal mode. The
anonymous function runs on the keypress, so it reads the branch after Git
has resolved it. Remove the snippet when you're finished.

Use `rvim --setup` for personal plugins and servers. `rvim --update` runs
[`libexec/update.py`](../libexec/update.py) to update the shared distribution
and its pinned dependencies. Your settings stay in your profile.

For more detail, see the [architecture notes](architecture.md) and the
[integration scenarios](../tests/session.lua) that exercise these behaviors.
