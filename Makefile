# vim: set fileencoding=utf8 fileformats=unix filetype=make list noexpandtab shiftwidth=2 tabstop=2 textwidth=100:
SHELL = /bin/zsh

# Hidden directories are skipped: .git holds files named after branches, and .claude can hold other worktrees
LUA_FILES := $(shell find . -name '.?*' -prune -o -name '*.lua' -print)
MD_FILES := $(shell find . -name '.?*' -prune -o -name '*.md' -print)

LUA ?= lua
LUAC ?= luac
STYLUA_FLAGS := \
	--call-parentheses Always \
	--collapse-simple-statement ConditionalOnly \
	--column-width 120 \
	--indent-type Spaces \
	--indent-width 2 \
	--line-endings Unix \
	--no-editorconfig \
	--quote-style AutoPreferDouble \
	--sort-requires

.PHONY: help format-md format-lua format check test doctor clean docs

help: ## Display all Makefile targets
	@grep -E '^.*[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
	| sort \
	| awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-20s\033[0m %s\n", $$1, $$2}'

format-md: ## Format markdown via mdformat
	uvx --with mdformat-gfm mdformat --wrap 120 $(filter-out %CHANGELOG.md,$(MD_FILES))
	@echo "\033[36mFormatted markdown\033[0m"

format-lua: ## Format lua via stylua
	stylua $(STYLUA_FLAGS) $(LUA_FILES)
	@echo "\033[36mFormatted lua\033[0m"

format: format-lua format-md ## Format lua and markdown

check: ## Check lua syntax and formatting without changing a file
	@for file in $(LUA_FILES); do $(LUAC) -p "$$file" || exit 1; done
	stylua --check $(STYLUA_FLAGS) $(LUA_FILES)

test: ## Run the tests in plain lua, without Hammerspoon
	@for file in $(wildcard tests/*_test.lua); do $(LUA) "$$file" || exit 1; done

doctor: ## Check the macOS features the Spoons rely on. Opens Mission Control for a moment
	@out="$$(mktemp -t doctor)"; \
	hs -c "DOCTOR_OUT = [[$$out]]; dofile([[$(CURDIR)/tests/doctor.lua]])" </dev/null >/dev/null 2>&1; \
	for try in 1 2 3 4 5 6 7 8 9 10; do grep -q '^done' "$$out" && break; sleep 0.5; done; \
	[ -s "$$out" ] || echo 'error: no answer from Hammerspoon' >&2; \
	grep -v '^done' "$$out"; \
	grep -q '^done ok' "$$out"

# Spoons that live here as source rather than as SpoonInstall downloads. Keep this list in
# sync with the !Spoons/*.spoon negations in .gitignore -- both encode the same fact, and
# clean is destructive, so a Spoon missing from here is a Spoon it deletes.
KEEP_SPOONS := SpoonInstall BatteryMonitor ClipboardHistory DeminimizeWindow FocusBorder PictureInPicture PinnedWindows SummonWindow VolumeControl Yabai

# SpoonInstall is vendored upstream, so its docs.json stays as shipped
DOC_SPOONS := $(filter-out SpoonInstall,$(KEEP_SPOONS))

clean: ## Remove SpoonInstall-managed Spoon downloads
	find ./Spoons -mindepth 1 -maxdepth 1 -type d -name '*.spoon' \
		$(foreach spoon,$(KEEP_SPOONS),-not -name '$(spoon).spoon') \
		-exec rm -rf {} +

# Continuations, not .ONESHELL: that needs GNU Make 3.82, macOS ships 3.81, and it hides a failing formatter
docs: ## Regenerate first-party Spoon docs.json with deterministic key order
	@command -v hs >/dev/null 2>&1 \
		|| { echo 'error: hs not found; run hs.ipc.cliInstall() in the Hammerspoon console' >&2; exit 1; }
	@command -v python3 >/dev/null 2>&1 \
		|| { echo 'error: python3 not found; it is what sorts the generated JSON' >&2; exit 1; }
	@for spoon in $(DOC_SPOONS); do \
		dir="$(CURDIR)/Spoons/$$spoon.spoon"; \
		tmp="$$(mktemp -t docsjson)"; \
		why="$$(hs -c "local ok, out = pcall(hs.doc.builder.genJSON, [['$$dir']]) ; if not ok then return out end ; local f = io.open([[$$tmp]], 'w') ; if not f then return end ; f:write(out) ; f:close()" </dev/null 2>&1)"; \
		if [ ! -s "$$tmp" ]; then \
			rm -f "$$tmp"; \
			echo "error: genJSON produced nothing for $$spoon: $${why:-no answer from Hammerspoon}" >&2; \
			exit 1; \
		fi; \
		python3 -c 'import json,sys; d=json.load(open(sys.argv[1],encoding="utf-8")) or sys.exit("error: no documentation found for "+sys.argv[2]); open(sys.argv[2],"w",encoding="utf-8").write(json.dumps(d,indent=2,sort_keys=True,ensure_ascii=False)+"\n")' "$$tmp" "$$dir/docs.json" || exit 1; \
		rm -f "$$tmp"; \
		echo "regenerated $$spoon.spoon/docs.json"; \
	done
