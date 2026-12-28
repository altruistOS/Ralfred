cask "ralfred" do
  version "0.1.2"
  sha256 "db546c7902f68c2f6522d880b464ceb1d4b521d04c4958ced0d965e1ee8e8124"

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
