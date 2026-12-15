{
  config,
  lib,
  pkgs,
  base_domain_name,
  ...
}:
# Notifications from the ntfy server (Home Assistant, etc.) as desktop
# notifications, whatever the desktop: ntfy's own CLI subscriber, run as a user
# service. sleepd's doze freezes only app-* units, so it keeps its connection
# while the screen is off; a message over LTE wakes the phone (CP2AP_WAKE).
#
# Token: on the server `ntfy token add eymeric`, then put it, alone, in
# secrets/lavande/ntfyToken.age (rule in secrets/agenix-rules.nix). Until that
# file exists the service is simply not started.
let
  topics = [ "homeassistant" ];
  tokenPath = config.age.secrets.ntfyToken.path or "/run/agenix/ntfyToken";

  # $t title, $m message, $p priority (1-5) and $tags come from ntfy.
  notify = pkgs.writeShellScript "c1s-ntfy-notify" ''
    urgency=normal
    case "''${p:-3}" in
      1 | 2) urgency=low ;;
      4 | 5) urgency=critical ;;
    esac
    exec ${pkgs.libnotify}/bin/notify-send \
      --app-name=ntfy --icon=notification-active --urgency="$urgency" \
      "''${t:-ntfy}" "''${m:-}"
  '';

  start = pkgs.writeShellScript "c1s-ntfy-subscribe" ''
    set -eu
    conf="$RUNTIME_DIRECTORY/client.yml"
    umask 077
    {
      echo "default-host: https://ntfy.${base_domain_name}"
      echo "default-token: $(${pkgs.coreutils}/bin/tr -d '[:space:]' < ${tokenPath})"
      echo "subscribe:"
      ${lib.concatMapStrings (topic: ''
        echo "  - topic: ${topic}"
        echo "    command: ${notify}"
      '') topics}
    } > "$conf"
    exec ${pkgs.ntfy-sh}/bin/ntfy subscribe --config "$conf" --from-config
  '';
in
{
  systemd.user.services.c1s-ntfy = {
    description = "ntfy subscriber (notifications from ntfy.${base_domain_name})";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    unitConfig.ConditionPathExists = tokenPath;
    serviceConfig = {
      ExecStart = start;
      RuntimeDirectory = "c1s-ntfy";
      Restart = "always";
      RestartSec = 10;
    };
  };
}
