cask "cadgoose" do
  version "1.84"
  sha256 "cc296323f19701fb8a8d7458b8134f97719db15e12960c5090f6be9022a0cca8"

  url "https://github.com/ztomer/CadGoose/releases/download/v#{version}/CadGoose-v#{version}.dmg"
  name "CadGoose"
  desc "Agentic overlay companion with multi-goose support and AI chat"
  homepage "https://github.com/ztomer/CadGoose"

  depends_on arch: :arm64
  depends_on macos: :tahoe

  app "CadGoose.app"

  postflight_steps do
    run "/usr/bin/xattr", args: ["-rd", "com.apple.quarantine", "{{appdir}}/CadGoose.app"]
  end

  uninstall quit: "com.desktoppad.CadGoose"

  zap trash: [
    "~/Library/Application Support/CadGoose",
    "~/Library/Logs/CadGoose",
    "~/Library/Preferences/com.desktoppad.CadGoose.plist",
  ]
end
