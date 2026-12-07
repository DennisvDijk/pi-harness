{
  description = "Pi trust harness";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" "x86_64-darwin" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f (import nixpkgs { inherit system; }));
    in {
      packages = forAll (pkgs: {
        default = pkgs.callPackage ./nix/package.nix { };
        pi-harness = pkgs.callPackage ./nix/package.nix { };
      });
      homeManagerModules.default = import ./nix/hm-module.nix;
      devShells = forAll (pkgs: {
        default = pkgs.mkShell {
          packages = with pkgs; [
            git jq ripgrep nodejs python3 python3Packages.pytest
            shellcheck bubblewrap socat openssh gitleaks semgrep just
          ];
        };
      });
      checks = forAll (pkgs: {
        selftest = pkgs.stdenvNoCC.mkDerivation {
          name = "pi-harness-selftest";
          src = ./.;
          dontBuild = true;
          doCheck = true;
          nativeCheckInputs = [
            pkgs.bash
            pkgs.git
            pkgs.jq
            pkgs.python3
            pkgs.python3Packages.pytest
            pkgs.openssh
            pkgs.nodejs
            pkgs.shellcheck
            pkgs.bubblewrap
          ];
          checkPhase = ''
            export HOME=$TMPDIR/home
            mkdir -p "$HOME"
            export PI_HARNESS_STATE_DIR=$TMPDIR/state
            export SKIP_E2E=1
            export SKIP_CONTAINER_TESTS=1
            bash selftest.sh ./core
          '';
          installPhase = "mkdir -p $out; touch $out/ok";
        };
      });
    };
}
