{ pkgs, discordNotify, ... }:
let
    accountId = "839993306cd3dfb4bd8be8f88c67b294";
    appDomain = "ssh.deafwired.dev";
    tokenFile = "/var/lib/cloudflare-access-token";

    # Runs from sshd's PAM session stack on login. PAM_RHOST is ::1 / 127.0.0.1 for
    # connections that arrive through cloudflared. For those, look up the most recent
    # Access login for the SSH app to get the real IP + email.
    # Note: Access logs when a token is issued, not per ssh connection, so with a
    # still-valid token this reports the latest Access login and how old it is.
    sshAlert = pkgs.writeShellScript "ssh-login-discord-alert" ''
        export PATH=${pkgs.lib.makeBinPath [ pkgs.curl pkgs.jq pkgs.coreutils ]}
        [ "$PAM_TYPE" = "open_session" ] || exit 0
        # detach so slow Cloudflare/Discord calls never delay the login
        if [ -z "''${SSH_ALERT_BG:-}" ]; then
            SSH_ALERT_BG=1 ${pkgs.util-linux}/bin/setsid "$0" </dev/null >/dev/null 2>&1 &
            exit 0
        fi
        case "$PAM_RHOST" in
            ::1|127.0.0.1|localhost)
                via="via cloudflared"
                if [ -r ${tokenFile} ]; then
                    since="$(date -u -d '-2 days' +%Y-%m-%dT%H:%M:%SZ)"
                    resp="$(curl -sS --max-time 10 \
                        -H "Authorization: Bearer $(tr -d '[:space:]' < ${tokenFile})" \
                        "https://api.cloudflare.com/client/v4/accounts/${accountId}/access/logs/access_requests?limit=25&direction=desc&since=$since" 2>&1)"
                    entry="$(jq -c --arg d ${appDomain} \
                            '[.result[]? | select(.app_domain == $d and .allowed == true)] | first // empty' \
                            <<<"$resp" 2>/dev/null)"
                    if [ -n "$entry" ]; then
                        ip="$(jq -r .ip_address <<<"$entry")"
                        email="$(jq -r .user_email <<<"$entry")"
                        country="$(jq -r '.country // "?"' <<<"$entry")"
                        at="$(jq -r .created_at <<<"$entry")"
                        ago=$(( ( $(date +%s) - $(date -d "$at" +%s) ) / 60 ))
                        via="via cloudflared from \`$ip\` ($country, $email, Access login ''${ago}m ago)"
                    else
                        err="$(jq -r '.errors[0].message // empty' <<<"$resp" 2>/dev/null)"
                        [ -n "$err" ] || err="$(printf %s "$resp" | head -c 150)"
                        [ -n "$err" ] || err="no matching Access login in last 2 days"
                        via="via cloudflared (Access lookup failed: $err)"
                    fi
                else
                    via="via cloudflared (token file ${tokenFile} missing/unreadable)"
                fi
                ;;
            *) via="from \`$PAM_RHOST\`" ;;
        esac
        ${discordNotify}/bin/discord-notify -c ssh "SSH login: \`$PAM_USER\` $via"
    '';
in
{
    security.pam.services.sshd.rules.session.ssh-discord-alert = {
        order = 99999;
        control = "optional";
        modulePath = "${pkgs.linux-pam}/lib/security/pam_exec.so";
        args = [ "quiet" "${sshAlert}" ];
    };
}
