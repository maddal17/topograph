.PHONY: build test install run clean release macos-build macos-test macos-install macos-run macos-clean macos-release

build: macos-build
test: macos-test
install: macos-install
run: macos-run
clean: macos-clean
release: macos-release

macos-build:
	@$(MAKE) -C macos build

macos-test:
	@$(MAKE) -C macos test

macos-install:
	@$(MAKE) -C macos install

macos-run:
	@$(MAKE) -C macos run

macos-clean:
	@$(MAKE) -C macos clean

macos-release:
	@$(MAKE) -C macos release
