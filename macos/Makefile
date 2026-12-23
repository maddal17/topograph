.PHONY: build test install run clean release

build:
	@bash Scripts/build.sh

release:
	@bash Scripts/package-release.sh

test: build

install: build
	@if [ -w "/Applications" ]; then \
		APP_DST="/Applications/Topograph.app"; \
	else \
		mkdir -p "$(HOME)/Applications"; \
		APP_DST="$(HOME)/Applications/Topograph.app"; \
	fi; \
	rm -rf "$$APP_DST"; \
	cp -R dist/Topograph.app "$$APP_DST"; \
	echo "Installed to $$APP_DST"; \
	if [ -w "/opt/homebrew/bin" ]; then \
		CLI_DST="/opt/homebrew/bin/topograph"; \
	elif [ -w "/usr/local/bin" ]; then \
		CLI_DST="/usr/local/bin/topograph"; \
	else \
		mkdir -p "$(HOME)/.local/bin"; \
		CLI_DST="$(HOME)/.local/bin/topograph"; \
	fi; \
	ln -sf "$$APP_DST/Contents/MacOS/topograph" "$$CLI_DST"; \
	echo "Installed CLI symlink to $$CLI_DST"

run: build
	@open dist/Topograph.app

clean:
	@rm -rf .build dist
