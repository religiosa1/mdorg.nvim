# mdorg

Org-mode like editing of markdown documents for Neovim: tables, headings, lists and
links, with keys that act on whatever is under the cursor, as in Emacs' org-mode
(evil-org and doom's flavour of it).

- `<M-l>` demotes a heading, indents a list item, moves a table column right
- `<CR>` follows a link or a footnote, toggles a checkbox, or lets you type a new value into a table cell
- `<C-CR>` adds a table row or a list item, `<M-CR>` an item or a heading
- checkboxes of parent items and `[1/3]` or `[33%]` counters follow the ones below them,
  toggling a parent toggles those too
- `<M-j>` moves a list item, a table row or a whole subtree down
- `\-`, `\i`, `\h` turn lines into list items or headings and back, `\f` adds a footnote,
  with `\` as `<localleader>`
- `cie` changes the text of a link, bold text or a table cell, `dar` deletes a list item
  or a table, `yaR` yanks a heading's subtree
- anywhere else those keys do what they did before

The module handles only editing/input part of it, no agenda, rendering, etc.
No keys are mapped by default, the preset is opt-in. All actions can be undone.

Plays along nicely with [mini.nvim](https://nvim-mini.org/mini.nvim/) plugins,
but doesn't require them.

## Modules

Each module can work as a standalone thing, if you don't want to go with the
full experience, you can pick and choose only the functionality you require:

| Module          | What for                                                 | Docs                         |
| --------------- | -------------------------------------------------------- | ---------------------------- |
| `mdorg.table`   | Tables: align, navigate, rows and columns, sort, convert | [table](docs/table.md)       |
| `mdorg.subtree` | Headings: promote, demote, move, refile, toggle          | [subtree](docs/subtree.md)   |
| `mdorg.list`    | List items: insert, move, change level, toggle, checkboxes | [elements](docs/elements.md) |
| `mdorg.link`    | Follow, store and insert links, go to the next one, footnotes, IDs | [elements](docs/elements.md) |
| `mdorg.inline`  | Textobjects for links, code, bold, italic                | [elements](docs/elements.md) |
| `mdorg.block`   | Textobjects for paragraphs, headings, code blocks; wrap in a code block | [elements](docs/elements.md) |

```lua
-- just the tables, not using anything else:
require("mdorg.table").setup {}
vim.keymap.set("n", "<leader>ta", require("mdorg.table").align)
```

On top of them is the org layer, which `require("mdorg").setup()` configures:

- `mdorg.actions`: actions that depend on the element under the cursor
- `mdorg.textobj`: textobjects over all elements
- `mdorg.keys`: the key preset
- `mdorg.multikey`: several handlers on one key, usable for your own mappings

Modules don't depend on the org layer or on each other, only on `mdorg.region`, the
textobject geometry they share.

### What actions return

Emacs has a filter for keymaps, meaning a single `<Tab>` key can do multiple things
at once, based on the cursor underneath it. The plugin sticks to the following
convention to handle it, if a handler returns:

- `false`: there was nothing for the action at the cursor. It changed nothing and said
  nothing, the key is free to do something else.
- anything else: handled. It acted, or told you why it can't.

```lua
vim.keymap.set("n", "<M-l>", function()
  if require("mdorg.list").change_level("indent") == false then
    vim.cmd("normal! >>")
  end
end)
```

For tying this all together, the plugin provides [multikey](<#With your own mappings>) helper.
Alternatively, you can use [mini.keymap](https://github.com/nvim-mini/mini.keymap) for
that or whatever else you like.

## Installation

Requires Neovim 0.13+; the markdown treesitter parsers ship with Neovim.

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "religiosa1/mdorg.nvim",
  ft = { "markdown" },
  opts = { keys = true },
}
```

With `vim.pack`:

```lua
vim.pack.add { "https://github.com/religiosa1/mdorg.nvim" }
require("mdorg").setup { keys = true }
```

## Configuration

Defaults:

```lua
require("mdorg").setup {
  filetypes = { markdown = true },
  -- true maps the preset; a table does too, with changes
  keys = false,
  -- options of the modules, see their docs
  table = {},
  subtree = {},
  list = {}, -- { checkboxes = false } to do without toggling and counting
  link = {}, -- { editing = false } to do without storing and inserting links
}
```

## Keys

The preset is buffer-local, in the filetypes above. A key with nothing to act on falls
back to its other mapping (buffer-local or global), or to its native action. Keys of
modules not used in a filetype aren't mapped.

| Mode    | Key                  | Action                              | On                                            |
| ------- | -------------------- | ----------------------------------- | --------------------------------------------- |
| n       | `<CR>`               | `dwim`                              | Link, footnote: follow. Table cell: blank it and insert. Checkbox item: toggle. `[/]`, `[%]`: update |
| i       | `<CR>`               | `next_row`                          | Table                                         |
| n, i    | `<Tab>`, `<S-Tab>`   | `next_cell`, `prev_cell`            | Table                                         |
| n       | `o`, `O`             | `open_below`, `open_above`          | Table: new aligned row; `O` on the header is native |
| n, i    | `<C-CR>`, `<C-S-CR>` | `insert_below`, `insert_above`      | Table row, list item; takes a count           |
| n, i    | `<M-CR>`             | `meta_return`                       | List item, otherwise a new heading            |
| n, i    | `<M-h>`, `<M-l>`     | `move_left`, `move_right`           | Table column, heading level, item level       |
| n       | `<M-k>`, `<M-j>`     | `move_up`, `move_down`              | Table row, list item, subtree                 |
| n       | `<<`, `>>`           | `promote_heading`, `demote_heading` | Heading                                       |
| n, x, o | `gj`, `gk`           |                                     | Next and previous sibling heading             |
| n, x, o | `]l`, `[l`           |                                     | Next and previous link; takes a count         |
| x, o    | `ae` `aE` `ar` `aR`  |                                     | Textobjects, see below; with `i` too          |

The rest are under `<localleader>`, as in doom: `s` for subtrees, `b` for tables, `l` for links, the
others right under it:

| Key                     | Does                                                              |
| ----------------------- | ----------------------------------------------------------------- |
| `sh` `sl` `sk` `sj`     | Promote, demote, move the subtree up, down                        |
| `sm`                    | The same with `hjkl` until another key is pressed                 |
| `sd` `sx`               | Delete the subtree, the same without a register                   |
| `sr` `sR`               | Refile in the buffer, in the project                              |
| `x` `X`                 | Toggle the checkbox, add or remove it; also on a selection or heading |
| `#`                     | Update the `[/]` and `[%]` counters up to the next heading        |
| `f`                     | Jump between a footnote and its definition, elsewhere add a new one |
| `ls`                    | Store a link to the paragraph, list item or heading               |
| `ll`                    | Insert a stored link or a new one, change the one under the cursor; also on a selection |
| `lS`                    | Insert the link stored last                                       |
| `ld`                    | Remove the link under the cursor, keep its text                   |
| `I`                     | Add an ID to link to                                              |
| `-`                     | Change the list's bullets: `-` `+` `*` `1.` `1)`; on other lines the same as `i` |
| `i`                     | Turn a line or a heading into a list item, or an item into text   |
| `h` `*`                 | Turn a line or a list item into a heading, or a heading into text |
| `C`                     | Wrap the line in a code block and type its language               |
| `ba` `bb`               | Align, blank the cell                                             |
| `bc` `bj` `bJ`          | Create or convert, convert under the cursor, with a blank header  |
| `bm` `bM` `bii`         | `hjkl` modes: move row/column, move cell, insert row/column       |
| `bic` `biC` `bir` `biR` | Insert a column after, before, a row after, before                |
| `bdc` `bxc` `bp` `bP`   | Cut a column, delete it without a register, paste after, before   |
| `bsa` `bsn` `bst`       | Sort by the column: alphabetic, numeric, time; uppercase reverses |
| `by` `bY`               | Yank as TSV, without the header                                   |
| `bet` `beT` `beb`       | Convert to TSV, without the header, to a box-drawing table        |

`-`, `i`, `h`, `*` and `C` also work on a selection: all its lines become what the first one
does.

Change or remove single keys by mode. An action is a name from the first table, a
function, or a module's method with its argument:

```lua
require("mdorg").setup {
  keys = {
    n = {
      ["<M-l>"] = false,
      ["<M-.>"] = "move_right",
      ["<localleader>n"] = { "subtree", "next_sibling" },
      ["<M-C-CR>"] = { "subtree", "insert_heading", { respect_content = false } },
      -- returning false falls back, except on leader keys
      ["<C-Space>"] = function() return my_action() end,
    },
    textobjects = false, -- e.g. for mini.ai to do them
  },
}
```

### Links

`\ls` stores a link to where the cursor is, `\ll` inserts it elsewhere, with `\` as
`<localleader>`. It's meant for notes and knowledge bases rather than for documentation in a
repository, so by default links are written the way
[markdown-oxide](https://github.com/Feel-ix-343/markdown-oxide) follows them. For GitHub:

```lua
require("mdorg").setup {
  link = { id_style = "html", slug = "github" },
}
```

See [link styles](docs/elements.md#link-styles) for the others.

### Textobjects

After evil-org:

| Key       | Object          | Is                                                               |
| --------- | --------------- | ---------------------------------------------------------------- |
| `ae` `ie` | Object          | Link, image, code, bold, italic, strikethrough; table cell       |
| `aE` `iE` | Element         | Paragraph, heading line, code block; table row                   |
| `ar` `ir` | Greater element | Table; list item with its children, then the whole list; subtree |
| `aR` `iR` | Subtree         | A heading with everything below it                               |

The innermost one under the cursor is selected. A count, or repeating the key in visual
mode, takes the one around it: from a nested list item `varar` selects its parent item,
the next `ar` the list, then the subtree. "Inner" is what you'd retype: the text of a
link, a cell, a heading or a list item (without its marker and checkbox), the lines of a
code block, the body of a subtree.

### With your own mappings

Every action is also a function, `require("mdorg.actions").move_right()`, returning
false when there was nothing to do.

`mdorg.multikey` shares one key between several handlers, each of which can pass by
returning false. The last to get it is the mapping the key had, or its native action:

```lua
require("mdorg.multikey").set("n", "<Tab>", function(ctx)
  if vim.fn.foldlevel(".") == 0 then
    return false
  end
  vim.cmd("normal! za")
end, { buffer = true, priority = 10, desc = "Toggle fold" })
```

Higher priority goes first (default 5), then buffer-local before global, then the
newest.

### Textobjects in mini.ai

```lua
local textobj = require("mdorg.textobj")
require("mini.ai").setup {
  custom_textobjects = {
    E = textobj.mini_ai_spec("E"),
    r = textobj.mini_ai_spec("r"),
    R = textobj.mini_ai_spec("R"),
    -- the 2nd argument is what the id means where there's no such object
    e = textobj.mini_ai_spec("e", { "%f[%w]%w+" }),
  },
}
```

In a table this also gives you `ine`/`ile`, the next and the last cell.

### mini.pairs

mini.pairs doesn't map its `<CR>` when the current buffer already has one, so if it's
set up after a markdown file was opened (e.g. lazy-loaded), map it yourself:

```lua
vim.keymap.set("i", "<CR>", "v:lua.MiniPairs.cr()", { expr = true, replace_keycodes = false })
```

## Development

```sh
make test  # specs, tests/modules_spec.lua checks that modules stay independent
make docs  # vimdoc from README.md and docs/, needs pandoc
make hooks # do that on commit
```

## License

MIT
