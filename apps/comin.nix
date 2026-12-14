{
  lib,
  config,
  pkgs,
  inputs,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkIf
    ;

  gated = config.comin.unmeteredOnly || config.comin.chargingOnly;
  startGate = "${pkgs.systemd}/bin/systemctl start --no-block comin-gate.service";

  postDeploymentScript = pkgs.writers.writeBash "comin-post-deploy" ''
    set -euo pipefail

    PROFILES_DIR="/nix/var/nix/profiles/system-profiles"
    COMIN_STATE_DIR="/var/lib/comin"
    LAST_MAILED_GEN_FILE="$COMIN_STATE_DIR/last-mailed-generation"

    CURR_GEN=$(readlink /nix/var/nix/profiles/system-profiles/comin | grep -oE '[0-9]+')
    CURR_PROFILE="$PROFILES_DIR/comin"
    PREV_PROFILE="$PROFILES_DIR/$(ls -t /nix/var/nix/profiles/system-profiles/ | grep "-" | head -n 2 | tail -n 1)"

    LAST_MAILED_GEN=""
    if [ -r "$LAST_MAILED_GEN_FILE" ]; then
      LAST_MAILED_GEN=$(${lib.getExe' pkgs.coreutils "cat"} "$LAST_MAILED_GEN_FILE" 2>/dev/null || true)
    fi

    if [ -z "$CURR_PROFILE" ] || [ ! -e "$CURR_PROFILE" ]; then
      DIFF="(could not determine current generation/profile)"
    elif [ -n "$LAST_MAILED_GEN" ] && [ "$LAST_MAILED_GEN" = "$CURR_GEN" ]; then
      DIFF="(generation unchanged since last notification; skipped diff)"
    elif [ -z "$PREV_PROFILE" ] || [ ! -e "$PREV_PROFILE" ]; then
      DIFF="(no previous generation to diff against)"
    else
      DIFF=$(${lib.getExe pkgs.dix} diff "$PREV_PROFILE" "$CURR_PROFILE" 2>&1 || true)
    fi

    if [ -n "$CURR_GEN" ] && [ "$CURR_GEN" != "null" ]; then
      if [ -d "$COMIN_STATE_DIR" ] && [ -w "$COMIN_STATE_DIR" ]; then
        printf '%s\n' "$CURR_GEN" > "$LAST_MAILED_GEN_FILE" || true
      fi
    fi

    REBOOT_NEEDED=0
    if "${lib.getExe config.services.comin.package}" status 2>/dev/null | ${lib.getExe pkgs.ripgrep} -q 'Need to reboot: yes'; then
      REBOOT_NEEDED=1
    fi

    {
      echo "To: root"
      if [ "$REBOOT_NEEDED" -eq 1 ]; then
        echo "Importance: high"
        echo "X-Priority: 1"
        echo "X-MSMail-Priority: High"
        echo "Priority: urgent"
        echo "Subject: [comin] [REBOOT REQUIRED] ''${COMIN_STATUS:-} deployment on ''${COMIN_HOSTNAME:-} (gen ''${COMIN_GENERATION:-})"
      else
        echo "Subject: [comin] ''${COMIN_STATUS:-} deployment on ''${COMIN_HOSTNAME:-} (gen ''${COMIN_GENERATION:-})"
      fi
      echo ""
      if [ "$REBOOT_NEEDED" -eq 1 ]; then
        echo "WARNING: System reboot is required to complete this update."
        echo ""
      fi
      echo "Deployment details"
      echo "=================="
      echo "Host:       ''${COMIN_HOSTNAME:-}"
      echo "Status:     ''${COMIN_STATUS:-}"
      if [ "$REBOOT_NEEDED" -eq 1 ]; then
        echo "Reboot:     REQUIRED"
      fi
      echo "Generation: ''${COMIN_GENERATION:-}"
      echo "Ref:        ''${COMIN_GIT_REF:-}"
      echo "SHA:        ''${COMIN_GIT_SHA:-}"
      echo "Flake URL:  ''${COMIN_FLAKE_URL:-}"
      echo "Message:    ''${COMIN_GIT_MSG:-}"
      if [ -n "''${COMIN_ERROR_MSG:-}" ]; then
        echo ""
        echo "Error"
        echo "====="
        echo "''${COMIN_ERROR_MSG:-}"
      fi
      echo ""
      echo "Diff (previous -> current generation)"
      echo "=============================="
      echo "$DIFF"
    } | ${lib.getExe config.programs.msmtp.package} -t
  '';
in
{
  imports = [ inputs.comin.nixosModules.comin ];

  options = {
    comin.enable = mkEnableOption "Enable service";
    comin.unmeteredOnly = mkEnableOption ''
      pausing comin's builds and deployments (comin suspend) while
      NetworkManager's primary connection is metered (mobile data, a phone's
      hotspot); they resume on an unmetered one (home Wi-Fi, Ethernet)
    '';
    comin.chargingOnly = mkEnableOption ''
      pausing comin's builds and deployments (comin suspend) while no
      external power supply (USB, mains, wireless charger) is online; they
      resume once one is
    '';
  };

  config = mkIf config.comin.enable {
    assertions = [
      {
        assertion = !config.comin.unmeteredOnly || config.networking.networkmanager.enable;
        message = "comin.unmeteredOnly follows NetworkManager's Metered property: enable NetworkManager.";
      }
    ];

    # comin suspend/resume never interrupt a deployment already running; the
    # git poll itself goes on (a few kB). The gate runs when a connection or
    # a power supply changes, and each time comin starts (its suspended state
    # lives in memory only).
    systemd.services.comin-gate = mkIf gated {
      description = "Suspend comin unless its network/power conditions hold";
      after = [ "comin.service" ];
      requisite = [ "comin.service" ];
      serviceConfig.Type = "oneshot";
      path = [
        config.services.comin.package
        pkgs.coreutils
        pkgs.gnugrep
        pkgs.systemd
      ];
      script = ''
        for _ in $(seq 60); do
          [ -S /run/comin-grpc.sock ] && break
          sleep 1
        done

        allowed=yes
        why=""
        ${lib.optionalString config.comin.unmeteredOnly ''
          # NMMetered: 0 unknown, 1 yes, 2 no, 3 guess-yes, 4 guess-no
          metered=$(busctl get-property org.freedesktop.NetworkManager /org/freedesktop/NetworkManager \
            org.freedesktop.NetworkManager Metered 2>/dev/null | cut -d' ' -f2)
          case "$metered" in
            2 | 4) ;;
            *) allowed=no why="$why metered or no connection (NMMetered=''${metered:-?})" ;;
          esac
        ''}
        ${lib.optionalString config.comin.chargingOnly ''
          powered=no
          for supply in /sys/class/power_supply/*; do
            [ "$(cat "$supply/type" 2>/dev/null)" = Battery ] && continue
            [ "$(cat "$supply/online" 2>/dev/null)" = 1 ] && powered=yes
          done
          [ "$powered" = yes ] || { allowed=no; why="$why on battery"; }
        ''}

        suspended=no
        comin status 2>/dev/null | grep -q 'Is suspended: yes' && suspended=yes
        if [ "$allowed" = yes ] && [ "$suspended" = yes ]; then
          echo "conditions met: resuming comin"
          comin resume
        elif [ "$allowed" = no ] && [ "$suspended" = no ]; then
          echo "suspending comin:$why"
          comin suspend
        fi
      '';
    };

    systemd.services.comin.serviceConfig.ExecStartPost = mkIf gated [ startGate ];

    networking.networkmanager.dispatcherScripts = mkIf config.comin.unmeteredOnly [
      {
        type = "basic";
        source = pkgs.writeShellScript "comin-gate-dispatch" ''
          case "$2" in
            up | down | connectivity-change) ${startGate} ;;
          esac
        '';
      }
    ];

    # Plugging or unplugging a charger (battery uevents excluded: they come every minute).
    services.udev.extraRules = mkIf config.comin.chargingOnly ''
      SUBSYSTEM=="power_supply", ATTR{type}!="Battery", ACTION=="change", RUN+="${startGate}"
    '';

    services.comin = {
      enable = true;
      remotes = [
        {
          name = "origin";
          url = "https://${config.forgejo.domain}/eymeric/flake.git";
          branches.main.name = "main";
        }
      ];
      postDeploymentCommand = postDeploymentScript;
    };
  };
}
