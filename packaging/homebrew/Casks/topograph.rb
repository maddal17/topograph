cask "topograph" do
  version "2.0.0"
  sha256 "REPLACE_WITH_RELEASE_ZIP_SHA256"

  url "https://github.com/maddal17/topograph/releases/download/v#{version}/Topograph-#{version}-macos-arm64.zip"
  name "Topograph"
  desc "Native macOS systems & process drafting studio (PlantUML, Mermaid, BPMN 2.0, SQL/DBML, OpenAPI, Markdown)"
  homepage "https://github.com/maddal17/topograph"

  depends_on macos: ">= :sonoma"
  depends_on formula: "openjdk"
  depends_on formula: "plantuml"

  app "Topograph.app"
  binary "#{appdir}/Topograph.app/Contents/MacOS/topograph"

  zap trash: [
    "~/Library/Application Support/Topograph",
    "~/Library/Preferences/com.topograph.app.plist",
  ]

  caveats <<~EOS
    Topograph is currently ad-hoc signed (not Apple-notarized).
    If macOS Gatekeeper blocks the first launch, run:
      xattr -dr com.apple.quarantine "/Applications/Topograph.app"
  EOS
end
