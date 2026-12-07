cask "submarine" do
  version "1.0.2"
  sha256 "d743d07fe9fc858ccee9eb2d08c31961e2a16635f8357dff6e876c6a74ab8a67"

  url "https://github.com/YasirKhan36/Submarine/releases/download/v#{version}/Submarine-v#{version}-macos-universal.zip"
  name "Submarine"
  desc "Menu-bar to-do list and idea keeper shaped like a small sea"
  homepage "https://github.com/YasirKhan36/Submarine"
  auto_updates true

  depends_on macos: ">= :sonoma"

  app "Submarine.app"

  uninstall quit: "local.submarine"

  zap trash: [
    "~/Library/Application Support/Submarine",
    "~/Library/Preferences/local.submarine.plist",
  ]

  caveats <<~EOS
    Submarine is open-source and ad-hoc signed rather than notarized with Apple.
    If macOS blocks the app, dismiss the alert and go to
    System Settings → Privacy & Security → Open Anyway, then confirm Open.
  EOS
end
