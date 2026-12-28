BINDIR ?= $(HOME)/.local/bin
PROFILE = $(if $(XDG_CONFIG_HOME),$(XDG_CONFIG_HOME),$(HOME)/.config)/rvim

.PHONY: install deps demo test
deps:
	sh libexec/install.sh

install: deps
	mkdir -p "$(BINDIR)" "$(PROFILE)/lua/config" "$(PROFILE)/lua/plugins"
	@for cmd in rvim review; do \
		target="$(BINDIR)/$$cmd"; \
		if [ "$$(readlink "$$target")" != "$(CURDIR)/bin/rvim" ]; then \
			ln -s "$(CURDIR)/bin/rvim" "$$target" || exit 1; \
		fi; \
	done

demo:
	sh tests/fixture.sh .demo

test: deps
	python3 -IB tests/test_github.py
	python3 -IB tests/test_providers.py
	python3 -IB tests/test_update.py
	sh tests/run.sh
