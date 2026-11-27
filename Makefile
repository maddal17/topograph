.PHONY: build test install run clean

build:
	@bash Scripts/build.sh

test: build

install: build
	@if [ -w "/Applications" ]; then \
		APP_DST="/Applications/PlantUML Studio.app"; \
	else \
		mkdir -p "$(HOME)/Applications"; \
		APP_DST="$(HOME)/Applications/PlantUML Studio.app"; \
	fi; \
	rm -rf "$$APP_DST"; \
	cp -R dist/PlantUMLStudio.app "$$APP_DST"; \
	echo "Installed to $$APP_DST"; \
	if [ -w "/opt/homebrew/bin" ]; then \
		CLI_DST="/opt/homebrew/bin/plantuml-studio"; \
	elif [ -w "/usr/local/bin" ]; then \
		CLI_DST="/usr/local/bin/plantuml-studio"; \
	else \
		mkdir -p "$(HOME)/.local/bin"; \
		CLI_DST="$(HOME)/.local/bin/plantuml-studio"; \
	fi; \
	ln -sf "$$APP_DST/Contents/MacOS/plantuml-studio" "$$CLI_DST"; \
	echo "Installed CLI symlink to $$CLI_DST"

run: build
	@open dist/PlantUMLStudio.app

clean:
	@rm -rf .build dist
