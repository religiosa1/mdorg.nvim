# Lists, links, inline markup, blocks

The smaller modules of [mdorg](https://github.com/religiosa1/mdorg.nvim), each usable
alone. They need the markdown treesitter parsers, which ship with Neovim.

## mdorg.list

List editing as in doom emacs' org-mode. Works without `setup`. Ordered lists are
renumbered, except for those with the same number on every item (`1. 1. 1.`). Every
function returns false when the cursor isn't in a list, so its key can fall back.

- `insert_item(direction, count?)`: new empty sibling `"above"` or `"below"` the
  current item, and start insert mode in it. Never splits the text: `"below"` is past
  the item's children. An item with a checkbox gets an unchecked one. The new item is
  separated by a blank line only when all the items of the list are.
- `insert_item_at_cursor(count?)`: the same, as org's `M-RET`: above when the cursor
  is at or before the item's text, else below.
- `change_level(direction)`: `"indent"` or `"outdent"` the current item only, as org's
  `M-right` and `M-left`. Indenting makes its children its siblings; an item with
  children can't be outdented without them.

- `move_item(direction, count?)`: move the item with its children `"up"` or `"down"`
  past its neighbour, as org's `M-up` and `M-down`. Numbers and blank lines between the
  items stay in place. At the end of the list it says so.
- `cycle_bullet()`: change the bullets of the current item's list, not of nested ones, to the
  next kind: `-`, `+`, `*`, `1.`, `1)`, as `org-cycle-list-bullet`.
- `toggle_item()`: turn a line of text or a heading into an item, or an item into text without
  its marker and checkbox, as `org-toggle-item`. In visual mode does to all lines what the first
  one needs; selected headings become nested items with the text below them. Adds blank lines
  where the text would otherwise join an item. Returns false in code, tables and on blank lines.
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

### Checkboxes

The checkbox of a parent item follows its direct children: `[x]` when all of them are
checked, `[ ]` when none is, otherwise `[-]`. An item without a checkbox stops this from
going further up. GitHub has no `[-]` and shows it as text.

`on_parent_toggle` is what toggling an item with checkboxes below it does:

- `"toggle"`: sets all of them too.
- `"deny"`: nothing, with a message. That's org's way: the parent only follows its children.
- `"ignore"`: sets only the parent, out of sync with its children. It stays so until one of
  the items below it changes. Cookies still show the real count: `- [x] parent [0/2]`.

Statistics cookies, org's name for progress counters, are `[/]` and `[%]` in the text. They
become `[1/3]` and `[33%]`. In a list item they count its direct children, in a block quote
its top level items, elsewhere the top level items up to the next heading. In code and in
links they're left alone, also when the link is a `[1/2]` with a `[1/2]: url` line. Other text that
looks like one, e.g. `[50%]`, is updated too. A cookie in a heading changes the heading's
text, which breaks links to it.

Both are updated after toggling, adding or removing a checkbox, inserting an item with one,
changing an item's level and turning one with a checkbox into text or a heading. As in org,
nothing happens when you delete an item, add or remove a heading between items, or edit the
text by hand: call `update_statcookies()` for the cookies, the parents are fixed by the next
toggle in the list, with `"ignore"` by the next one below them.

`checkboxes = false` turns all of this off: the functions below return false and the preset
doesn't map their keys. A new item next to one with a checkbox still gets its own.

- `toggle_checkbox(opts?)`: toggle the current item's one, `[-]` becomes `[x]`. In visual
  mode or on a heading, sets all in the selection or up to the next heading to the opposite
  of the first one. With `{ text_only = true }` it acts only when the cursor is on the text
  of an item, for keys like `<CR>`. Returns false when there's no checkbox.
- `toggle_checkbox_presence()`: add a checkbox to the current item, or remove it. In visual
  mode or on a heading, does to all items what the first one needs.
- `strip_checkbox(text)`: the text of an item without its checkbox.
- `update_statcookies(opts?)`: recalculate the cookies between the headings around the
  cursor. With `{ at_cursor = true }` only when the cursor is on one. Returns false when
  there are none.
- `track_items(first, last)`: for your own edits that take items out of these lines: call it
  before, and the function it returns after, to update the parents and cookies around.

Defaults:

```lua
require("mdorg.list").setup {
  -- leave `- [/] text` alone: some Obsidian plugins and themes use it as a checkbox
  skip_leading_statcookies = false,
  -- the character in the brackets: fraction = ":" is for [:] and [1:3]
  statcookies = { fraction = "/", percent = "%" },
  -- a character or a list of them: all are read, the first one is written;
  -- or `checkboxes = false` to do without
  checkboxes = { unchecked = " ", checked = { "x", "X" }, partial = "-" },
  -- toggling an item with checkboxes below it: "toggle" sets them too, "deny" leaves it as it
  -- is, "ignore" sets only the item
  on_parent_toggle = "toggle",
}
```

A checkbox character wins over a cookie's right after the marker: with
`partial = { "-", "/" }`, `- [/] text` is a checkbox.

## mdorg.link

- `follow()`: open the `[text](target)`, `<url>` or `[[note]]` under the cursor.
  Returns false when there isn't one. URLs go to `vim.ui.open()`, targets a language
  server can resolve (e.g. markdown-oxide) to its definition, other files are opened by
  their path relative to the buffer.
- `next_link(count?)`, `prev_link(count?)`: go to a link, `count` (default `v:count1`) times.
  Images, footnotes and `[ref]` alone are skipped.
- `follow_footnote()`: go from a `[^1]` to its definition, or from the first line of a definition
  to the closest reference above it, else below. Returns false on neither.
- `footnote()`: the same, but elsewhere adds a new footnote after the cursor, as
  `org-footnote-action`: with the smallest unused number, its definition at the end of the
  buffer, in insert mode. A reference without a definition gets one.
- `target_at_cursor()`: the target as written, nil without a link.

Links to a place in a note are stored first and inserted later, as in org:

- `store_link()`: add a link to the paragraph or list item under the cursor to the list of
  stored ones, if it has an ID. Otherwise the link is to the heading above, by its ID or
  text, or to the file when there's no heading (`org-store-link`). The list lasts until
  Neovim is closed.
- `insert_link()`: insert a stored link after the cursor, picked with `vim.ui.select`, or type
  one in. With a part of a line selected, that becomes the text of the link. On a link, change
  its target and text (`org-insert-link`); images, reference links and emails are left alone.
- `insert_last_link()`: insert the link stored last, without asking
  (`org-insert-last-stored-link`).
- `remove_link()`: remove the link under the cursor and keep its text, or the target when it has
  none. Returns false without a link; leaves alone the same ones as `insert_link()`.
- `create_id()`: add an ID to the heading, paragraph or list item under the cursor. Returns false
  elsewhere.

Paths of inserted links are relative to the file they're in. An inserted link leaves the list.

```lua
require("mdorg.link").setup {
  -- how to go to a note the language server resolves
  goto_definition = function() vim.lsp.buf.definition() end,
  -- false turns off the five functions above: they return false and the preset doesn't map them
  editing = true,
  -- how IDs are written: "block", "html" or "attribute"
  id_style = "block",
  -- true adds a missing ID when storing a link
  create_id = false,
  -- IDs of headings are made of their text; false makes them random, as the others are
  readable_ids = true,
  -- links to headings without an ID: "oxide", "github", or a function that takes the text of the
  -- heading and returns what goes after the #
  slug = "oxide",
  -- true keeps inserted links in the list
  keep_stored = false,
}
```

### Link styles

There's no standard for links into a document, so pick what your tools understand. The
defaults are for notes and knowledge bases: they're what
[markdown-oxide](https://github.com/Feel-ix-343/markdown-oxide) follows, and block IDs are
Obsidian's. For documents read on GitHub use `id_style = "html", slug = "github"`.

| `id_style`    | Written as        | On                              | Followed by              |
| ------------- | ----------------- | ------------------------------- | ------------------------ |
| `"block"`     | `text ^id`        | Paragraphs, list items          | markdown-oxide, Obsidian |
| `"html"`      | `<a id="id"></a>` | Those, and below headings       | GitHub, browsers         |
| `"attribute"` | `# Heading {#id}` | Headings                        | Pandoc, kramdown, Hugo   |

- IDs of all three styles are found, whichever is configured.
- Where the configured style can't be, `create_id()` tells so, and links are to the text of the
  heading. Those break when the heading is renamed.
- `follow()` leaves IDs to the language server: markdown-oxide doesn't know the `"html"` and
  `"attribute"` ones.
- The `"oxide"` slug keeps punctuation, `"github"` drops it.
- markdown-oxide 0.25 resolves neither `../` paths, so `follow()` only opens the file, nor
  headings with parentheses or square brackets, which are percent-encoded.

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

`wrap_in_code_block()`: put the current line, or the selected ones, between code fences and start
insert mode at the opening one, to type the language. On a blank line that's an empty block.
Returns false inside a code block, or with only a part of one selected.
