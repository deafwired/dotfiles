{ pkgs, lib, ... }:
let
    webhookFile = "/var/lib/discord-alert-webhook";

    notify = pkgs.writeShellApplication {
        name = "discord-notify";
        runtimeInputs = [ pkgs.curl pkgs.jq pkgs.hostname ];
        text = ''
            msg="$*"
            if [ ! -e ${webhookFile} ]; then
                echo "discord-notify: ${webhookFile} does not exist, cannot send: $msg" >&2
                exit 1
            fi
            if [ ! -r ${webhookFile} ]; then
                echo "discord-notify: ${webhookFile} not readable (run as root?), cannot send: $msg" >&2
                exit 1
            fi
            url="$(tr -d '[:space:]' < ${webhookFile})"
            jq -n --arg c "**$(hostname)**: $msg" '{content: $c}' \
                | curl -fsS --max-time 20 -H 'Content-Type: application/json' -d @- "$url"
        '';
    };

    # mdadm --monitor calls: PROGRAM <event> <md device> [<component device>]
    mdadmAlert = pkgs.writeShellScript "mdadm-discord-alert" ''
        ${notify}/bin/discord-notify "RAID event \`$1\` on \`$2\`''${3:+ (device \`$3\`)}"
    '';

    # smartd -M exec runs this with SMARTD_* variables set
    smartdAlert = pkgs.writeShellScript "smartd-discord-alert" ''
        ${notify}/bin/discord-notify "SMART \`$SMARTD_FAILTYPE\` on \`$SMARTD_DEVICE\`: $SMARTD_MESSAGE"
    '';
in
{
    boot.swraid.mdadmConf = ''
        PROGRAM ${mdadmAlert}
    '';

    services.smartd = {
        enable = true;
        autodetect = true;
        # -a: all checks, short test daily 02:00, long test Saturdays 03:00
        defaults.monitored = "-a -o on -S on -s (S/../.././02|L/../../6/03) -m <nomailer> -M exec ${smartdAlert}";
    };

    environment.systemPackages = [ pkgs.smartmontools notify ];
}
