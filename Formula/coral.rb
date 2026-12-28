class Coral < Formula
  desc "Answers the connection alerts of the LuLu firewall"
  homepage "https://github.com/Aureuma/coral"
  url "https://github.com/Aureuma/coral/releases/download/v0.6.0/coral-0.6.0-source.tar.gz"
  sha256 "829abe3354489f3abdbc0b8622e30ccc8056f4a1dfb14196ca133b9ffb115e7d"
  license "MIT"

  depends_on xcode: ["27.3", :build]
  depends_on arch: :arm64
  depends_on macos: :golden_gate

  deny_network_access!

  def fetch
    # SwiftPM's own sandbox cannot nest inside Homebrew's, which confines the whole process.
    system "swift", "package", "--disable-sandbox", "--only-use-versions-from-resolved-file", "resolve"
  end

  def install
    # Swift Build runs compile jobs without the environment Homebrew's compiler shims need.
    ENV.delete("CC")
    ENV.delete("CXX")
    system "swift", "build", "--disable-sandbox", "--only-use-versions-from-resolved-file",
           "--product", "coral", *std_swift_args
    bin.install ".build/release/coral"
  end

  def caveats
    <<~EOS
      Coral stays off until you run `coral listen on`.
      `coral install` puts Coral.app in /Applications. An older copy in ~/Applications
      is moved there.

      Set it up:
        brew install aureuma/coral/coral
        coral install
        coral permission
        coral listen on

      Update:
        brew upgrade coral
        coral install

      Remove:
        coral uninstall
        brew uninstall coral
    EOS
  end

  test do
    assert_equal "coral #{version}", shell_output("#{bin}/coral --version").strip
    assert_match "Ask for the access Coral needs", shell_output("#{bin}/coral permission --help")
    assert_match "Switch Coral on so it presses buttons.", shell_output("#{bin}/coral listen on --help")

    (testpath/"policy.toml").write "on_undecided = \"leave\"\n"
    assert_match "on_undecided = \"leave\"", shell_output("#{bin}/coral policy check #{testpath}/policy.toml")
  end
end
