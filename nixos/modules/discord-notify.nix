{ pkgs, ... }:
let
    defaultWebhookFile = "/var/lib/discord-alert-webhook";
    channelDir = "/var/lib/discord-webhooks";

    # discord-notify [-c channel] message...
    # No -c: uses the default webhook (defaultWebhookFile).
    # -c name: uses the webhook URL stored in channelDir/name (one file per Discord channel).
    notify = pkgs.writeShellApplication {
        name = "discord-notify";
        runtimeInputs = [ pkgs.curl pkgs.jq pkgs.hostname ];
        text = ''
            webhookFile=${defaultWebhookFile}
            if [ "''${1:-}" = "-c" ]; then
                channel="''${2:?discord-notify: -c needs a channel name}"
                case "$channel" in
                    *[!A-Za-z0-9_-]*) echo "discord-notify: bad channel name: $channel" >&2; exit 1 ;;
                esac
                webhookFile=${channelDir}/$channel
                shift 2
            fi
            msg="$*"
            if [ ! -e "$webhookFile" ]; then
                echo "discord-notify: $webhookFile does not exist, cannot send: $msg" >&2
                exit 1
            fi
            if [ ! -r "$webhookFile" ]; then
                echo "discord-notify: $webhookFile not readable (run as root?), cannot send: $msg" >&2
                exit 1
            fi
            url="$(tr -d '[:space:]' < "$webhookFile")"
            jq -n --arg c "**$(hostname)**: $msg" '{content: $c}' \
                | curl -fsS --max-time 20 -H 'Content-Type: application/json' -d @- "$url"
        '';
    };
in
{
    environment.systemPackages = [ notify ];

    systemd.tmpfiles.rules = [ "d ${channelDir} 0700 root root -" ];

    # exposed to other modules via config.discordNotify
    _module.args.discordNotify = notify;
}
