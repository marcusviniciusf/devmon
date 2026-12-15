# Homebrew cask for DevMon. The release workflow rewrites `version` and `sha256` on every tag.
#   brew tap marcusviniciusf/devmon https://github.com/marcusviniciusf/devmon
#   brew install --cask devmon
cask "devmon" do
  version "0.1.0"
  sha256 "45d55b53ead2ea92509e00d135e29f383bb610ad3c2a907d8bd517ed3d126a38"

  url "https://github.com/marcusviniciusf/devmon/releases/download/v#{version}/DevMon.zip"
  name "DevMon"
  desc "Menu bar monitor for developer Macs with process, port and cache cleanup"
  homepage "https://github.com/marcusviniciusf/devmon"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "DevMon.app"

  # DevMon is ad-hoc signed, not notarized. Clear the quarantine flag so Gatekeeper lets it open.
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/DevMon.app"], must_succeed: false
  end

  uninstall quit: "dev.local.devmon"

  zap trash: [
    "~/Library/Application Support/DevMon",
    "~/Library/Preferences/dev.local.devmon.plist",
  ]
end
