{ pkgs, lib, discordNotify, ... }:
let
    # mdadm --monitor calls: PROGRAM <event> <md device> [<component device>]
    mdadmAlert = pkgs.writeShellScript "mdadm-discord-alert" ''
        ${discordNotify}/bin/discord-notify "RAID event \`$1\` on \`$2\`''${3:+ (device \`$3\`)}"
    '';

    # smartd -M exec runs this with SMARTD_* variables set
    smartdAlert = pkgs.writeShellScript "smartd-discord-alert" ''
        ${discordNotify}/bin/discord-notify "SMART \`$SMARTD_FAILTYPE\` on \`$SMARTD_DEVICE\`: $SMARTD_MESSAGE"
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

    environment.systemPackages = [ pkgs.smartmontools ];
}
