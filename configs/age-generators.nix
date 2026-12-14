{
  config,
  lib,
  ...
}:
let
  inherit (lib) mkOption types;

  generatorSubmodule =
    self:
    let
      inherit (self.config._module.args) name;
    in
    {
      options = {
        file = mkOption {
          type = types.str;
          default = "${config.networking.hostName}/${name}.age";
          description = "Path of the generated .age file relative to secrets/.";
        };
        type = mkOption {
          type = types.enum [
            "random"
            "hex"
            "base64"
            "script"
          ];
          default = "random";
          description = "Generation method for the offline generator.";
        };
        length = mkOption {
          type = types.ints.positive;
          default = 64;
          description = "Length (characters for random, bytes for hex/base64).";
        };
        charset = mkOption {
          type = types.str;
          default = "A-Za-z0-9";
          description = "Character set specification when type = 'random'.";
        };
        prefix = mkOption {
          type = types.str;
          default = "";
          description = "Static prefix prepended to generated secret.";
        };
        suffix = mkOption {
          type = types.str;
          default = "";
          description = "Static suffix appended to generated secret.";
        };
        script = mkOption {
          type = types.str;
          default = "";
          description = "Bash script for type = 'script'. Writes the plaintext secret to OUT_FILE.";
        };
        packages = mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "Nixpkgs attribute names added via nix shell when running type = 'script'.";
        };
        stateful = mkOption {
          type = types.bool;
          default = false;
          description = "If true, --all rotation skips this secret unless explicitly named or --include-stateful is passed.";
        };
        description = mkOption {
          type = types.str;
          default = "";
          description = "Human-readable description of the secret and rotation impact.";
        };
      };
    };
in
{
  options.age.generators = mkOption {
    type = types.attrsOf (types.submodule generatorSubmodule);
    default = { };
    description = "Declarative offline generator definitions for .age files managed by scripts/secrets-tool.py.";
  };

  config.age.generators."server/masterSeed" = {
    file = "server/masterSeed.age";
    type = "hex";
    length = 64;
    stateful = false;
    description = "Master seed for on-host derived secrets on servers (jonquille, cyclamen, lilas).";
  };
}
