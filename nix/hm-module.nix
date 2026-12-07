{ config, lib, ... }:
let
  cfg = config.programs.pi-harness;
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
    home.packages = lib.optional (cfg.package != null) cfg.package;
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
