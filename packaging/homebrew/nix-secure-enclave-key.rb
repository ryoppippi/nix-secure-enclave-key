class NixSecureEnclaveKey < Formula
  desc "Secure Enclave-backed SSH and Git signing helper for macOS"
  homepage "https://github.com/x-ryoppippi/nix-secure-enclave-key"
  url "https://github.com/x-ryoppippi/nix-secure-enclave-key/releases/download/v@VERSION@/nix-secure-enclave-key-v@VERSION@-macos-arm64.tar.gz"
  sha256 "@SHA256@"
  license "MIT"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  def install
    bin.install "nix-secure-enclave-key", "nix-secure-enclave-key-git-sign"
  end

  test do
    assert_match "Secure Enclave", shell_output("#{bin}/nix-secure-enclave-key --help")
  end
end
