class Delsafe < Formula
  desc "Modern systems programming language with Pascal readability, ownership safety, and FPC/C99 backends"
  homepage "https://github.com/affonsoelias/DelSafe"
  version "0.7.0"
  license "MIT"

  on_macos do
    if Hardware::CPU.arm?
      url "https://github.com/affonsoelias/delsafe/releases/download/v0.7.0/delsafe-v0.7.0-macos-aarch64.tar.gz"
      sha256 "06696523cc3caaedd55b31b267eb936639e2175726dd52913b1a1bd25e505167"
    else
      url "https://github.com/affonsoelias/delsafe/releases/download/v0.7.0/delsafe-v0.7.0-macos-x86_64.tar.gz"
      sha256 "REPLACE_WITH_MACOS_X86_64_SHA256"
    end
  end

  on_linux do
    if Hardware::CPU.intel?
      url "https://github.com/affonsoelias/delsafe/releases/download/v0.7.0/delsafe-v0.7.0-linux-x86_64.tar.gz"
      sha256 "e79257aff4f62f3c1a1ec5ad84f3154ea1f6f4eb047a8f502c68675a2313ab30"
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
