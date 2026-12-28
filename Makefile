BINDIR ?= $(HOME)/.local/bin
PROFILE = $(if $(XDG_CONFIG_HOME),$(XDG_CONFIG_HOME),$(HOME)/.config)/rvim

.PHONY: install deps demo test
deps:
	sh libexec/install.sh

install: deps
	mkdir -p "$(BINDIR)"
	@if [ ! -e "$(PROFILE)" ] && [ ! -L "$(PROFILE)" ]; then \
		mkdir -p "$(PROFILE)/lua/config" "$(PROFILE)/lua/plugins"; \
	fi
	@for cmd in rvim review; do \
		target="$(BINDIR)/$$cmd"; \
		if [ "$$(readlink "$$target")" != "$(CURDIR)/bin/rvim" ]; then \
			ln -s "$(CURDIR)/bin/rvim" "$$target" || exit 1; \
		fi; \
	done
	@if command -v python3 >/dev/null 2>&1; then python3 -I libexec/import_config.py --install; fi

demo:
	sh tests/fixture.sh .demo

test: deps
	python3 -IB tests/test_github.py
	python3 -IB tests/test_providers.py
	python3 -IB tests/test_update.py
	python3 -IB tests/test_import.py
	sh tests/run.sh
