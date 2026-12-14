class Delsafe < Formula
  desc "Modern systems programming language with Pascal readability, ownership safety, and FPC/C99 backends"
  homepage "https://github.com/affonsoelias/DelSafe"
  version "0.6.0"
  license "MIT"

  on_macos do
    if Hardware::CPU.arm?
      url "https://github.com/affonsoelias/delsafe/releases/download/v0.6.0/delsafe-v0.6.0-macos-aarch64.tar.gz"
      sha256 "REPLACE_WITH_MACOS_AARCH64_SHA256"
    else
      url "https://github.com/affonsoelias/delsafe/releases/download/v0.6.0/delsafe-v0.6.0-macos-x86_64.tar.gz"
      sha256 "REPLACE_WITH_MACOS_X86_64_SHA256"
    end
  end

  on_linux do
    if Hardware::CPU.intel?
      url "https://github.com/affonsoelias/delsafe/releases/download/v0.6.0/delsafe-v0.6.0-linux-x86_64.tar.gz"
      sha256 "REPLACE_WITH_LINUX_X86_64_SHA256"
    end
  end

  def install
    libexec.install "bin", "std"
    bin.install_symlink libexec/"bin/delsafec"
    doc.install "README.md" if File.exist?("README.md")
    doc.install "CHANGELOG.md" if File.exist?("CHANGELOG.md")
    prefix.install "LICENSE" if File.exist?("LICENSE")
  end

  test do
    system "#{bin}/delsafec", "--version"
  end
end
