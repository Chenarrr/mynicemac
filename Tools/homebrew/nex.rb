# Homebrew cask for Nex. Copy to Casks/nex.rb in a tap repo named
# NexDevKRD/homebrew-nex, then:  brew install --cask NexDevKRD/nex/nex
# Tools/release.sh prints the version and sha256 to paste below.
# Needs the release assets to be publicly downloadable.
cask "nex" do
  version "0.23.5"
  sha256 "REPLACE_WITH_SHA256_FROM_RELEASE"

  url "https://github.com/NexDevKRD/mynicemac/releases/download/v#{version}/Nex-#{version}.dmg"
  name "Nex"
  desc "Menu bar utility replacing a dozen paid Mac apps"
  homepage "https://github.com/NexDevKRD/mynicemac"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64

  app "Nex.app"

  zap trash: [
    "~/Library/Preferences/com.nex.app.plist",
    "~/Library/Application Support/com.nex.app",
    "~/Library/Caches/com.nex.app",
  ]
end
