# Lists, links, inline markup, blocks

The smaller modules of [mdorg](https://github.com/religiosa1/mdorg.nvim), each usable
alone. They need the markdown treesitter parsers, which ship with Neovim.

## mdorg.list

List editing as in doom emacs' org-mode. Nothing to set up. Ordered lists are
renumbered, except for those with the same number on every item (`1. 1. 1.`). Every
function returns false when the cursor isn't in a list, so its key can fall back.

- `insert_item(direction, count?)`: new empty sibling `"above"` or `"below"` the
  current item, and start insert mode in it. Never splits the text: `"below"` is past
  the item's children. An item with a checkbox gets an unchecked one, loose lists stay
  loose.
- `insert_item_at_cursor(count?)`: the same, as org's `M-RET`: above when the cursor
  is at or before the item's text, else below.
- `change_level(direction)`: `"indent"` or `"outdent"` the current item only, as org's
  `M-right` and `M-left`. Indenting makes its children its siblings; an item with
  children can't be outdented without them.

- `move_item(direction, count?)`: move the item with its children `"up"` or `"down"`
  past its neighbour, as org's `M-up` and `M-down`. Numbers and blank lines between the
  items stay in place. At the end of the list it says so.
- `select_textobject("item", ai_type)`, `mini_ai_spec("item")`: the item under the cursor.
  `"a"` is its lines with children, `"i"` its text without the marker and checkbox. A
  count, or repeating it, selects the enclosing items, then the whole list.

```lua
vim.keymap.set("i", "<C-CR>", function()
  if not require("mdorg.list").insert_item("below") then
    vim.api.nvim_feedkeys(vim.keycode("<CR>"), "n", false)
  end
end)
```

## mdorg.link

- `follow()`: open the `[text](target)`, `<url>` or `[[note]]` under the cursor.
  Returns false when there isn't one. URLs go to `vim.ui.open()`, targets a language
  server can resolve (e.g. markdown-oxide) to its definition, other files are opened by
  their path relative to the buffer.
- `target_at_cursor()`: the target as written, nil without a link.

```lua
require("mdorg.link").setup {
  -- how to go to a note the language server resolves
  goto_definition = function() vim.lsp.buf.definition() end,
}
```

## mdorg.inline

Textobject for links, images, code spans, bold, italic and strikethrough, the innermost
one under the cursor: `select_textobject("markup", ai_type)`, `mini_ai_spec("markup")`.
`"a"` takes it with its delimiters and the spaces after it, `"i"` the text inside; for a
link that's its description. A count, or repeating it, selects the enclosing ones.

## mdorg.block

Textobject for paragraphs, headings, code blocks and other blocks:
`select_textobject("block", ai_type)`, `mini_ai_spec("block")`. `"a"` takes the blank
lines below too. `"i"` is the text of a heading, the lines between code fences, or the
block itself. A paragraph in a list item is taken without the marker.
