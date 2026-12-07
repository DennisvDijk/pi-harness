{ config, lib, pkgs, ... }:
let
  cfg = config.programs.pi-harness;
  node = pkgs.nodejs_22 or pkgs.nodejs;
in {
  options.programs.pi-harness = {
    enable = lib.mkEnableOption "Pi trust harness";
    profile = lib.mkOption {
      type = lib.types.enum [ "home" "work" "shed" ];
      default = "home";
      description = "Which profile directory and model policy to use. Work and personal must not share one.";
    };
    sandbox = lib.mkOption {
      type = lib.types.enum [ "srt" "bwrap" "container" "colima" "sbx" "openshell" ];
      default = "srt";
    };
    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = null;
      description = "Set to inputs.pi-harness.packages.\${system}.default.";
    };
  };
  config = lib.mkIf cfg.enable {
    # Scanners and runtimes come from nixpkgs. srt stays an npm install (integrity pin in versions.env)
    # because it is not a nixpkgs package; ./install.sh still installs it when it is missing.
    home.packages = [
      pkgs.git
      pkgs.jq
      pkgs.ripgrep
      node
      pkgs.python3
      pkgs.shellcheck
      pkgs.gitleaks
      pkgs.semgrep
      pkgs.openssh
      pkgs.just
    ]
    ++ lib.optional (pkgs ? gum) pkgs.gum
    ++ lib.optional (pkgs ? delta) pkgs.delta
    ++ lib.optional (pkgs ? lefthook) pkgs.lefthook
    ++ lib.optional (pkgs ? shfmt) pkgs.shfmt
    ++ lib.optional (pkgs ? glow) pkgs.glow
    ++ lib.optional (pkgs ? ntfy-sh) pkgs.ntfy-sh
    ++ lib.optional (pkgs ? osv-scanner) pkgs.osv-scanner
    ++ lib.optionals (cfg.sandbox == "srt" || cfg.sandbox == "bwrap") (
      lib.optional pkgs.stdenv.isLinux pkgs.bubblewrap
      ++ lib.optional (pkgs ? socat) pkgs.socat
    )
    ++ lib.optionals (cfg.sandbox == "colima" || cfg.sandbox == "container") (
      lib.optional (pkgs ? docker-client) pkgs.docker-client
    )
    ++ lib.optional (cfg.sandbox == "colima" && pkgs.stdenv.isDarwin && pkgs ? colima) pkgs.colima
    ++ lib.optional (cfg.package != null) cfg.package;
    home.sessionVariables = {
      PI_PROFILE = cfg.profile;
      PI_SANDBOX = cfg.sandbox;
      PI_CODING_AGENT_DIR = "$HOME/.pi/profiles/${cfg.profile}/agent";
      PI_CODING_AGENT_SESSION_DIR = "$HOME/.pi/profiles/${cfg.profile}/sessions";
      PI_HARNESS_STATE_DIR = "$HOME/.local/state/pi-harness";
      PI_PROFILE_FILE = "$HOME/.pi/profiles/${cfg.profile}/profile.json";
      PI_SANDBOX_FILE = "$HOME/.pi/profiles/${cfg.profile}/sandbox.json";
      PI_HARNESS_NIX = "1";
    } // lib.optionalAttrs (cfg.package != null) {
      HARNESS_SHARE = "${cfg.package}/share/pi-harness";
      HARNESS_CORE_DIR = "${cfg.package}/share/pi-harness/core";
    };
  };
}
