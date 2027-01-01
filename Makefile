PREFIX ?= $(HOME)/.local
VERSION := $(shell sed -n 's/^VERSION="\(.*\)"/\1/p' xcat)
.PHONY: install test deb

install:
	install -d "$(DESTDIR)$(PREFIX)/bin"
	install -m 755 xcat "$(DESTDIR)$(PREFIX)/bin/xcat"

test:
	./tests/run.sh

deb:
	@set -eu; stage=$$(mktemp -d); trap 'rm -rf "$$stage"' EXIT; \
	$(MAKE) install PREFIX=/usr DESTDIR="$$stage"; \
	chmod 755 "$$stage"; install -d "$$stage/DEBIAN"; \
	printf '%s\n' 'Package: webwalker3d-xcat' 'Version: $(VERSION)' \
	  'Architecture: all' 'Maintainer: WebWalker3D <136760393+WebWalker3D@users.noreply.github.com>' \
	  'Depends: bash (>= 4), xclip | wl-clipboard' 'Suggests: git, python3' \
	  'Homepage: https://www.webwalker3d.com/projects/xcat/' \
	  'Description: Copy source files, line ranges and Git diffs to the clipboard' \
	  > "$$stage/DEBIAN/control"; \
	dpkg-deb --root-owner-group --build "$$stage" "webwalker3d-xcat_$(VERSION)_all.deb"
