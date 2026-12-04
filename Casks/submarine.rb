cask "submarine" do
  version "1.0.0"
  sha256 "b87709a318d7e608ee8761540b495c47a5d16fb59f6029a30dd0f51218170d46"

  url "https://github.com/YasirKhan36/Submarine/releases/download/v#{version}/Submarine-v#{version}-macos-universal.zip"
  name "Submarine"
  desc "Menu-bar to-do list and idea keeper shaped like a small sea"
  homepage "https://github.com/YasirKhan36/Submarine"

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
