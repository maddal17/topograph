.PHONY: build test install run clean

build:
	@bash Scripts/build.sh

test: build

install: build
	@if [ -w "/Applications" ]; then \
		rm -rf "/Applications/PlantUML Studio.app"; \
		cp -R dist/PlantUMLStudio.app "/Applications/PlantUML Studio.app"; \
		echo "Installed to /Applications/PlantUML Studio.app"; \
	else \
		mkdir -p "$(HOME)/Applications"; \
		rm -rf "$(HOME)/Applications/PlantUML Studio.app"; \
		cp -R dist/PlantUMLStudio.app "$(HOME)/Applications/PlantUML Studio.app"; \
		echo "Installed to $(HOME)/Applications/PlantUML Studio.app"; \
	fi

run: build
	@open dist/PlantUMLStudio.app

clean:
	@rm -rf .build dist
