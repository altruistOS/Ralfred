cask "ralfred" do
  version "0.1.2"
  sha256 "c76cb457a604139062b76f2fda279fcc8566a93ee14527bdfa80725254d0ef50"

  url "https://github.com/altruistOS/Ralfred/releases/download/v#{version}/Ralfred-#{version}.dmg"
  name "Ralfred"
  desc "Alfred-style launcher for macOS — clean-room Rust + React reimplementation"
  homepage "https://github.com/altruistOS/Ralfred"

  livecheck do
    url :url
    strategy :github_latest
  end

  app "Ralfred.app"

  zap trash: "~/Library/Application Support/ralfred"
end
