IMAGE = review-nvim:local
BINDIR ?= $(HOME)/.local/bin

.PHONY: build install demo test
build:
	docker build -t $(IMAGE) .

install: build
	mkdir -p "$(BINDIR)"
	@for cmd in rvim review; do \
		target="$(BINDIR)/$$cmd"; \
		if [ "$$(readlink "$$target")" != "$(CURDIR)/bin/rvim" ]; then \
			ln -s "$(CURDIR)/bin/rvim" "$$target" || exit 1; \
		fi; \
	done

demo: build
	mkdir .demo
	docker run --rm --entrypoint sh \
		--mount "type=bind,src=$(CURDIR)/.demo,dst=/workspace" \
		--mount "type=bind,src=$(CURDIR)/tests/fixture,dst=/fixture,readonly" \
		--mount "type=bind,src=$(CURDIR)/tests/fixture.sh,dst=/fixture.sh,readonly" \
		$(IMAGE) /fixture.sh

test: build
	sh tests/run.sh
