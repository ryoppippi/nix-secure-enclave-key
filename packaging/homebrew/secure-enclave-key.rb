class SecureEnclaveKey < Formula
  desc "Secure Enclave-backed SSH and Git signing helper for macOS"
  homepage "https://github.com/x-ryoppippi/secure-enclave-key"
  url "https://github.com/x-ryoppippi/secure-enclave-key/releases/download/v@VERSION@/secure-enclave-key-v@VERSION@-macos-arm64.tar.gz"
  sha256 "@SHA256@"
  license "MIT"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  def install
    bin.install "secure-enclave-key", "secure-enclave-key-git-sign"
    bin.install_symlink "secure-enclave-key" => "sek"
  end

  test do
    assert_match "Secure Enclave", shell_output("#{bin}/secure-enclave-key --help")
  end
end
