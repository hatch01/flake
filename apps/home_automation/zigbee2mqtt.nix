{
  lib,
  config,
  base_domain_name,
  mkSecrets,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkOption
    mkIf
    types
    ;

  mqttUsers = {
    zigbee2mqtt = {
      passwordFile = config.age.derived."zigbee2mqtt/zigbee2mqtt".path;
      acl = [
        "readwrite zigbee2mqtt/#"
        "readwrite homeassistant/#"
      ];
    };
    homeassistant = {
      passwordFile = config.age.secrets."zigbee2mqtt/homeassistant".path;
      acl = [
        "readwrite zigbee2mqtt/#"
        "readwrite homeassistant/#"
      ];
    };
  };
in
{
  options = {
    zigbee2mqtt = {
      enable = mkEnableOption "enable zigbee2mqtt";
      port = mkOption {
        type = types.int;
        default = 8080;
        description = "The port on which zigbee2mqtt will listen";
      };
      domain = mkOption {
        type = types.str;
        default = "zigbee.${base_domain_name}";
      };
    };
  };

  config = mkIf config.zigbee2mqtt.enable {
    age = {
      secrets = mkSecrets {
        "zigbee2mqtt/homeassistant" = { };
      };
      derived = {
        "zigbee2mqtt/zigbee2mqtt" = {
          salt = "zigbee2mqtt-mqtt";
          len = 48;
        };
        "zigbee2mqtt/env" = {
          source = null;
          sources.pw = {
            derived = "zigbee2mqtt/zigbee2mqtt";
          };
          format = "template";
          template = "ZIGBEE2MQTT_CONFIG_MQTT_PASSWORD=@pw@\n";
        };
      };
    };

    services.mosquitto = {
      enable = true;
      dataDir = "/storage/mosquitto";
      listeners = [
        {
          address = "127.0.0.1";
          port = 1883;
          users = mqttUsers;
          settings.allow_anonymous = false;
        }
        {
          address = "::1";
          port = 1883;
          users = mqttUsers;
          settings.allow_anonymous = false;
        }
      ];
    };

    systemd.services.mosquitto.restartTriggers = [
      config.age.derived."zigbee2mqtt/zigbee2mqtt".restartTrigger
      config.age.secrets."zigbee2mqtt/homeassistant".file
    ];

    systemd.services.zigbee2mqtt = {
      restartTriggers = [
        config.age.derived."zigbee2mqtt/env".restartTrigger
      ];
      serviceConfig = {
        Restart = lib.mkForce "always";
        EnvironmentFile = config.age.derived."zigbee2mqtt/env".path;
      };
    };

    services.zigbee2mqtt = {
      enable = true;
      dataDir = "/storage/zigbee2mqtt";

      settings = {
        version = 4;
        homeassistant.enabled = true;
        mqtt = {
          base_topic = "zigbee2mqtt";
          server = "mqtt://127.0.0.1:1883";
          user = "zigbee2mqtt";
        };
        serial = {
          port = "/dev/serial/by-id/usb-ITEAD_SONOFF_Zigbee_3.0_USB_Dongle_Plus_V2_20240220202746-if00";
          adapter = "ember";
          baudrate = 115200;
        };
        frontend = {
          enabled = true;
          port = config.zigbee2mqtt.port;
          package = "zigbee2mqtt-windfront";
        };
        advanced = {
          log_level = "warning";
          last_seen = "ISO_8601_local";
        };
        availability = {
          enabled = true;
          active.timeout = 60;
        };
        device_options.homeassistant.last_seen.enabled_by_default = true;
        devices = {
          "0x00158d0005d263a7" = {
            friendly_name = "ZLinky";
            linky_mode = "standard";
            tarif = "Standard - Heure Pleine Heure Creuse";
            energy_phase = "auto";
            production = "false";
            kWh_precision = "3";
          };
          "0x70b3d52b600b8d61".friendly_name = "Frigo";
          "0xa4c13838417869a3".friendly_name = "temperature eymeric";
          "0x70b3d52b600bbd25".friendly_name = "Four";
          "0x70b3d52b600b87f6".friendly_name = "micro-onde; grille pain";
          "0xa4c1383010c51a37".friendly_name = "temperature Kevin";
          "0x70b3d52b600b8a69".friendly_name = "PC Kevin";
          "0x70b3d52b600a3c36".friendly_name = "PC Eymeric";
          "0xa4c1387c77f5cec7".friendly_name = "temperature Salon";
          "0xa4c138c7433ae2c1".friendly_name = "temperature Salle de Bain";
          "0xa4c1380f61a7c337".friendly_name = "temperature Cuisine";
          "0x70b3d52b600bc013".friendly_name = "Serveur";
          "0xa4c138ee4f964b0c".friendly_name = "Chauffe eau";
          "0xa4c13825eae893f2".friendly_name = "Chauffage Couloir";
          "0xa4c1380d227318c3".friendly_name = "Chauffage Eymeric";
          "0xa4c138ccd59d1441".friendly_name = "Chauffage Kevin";
          "0xa4c1388a5d468383".friendly_name = "Chauffage Salon";
          "0xb40ecfd245230000".friendly_name = "Lumiere Eymeric";
          "0x70b3d52b600a3cef".friendly_name = "Plaque de cuisson";
          "0x70b3d52b600a4ffd".friendly_name = "Bouilloire";
          "0x70b3d52b600a4e24".friendly_name = "Lave linge";
          "0xb40ecfd1a9b30000".friendly_name = "Lumiere cuisine";
          "0x70b3d52b600a3c0f".friendly_name = "Imprimante 3d";
          "0xe498bb2a3b66e43b".friendly_name = "Présence chambre Eymeric";
          "0xa4c1380b4ad8ffff".friendly_name = "Serveur Kevin";
          "0xa4c1380b7816ffff".friendly_name = "Led lit Eymeric";
          "0xa4c1380b2f23ffff".friendly_name = "Plaque 2 cuisson";
        };
      };
    };
  };
}
