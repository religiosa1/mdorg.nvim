.PHONY: test docs hooks

# Keep in sync with .github/workflows/panvimdoc.yml
PANVIMDOC_VERSION := v6.2.0
PANVIMDOC_DIR := .panvimdoc/$(PANVIMDOC_VERSION)

test:
	nvim -l ./tests/busted.lua tests

# Generate doc/mdorg.txt from README.md and doc/mdorg-*.txt from docs/*.md via
# panvimdoc.sh (needs pandoc >= 3.0).
# Clones panvimdoc into $(PANVIMDOC_DIR) on first run; matches the CI workflow's args.
# No date, so that CI can compare the output with the committed file.
docs: $(PANVIMDOC_DIR)
	mkdir -p doc
	for file in README.md docs/*.md; do \
		name=mdorg; \
		[ $$file = README.md ] || name=mdorg-$$(basename $$file .md); \
		$(PANVIMDOC_DIR)/panvimdoc.sh \
			--project-name $$name \
			--input-file $$file \
			--vim-version "Neovim >= 0.11.0" \
			--no-date true || exit 1; \
	done

# Run once per clone: regenerates vimdoc on commits that change README.md or docs/.
hooks: $(PANVIMDOC_DIR)
	git config core.hooksPath .githooks

$(PANVIMDOC_DIR):
	git clone --depth 1 --branch $(PANVIMDOC_VERSION) https://github.com/kdheepak/panvimdoc $(PANVIMDOC_DIR)
