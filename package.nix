{
  lib,
  swiftPackages,
  # Install `sek` as a short alias of `secure-enclave-key`.
  shortAlias ? true,
}:

let
  inherit (swiftPackages) stdenv swift swift-argument-parser;
in
assert lib.assertMsg (lib.versionAtLeast swift.version "6")
  "secure-enclave-key needs Swift 6 or newer; this nixpkgs ships Swift ${swift.version}.";
stdenv.mkDerivation {
  pname = "secure-enclave-key";
  version = "0.3.1";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = ./Sources;
  };

  strictDeps = true;

  nativeBuildInputs = [ swift ];

  # Call swiftc directly: nixpkgs' swiftpm is not always in the binary cache, and
  # building it from source would dominate every install.
  buildPhase = ''
    runHook preBuild

    swiftFlags=(-O -wmo -swift-version 6
      -target "${stdenv.hostPlatform.darwinArch}-apple-macosx${stdenv.hostPlatform.darwinMinVersion}"
      -module-cache-path "$NIX_BUILD_TOP/module-cache")

    mkdir build
    # nixpkgs ships ArgumentParser only as a dylib without a module, so build it
    # statically from the same source to keep the runtime closure free of it.
    shopt -s globstar
    parser=${swift-argument-parser.src}/Sources
    swiftc "''${swiftFlags[@]}" -parse-as-library -module-name ArgumentParserToolInfo \
      -emit-module -emit-module-path build/ArgumentParserToolInfo.swiftmodule \
      -emit-library -static -o build/libArgumentParserToolInfo.a \
      "$parser"/ArgumentParserToolInfo/**/*.swift
    swiftc "''${swiftFlags[@]}" -parse-as-library -module-name ArgumentParser -I build \
      -emit-module -emit-module-path build/ArgumentParser.swiftmodule \
      -emit-library -static -o build/libArgumentParser.a \
      "$parser"/ArgumentParser/**/*.swift

    swiftc "''${swiftFlags[@]}" -parse-as-library -module-name SecureEnclaveKey \
      -emit-module -emit-module-path build/SecureEnclaveKey.swiftmodule \
      -emit-library -static -o build/libSecureEnclaveKey.a \
      Sources/SecureEnclaveKey/*.swift

    build_executable() {
      swiftc "''${swiftFlags[@]}" "''${@:3}" -module-name "$2" -I build -L build \
        -lSecureEnclaveKey -lArgumentParser -lArgumentParserToolInfo \
        -framework Security -framework SystemConfiguration \
        -o "build/$1" Sources/"$2"/*.swift
    }
    build_executable secure-enclave-key SecureEnclaveKeyCLI -parse-as-library
    build_executable secure-enclave-key-git-sign SecureEnclaveKeyGitSign

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 -t "$out/bin" build/secure-enclave-key build/secure-enclave-key-git-sign
  ''
  + lib.optionalString shortAlias ''
    ln -s secure-enclave-key "$out/bin/sek"
  ''
  + ''
    runHook postInstall
  '';

  meta = {
    description = "Secure Enclave-backed SSH and Git signing helper for macOS";
    homepage = "https://github.com/x-ryoppippi/secure-enclave-key";
    license = lib.licenses.mit;
    mainProgram = "secure-enclave-key";
    maintainers = [ lib.maintainers.ryoppippi ];
    platforms = lib.platforms.darwin;
  };
}
