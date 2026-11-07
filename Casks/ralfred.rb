cask "ralfred" do
  version "0.1.1"
  sha256 "7629626e87e6c9c39b24e7ccf52b734cef34895c3e9cd0712817170bf7b8cae3"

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
