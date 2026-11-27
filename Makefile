.PHONY: macos-build macos-test macos-install macos-run macos-clean windows-test windows-build windows-publish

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

windows-test:
	@dotnet test windows/Topograph.sln

windows-build:
	@dotnet build windows/Topograph.sln -c Release

windows-publish:
	@rm -rf windows/dist/Topograph-win-x64 windows/dist/Topograph-win-x64.zip
	@dotnet publish windows/src/Topograph.App/Topograph.App.csproj -c Release -r win-x64 --self-contained true -o windows/dist/Topograph-win-x64
	@dotnet publish windows/src/Topograph.Cli/Topograph.Cli.csproj -c Release -r win-x64 --self-contained true -o windows/dist/Topograph-win-x64
	@mkdir -p windows/dist/Topograph-win-x64/Resources
	@if [ -f "/opt/homebrew/opt/plantuml/libexec/plantuml.jar" ]; then cp "/opt/homebrew/opt/plantuml/libexec/plantuml.jar" windows/dist/Topograph-win-x64/Resources/plantuml.jar; fi
	@cd windows/dist && zip -qr Topograph-win-x64.zip Topograph-win-x64
	@echo "Published Windows bundle to windows/dist/Topograph-win-x64.zip"
