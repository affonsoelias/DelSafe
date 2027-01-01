class Delsafe < Formula
  desc "Modern systems programming language with Pascal readability, ownership safety, and FPC/C99 backends"
  homepage "https://github.com/affonsoelias/DelSafe"
  version "0.7.1"
  license "MIT"

  on_macos do
    if Hardware::CPU.arm?
      url "https://github.com/affonsoelias/delsafe/releases/download/v0.7.1/delsafe-v0.7.1-macos-aarch64.tar.gz"
      sha256 "a490e0e85ea4f3667ca2ac432e547d01fa6be010a7356c0ef187588c8c268d14"
    else
      url "https://github.com/affonsoelias/delsafe/releases/download/v0.7.1/delsafe-v0.7.1-macos-x86_64.tar.gz"
      sha256 "REPLACE_WITH_MACOS_X86_64_SHA256"
    end
  end

  on_linux do
    if Hardware::CPU.intel?
      url "https://github.com/affonsoelias/delsafe/releases/download/v0.7.1/delsafe-v0.7.1-linux-x86_64.tar.gz"
      sha256 "4827ef03503eb82141cbadee217f5e20537a89ab2636043b4137f6af1530673f"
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
