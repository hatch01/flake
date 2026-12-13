{
  inputs,
  lib,
  ...
}:
let
  defaultUsername = "eymeric";
  stateVersion = "24.05";
  base_domain_name = "onyx.ovh";

  secretsPath = ../secrets;

  mkSystem = systems: {
    nixosConfigurations = builtins.mapAttrs (
      name: value:
      let
        isStable = value.stable or false;
        mobileModules = lib.optionals (value ? mobileDevice) [
          {
            imports = (import "${inputs.mobile-nixos}/modules/module-list.nix") ++ [
              "${inputs.mobile-nixos}/devices/${value.mobileDevice}"
            ];
          }
        ];
      in
      (if isStable then inputs.nixpkgs-stable else inputs.nixpkgs).lib.nixosSystem {
        system = value.system;
        modules =
          mobileModules
          ++ (value.modules isStable)
          ++ [
            ./${name}
            ./${name}/hardware-configuration.nix
            {
              config.networking = {
                hostName = name;
                domain = name;
              };
            }
          ];
        specialArgs = rec {
          inherit
            inputs
            stateVersion
            base_domain_name
            ;
          username = value.username or defaultUsername;
          mkSecrets = builtins.mapAttrs (
            secretName: secretValue:
            lib.removeAttrs secretValue [ "root" ]
            // {
              file = "${secretsPath}/${if (secretValue.root or false) then "" else "${name}/"}${secretName}.age";
            }
          );
          mkSecret = secretName: other: mkSecrets { ${secretName} = other; };
          stable = isStable;
          system = value.system;
          inherit systems;
          hostNames = lib.attrNames systems;
        }
        // (value.specialArgs or { });
      }
    ) systems;
  };

  nixos =
    stable: with inputs; [
      ../configs/common.nix
      disko.nixosModules.disko
      (if stable then home-manager-stable else home-manager).nixosModules.home-manager
      agenix.nixosModules.default
      nix-index-database.nixosModules.nix-index
      impermanence.nixosModules.impermanence
    ];

  server = stable: [ ../configs/server.nix ] ++ (nixos stable);
  desktop =
    desktopOptions: stable: [ (import ../configs/desktop.nix desktopOptions) ] ++ (nixos stable);

  standardSystems = mkSystem {
    tulipe = {
      system = "x86_64-linux";
      modules = desktop { };
      specialArgs = { inherit inputs; };
    };
    lotus = {
      system = "x86_64-linux";
      modules = server;
      specialArgs = { inherit inputs; };
    };

    jonquille = {
      system = "x86_64-linux";
      modules = server;
      specialArgs = { inherit inputs; };
    };
    cyclamen = {
      system = "x86_64-linux";
      modules = server;
      stable = true;
      specialArgs = { inherit inputs; };
    };
    lilas = {
      system = "aarch64-linux";
      modules = server;
      stable = true;
      specialArgs = { inherit inputs; };
    };
    lavande = {
      system = "aarch64-linux";
      username = "alice";
      mobileDevice = "samsung-c1s";
      modules = desktop { workstationApps = false; };
    };
  };
in
{
  flake.nixosConfigurations = standardSystems.nixosConfigurations;

  perSystem =
    { system, ... }:
    lib.optionalAttrs (system == "aarch64-linux") {
      packages = {
        c1s-image = standardSystems.nixosConfigurations.lavande.config.mobile.outputs.default;
        c1s-boot-image =
          standardSystems.nixosConfigurations.lavande.config.mobile.outputs.android.android-bootimg;
      };
    };
}
