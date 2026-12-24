{
  config,
  lib,
  pkgs,
  ...
}:
# signal-cli as the primary device of the Signal account, in place of a phone.
# Signal unlinks the secondary devices (mautrix-signal, Flare) of a primary
# that stays offline too long: the daemon keeps it online. nixpkgs has the
# package but no NixOS module.
#
# Data (identity keys of the account: losing them means registering again)
# lives under /storage, which restic backs up.
#
# The account is registered by hand, once (see signal-cli-admin below):
#   signal-cli-admin -a +33… register --captcha 'signalcaptcha://…'
#   signal-cli-admin -a +33… verify <SMS code> [--pin <registration lock PIN>]
# then mautrix-signal is linked again: "login" to the bridge bot, which gives
# a sgnl://linkdevice?… link, and
#   signal-cli-admin -a +33… addDevice --uri 'sgnl://linkdevice?…'
let
  inherit (lib) mkEnableOption mkIf getExe;
  cfg = config.matrix.signalCli;
  dataDir = "/storage/signal-cli";
  signal-cli = pkgs.signal-cli;

  # The daemon holds the account's data open: stop it for the time of a
  # command, run the command as the service user, start it again.
  signalCliAdmin = pkgs.writeShellScriptBin "signal-cli-admin" ''
    set -u
    if [ "$(id -u)" -ne 0 ]; then
      echo "signal-cli-admin: run as root" >&2
      exit 1
    fi
    was_active=0
    if systemctl is-active --quiet signal-cli.service; then
      was_active=1
      systemctl stop signal-cli.service
    fi
    ${pkgs.util-linux}/bin/runuser -u signal-cli -- \
      ${getExe signal-cli} --config ${dataDir} "$@"
    status=$?
    if [ "$was_active" -eq 1 ] || [ -e ${dataDir}/data/accounts.json ]; then
      systemctl start signal-cli.service
    fi
    exit $status
  '';
in
{
  options.matrix.signalCli.enable = mkEnableOption "signal-cli as the primary device of the Signal account";

  config = mkIf cfg.enable {
    users.users.signal-cli = {
      isSystemUser = true;
      group = "signal-cli";
      home = dataDir;
    };
    users.groups.signal-cli = { };

    systemd.tmpfiles.rules = [ "d ${dataDir} 0700 signal-cli signal-cli -" ];

    environment.systemPackages = [ signalCliAdmin ];

    systemd.services.signal-cli = {
      description = "signal-cli daemon, primary device of the Signal account";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      # nothing to run before the account is registered
      unitConfig.ConditionPathExists = "${dataDir}/data/accounts.json";
      serviceConfig = {
        User = "signal-cli";
        Group = "signal-cli";
        # every registered account; messages are received (so the account
        # stays online) and dropped, never written to the journal: the linked
        # devices get their own copies. JSON-RPC on a local socket only.
        ExecStart = lib.concatStringsSep " " [
          (getExe signal-cli)
          "--config ${dataDir}"
          "daemon"
          "--socket /run/signal-cli/socket"
          "--receive-mode on-start"
          "--no-receive-stdout"
          "--ignore-attachments"
          "--ignore-stories"
          "--ignore-avatars"
          "--ignore-stickers"
        ];
        RuntimeDirectory = "signal-cli";
        RuntimeDirectoryMode = "0750";
        Restart = "on-failure";
        RestartSec = 30;
        ReadWritePaths = [ dataDir ];
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        NoNewPrivileges = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        LockPersonality = true;
        UMask = "0077";
      };
    };
  };
}
