cask "apps-in-drive" do
  version "VERSION"
  sha256 "SHA256"

  url "https://github.com/grintzdel/apps-in-drive/releases/download/v#{version}/Apps-in-Drive-#{version}.zip"
  name "Apps in Drive"
  desc "Run big apps whose files stay on a cloud drive"
  homepage "https://github.com/grintzdel/apps-in-drive"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: ">= :sequoia"
  depends_on formula: "rclone"

  app "Apps in Drive.app"
  binary "#{appdir}/Apps in Drive.app/Contents/Resources/apps-in-drive"

  zap trash: "~/Library/Application Support/apps-in-drive"
end
