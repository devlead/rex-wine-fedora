# SPDX-License-Identifier: MIT
NAME    := rex-wine
VERSION := $(shell sed -n 's/^Version:[[:space:]]*//p' rex-wine.spec)

PREFIX  ?= /usr
BINDIR  ?= $(PREFIX)/bin
LIBDIR  ?= $(PREFIX)/lib64
DATADIR ?= $(PREFIX)/share
DESTDIR ?=

CC      := x86_64-w64-mingw32-gcc
WINDRES := x86_64-w64-mingw32-windres
CFLAGS  ?= -O2 -Wall -Werror

BUILD   := build
HELPERS := $(BUILD)/rex-bridge.exe $(BUILD)/normaliz.dll $(BUILD)/icu.dll

.PHONY: all clean install check lint dist srpm rpm

all: $(HELPERS) $(BUILD)/rex-wine

$(BUILD):
	mkdir -p $@

$(BUILD)/rex-bridge.exe: src/bridge.c | $(BUILD)
	$(CC) $(CFLAGS) -o $@ $< -lws2_32 -ladvapi32 -lshell32

$(BUILD)/normaliz.def: | $(BUILD)
	printf 'EXPORTS\nIdnToAscii=shim_IdnToAscii\nIdnToUnicode=shim_IdnToUnicode\n' >$@

$(BUILD)/normaliz.dll: src/unmaximize.c $(BUILD)/normaliz.def
	$(CC) $(CFLAGS) -shared -o $@ $^ -luser32

# x86_64 __cdecl exports are undecorated: Rex imports them by these names.
$(BUILD)/icu.dll: src/icu.c | $(BUILD)
	$(CC) $(CFLAGS) -shared -o $@ $<

$(BUILD)/rex-wine: bin/rex-wine rex-wine.spec | $(BUILD)
	sed -e 's|@LIBDIR@|$(LIBDIR)|g' -e 's|@DATADIR@|$(DATADIR)|g' -e 's|@VERSION@|$(VERSION)|g' $< >$@
	chmod 755 $@

install: all
	install -Dm755 $(BUILD)/rex-wine $(DESTDIR)$(BINDIR)/rex-wine
	install -Dm644 -t $(DESTDIR)$(LIBDIR)/rex-wine $(HELPERS)
	install -Dm644 share/initial-config.ini $(DESTDIR)$(DATADIR)/rex-wine/initial-config.ini
	install -Dm644 share/rex-wine.desktop $(DESTDIR)$(DATADIR)/applications/rex-wine.desktop

# Wine smoke tests of the helpers and tests of the launcher's subcommands.
# REX_WINE_BIN/REX_WINE_LIBDIR select an installed copy (CI tests the RPM).
check: all
	tests/run.sh

lint:
	shellcheck bin/rex-wine tests/run.sh tests/fake-rex
	desktop-file-validate share/rex-wine.desktop

dist: | $(BUILD)
	git archive --format=tar.gz --prefix=$(NAME)-fedora-$(VERSION)/ -o $(BUILD)/$(NAME)-fedora-$(VERSION).tar.gz HEAD

srpm: dist
	rpmbuild -bs --define "_sourcedir $(CURDIR)/$(BUILD)" --define "_srcrpmdir $(or $(outdir),$(CURDIR)/$(BUILD))" rex-wine.spec

rpm: dist
	rpmbuild -ba --define "_sourcedir $(CURDIR)/$(BUILD)" --define "_topdir $(CURDIR)/$(BUILD)/rpmbuild" rex-wine.spec

clean:
	rm -rf $(BUILD)
