{
  description = "Settings application for the COSMIC desktop environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    utils.url = "github:numtide/flake-utils";
    crane.url = "github:ipetkov/crane";
    fenix = {
      url = "github:nix-community/fenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, utils, crane, fenix }:
    utils.lib.eachSystem [ "x86_64-linux" "aarch64-linux" ] (system:
      let
        pkgs = import nixpkgs { inherit system; };

        runtimeDependencies = with pkgs; [
        wayland
        # libglvnd # For libEGL
        vulkan-loader
        ];

        # The package build. It cannot see `../cosmic-bg`, so the
        # cosmic-bg-config patch and the cosmic-bg-dynamic dependency in
        # Cargo.toml have to point at the git fork for it.
        craneLib = (crane.mkLib pkgs).overrideToolchain fenix.packages.${system}.stable.toolchain;
        pkgDef = {
          inherit (craneLib.crateNameFromCargoToml { cargoToml = ./cosmic-settings/Cargo.toml; }) pname version;
          # Not `cleanCargoSource`: the build and install need the
          # translations, resources and icons too.
          src = pkgs.lib.cleanSource ./.;
          strictDeps = true;
          nativeBuildInputs = with pkgs; [
            just
            pkg-config
            libcosmicAppHook
            rustPlatform.bindgenHook
          ];
          buildInputs = with pkgs; [
            systemdMinimal
            libxkbcommon
            freetype
            fontconfig
            expat
            libinput
            libpulseaudio
            pipewire
            dav1d
            libheif
          ];
        };

        cargoArtifacts = craneLib.buildDepsOnly pkgDef;
        cosmic-settings = craneLib.buildPackage (pkgDef // {
          inherit cargoArtifacts;
          installPhaseCommand = ''
            just prefix=$out install
          '';
        });

      in {
        packages.default = cosmic-settings;

        checks = {
          inherit cosmic-settings;
        };

        devShells.default = with pkgs; mkShell rec {
          nativeBuildInputs = with pkgs; [
            just
            pkg-config
          ];

          buildInputs = with pkgs; [
            clang
            cargo
            rustc
            rustfmt
            clippy
            systemdMinimal
            bashInteractive
            libxkbcommon
            freetype
            fontconfig
            expat
            lld
            desktop-file-utils
            stdenv.cc.cc.lib
            libinput
            libpulseaudio.dev
            pipewire.dev
            dav1d
            libheif
          ];

          RUST_SRC_PATH = rustPlatform.rustLibSrc;
          RUSTFLAGS = "-C link-arg=-Wl,-rpath,${pkgs.lib.makeLibraryPath runtimeDependencies}";
          LIBCLANG_PATH = "${llvmPackages.libclang.lib}/lib";
          LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath buildInputs;
        };
      }
    );

  nixConfig = {
    # Cache for the Rust toolchain in fenix
    extra-substituters = [ "https://nix-community.cachix.org" ];
    extra-trusted-public-keys = [ "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs=" ];
  };
}
