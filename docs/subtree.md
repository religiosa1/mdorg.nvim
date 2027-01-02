# Headings and subtrees

`mdorg.subtree`, the heading module of [mdorg](https://github.com/religiosa1/mdorg.nvim):
org-mode style subtree editing. Usable alone.

A subtree is a heading with everything below it, up to the next heading of the
same or a higher level, trailing blank lines included, as in Emacs' org-mode.
Every action works on the subtree whose heading owns the cursor line, so the
cursor may be anywhere in its body.

It provides actions to:

- Promote / demote every heading of a subtree (`org-promote-subtree`,
  `org-demote-subtree`)
- Promote / demote a single heading (`org-do-promote`, `org-do-demote`)
- Go to the next / previous sibling heading
  (`org-forward-heading-same-level`, `org-backward-heading-same-level`)
- Move a subtree up / down past its sibling (`org-move-subtree-up`,
  `org-move-subtree-down`)
- Turn text and list items into headings and back (`org-toggle-heading`)
- Insert a heading of the same level after the subtree or at the cursor
  (`org-insert-heading`)
- Delete a subtree into a register (`org-cut-subtree`)
- Refile a subtree under another heading of the buffer, or of any markdown file
  in the project, picked with `vim.ui.select` (`org-refile`)
- Select a subtree or its body as a textobject, natively or through mini.ai

Behaviour, including the error messages, follows org-mode in `emacs -Q`:

- Moving never leaves the parent heading: past the first or the last sibling
  it's an error.
- Promoting a level 1 heading or demoting past level 6 is an error, nothing
  is changed. Skipped levels stay skipped.
- Refile appends the subtree as the last child of the target, shifting its
  levels, or to the end of a file at level 1. Like org, it leaves the
  buffers modified, set `refile.write` to write them.

All actions can be undone.

## How it works?

Treesitter only lists the headings, so headings in code blocks, html blocks,
front matter, list items or block quotes don't count. Subtree ranges are then
computed from heading levels, as treesitter's `section` nodes don't account for
setext headings.

Setext headings (`Title` underlined with `===` or `---`) are converted to ATX
(`# Title`) once their level changes, as setext can only do levels 1 and 2,
and when an edit puts them right below a non-blank line, which they would join
as a paragraph.

## Setup

`require("mdorg").setup { subtree = { ... } }` sets it up with the rest of mdorg,
`require("mdorg.subtree").setup { ... }` alone:

```lua
{
  "religiosa1/mdorg.nvim",
  ft = { "markdown" },
  config = function()
    require("mdorg.subtree").setup {}
  end,
  keys = {
    { "<leader>sh", function() require("mdorg.subtree").promote() end, ft = "markdown", desc = "Promote subtree" },
    { "<leader>sl", function() require("mdorg.subtree").demote() end, ft = "markdown", desc = "Demote subtree" },
    { "<leader>sr", function() require("mdorg.subtree").refile() end, ft = "markdown", desc = "Refile subtree" },
  },
}
```

## Configuration

Defaults:

```lua
{
  -- add new headings after the subtree; false adds them at the cursor
  -- (org-insert-heading-respect-content)
  insert_heading_respect_content = true,
  refile = {
    -- write both files after refiling into another file; org-refile leaves them modified
    write = false,
    -- markers of the directory `refile({ scope = "dir" })` searches for targets
    root_markers = { ".git", ".obsidian" },
  },
}
```

## API

All actions return `true`, also when they can't act and report why with `vim.notify`.
`promote_heading()` and `demote_heading()` return `false` off a heading line, silently,
for their key to fall back, `toggle_heading()` where there can't be a heading.

- `promote()`, `demote()`: change the level of every heading in the subtree.
- `promote_heading()`, `demote_heading()`: change the level of the heading
  under the cursor only, leaving its children as they are. The cursor must be
  on the heading line.
- `move_up(count?)`, `move_down(count?)`: move the subtree past its sibling, `count`
  (default `v:count1`) times; the cursor goes
  to its heading.
- `delete({ register? })`: delete the subtree linewise. The register defaults
  to `v:register`; numbered registers shift as with `dd`. `"_"` discards it.
- `refile({ scope? })`: pick a target and refile the subtree there. `scope` is
  `"buffer"` (default) or `"dir"`: every `.md`/`.markdown` file under the
  project root (see `refile.root_markers`), skipping hidden directories and
  `node_modules`. Outside a project only the file's own directory is searched,
  without subdirectories.
- `next_sibling(count?)`, `prev_sibling(count?)`: go to the heading of the same
  level under the same parent, `count` (default `v:count1`) times
  (`org-forward-heading-same-level`, `org-backward-heading-same-level`). From a
  body line they start from its heading; past the last sibling they stay on the
  last one there is.
- `insert_heading({ respect_content? })`: add a heading at the level of the one
  the cursor is under, level 1 before the first heading, and start insert mode
  in it (`org-insert-heading`). `respect_content` defaults to the option
  `insert_heading_respect_content`:
  - `true`, as in doom emacs: after the subtree, or right above the first
    heading when the cursor is before it. Blank lines ending the subtree stay
    above the new heading, and one more separates it from what follows.
  - `false`, as in plain org: below the cursor line, so the text after it goes
    under the new heading. In the first column of a heading it's added above,
    in the first column of any other line that line becomes the heading.
    Never splits a line and adds no blank lines.
- `toggle_heading({ strip_checkbox? })`: turn a line of text or a list item into a heading, one level below the
  heading it's under, or a heading into text. In visual mode does to all lines what the first
  one needs, nested items become deeper headings. Returns false in code, tables, block quotes
  and on blank lines. The checkbox of an item goes away: `strip_checkbox(text)` returns the
  text without it, by default without `[ ]`, `[x]`, `[X]` or `[-]`. The action
  `require("mdorg.actions").toggle_heading()` uses the checkboxes `mdorg.list` is configured
  with, and updates the counters.
- `in_subtree()`: whether the cursor is on or below a heading.
- `is_heading()`: whether the cursor is on a heading line.
- `select_textobject("subtree", ai_type)`: for `x`/`o` mappings. `"a"` selects the whole
  subtree, `"i"` its body without the heading and trailing blank lines. A count,
  or repeating it in visual mode, selects the enclosing subtrees. Returns false when
  there's nothing to select.
- `mini_ai_spec("subtree")`: the same as a
  [mini.ai](https://github.com/nvim-mini/mini.ai) custom textobject:

  ```lua
  custom_textobjects = { R = require("mdorg.subtree").mini_ai_spec("subtree") }
  ```
