{ pkgs, inputs, config, ... }:
let
    verticalMonitor = "DP-6,1920x1080@164.92,2560x0,1,transform,1";
    wayvncDir = "${config.home.homeDirectory}/.config/wayvnc";

    wayvncTlsGen = pkgs.writeShellScript "wayvnc-gen-tls" ''
        set -e
        if [ ! -f "${wayvncDir}/tls_key.pem" ] || [ ! -f "${wayvncDir}/tls_cert.pem" ]; then
            ${pkgs.openssl}/bin/openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:secp384r1 -sha384 \
                -days 3650 -nodes -keyout "${wayvncDir}/tls_key.pem" -out "${wayvncDir}/tls_cert.pem" \
                -subj /CN=artemis \
                -addext subjectAltName=DNS:artemis,IP:127.0.0.1
        fi
    '';

    # One wayvnc instance per monitor, each on its own port and wayvncctl
    # socket (both default to a fixed path, so two instances would collide
    # without -S), so both can be viewed at once from two VNC connections.
    wayvncOutputs = [
        { output = "DP-5"; port = 5900; }
        { output = "DP-6"; port = 5901; }
    ];

    mkWayvncConfigFile = { output, port }: {
        name = ".config/wayvnc/config-${output}";
        value.text = ''
            address=0.0.0.0
            port=${toString port}
            enable_auth=true
            enable_pam=true
            private_key_file=${wayvncDir}/tls_key.pem
            certificate_file=${wayvncDir}/tls_cert.pem
        '';
    };

    mkWayvncServiceEntry = { output, port }: {
        name = "wayvnc-${output}";
        value = {
            Unit = {
                Description = "wayvnc remote desktop server for ${output}";
                After = [ "graphical-session.target" ];
                PartOf = [ "graphical-session.target" ];
                # graphical-session.target also fires for GNOME logins (it's
                # not Hyprland-specific), where wayvnc's wlroots protocols
                # don't exist, so it would otherwise fail and restart every
                # RestartSec forever. HYPRLAND_INSTANCE_SIGNATURE is only
                # ever present in a real Hyprland session (imported in
                # hyprland.nix's exec-once), so this skips the unit cleanly
                # instead.
                ConditionEnvironment = "HYPRLAND_INSTANCE_SIGNATURE";
            };
            Service = {
                ExecStartPre = "${wayvncTlsGen}";
                ExecStart = "${pkgs.wayvnc}/bin/wayvnc --config=${wayvncDir}/config-${output} -o ${output} -S %t/wayvncctl-${output}";
                Restart = "on-failure";
                RestartSec = 2;
            };
            Install.WantedBy = [ "graphical-session.target" ];
        };
    };
in
{
    # Remote desktop (phone/laptop) over Tailscale. wayvnc talks to Hyprland
    # directly via wlr-screencopy/virtual-pointer/virtual-keyboard, no portal
    # needed. It binds every interface, but nixos/artemis.nix only lets
    # tailscale0 reach the ports, so they're unreachable from the LAN/WAN NICs.
    # Auth is PAM (your real Linux password, typed in the VNC client), so
    # there's no secret in this repo; TLS still needs a cert, which this
    # generates on first run instead of needing a manual openssl step.
    home.file = builtins.listToAttrs (map mkWayvncConfigFile wayvncOutputs);
    systemd.user.services = builtins.listToAttrs (map mkWayvncServiceEntry wayvncOutputs);

    # Manual fix for the GDM->Hyprland ghost cursor (see exec-once below): the
    # automated DPMS toggle on login reliably runs but doesn't reliably clear
    # it, so this is a one-key fallback to do it on demand instead of asking
    # for a dpms off/on every time it happens.
    wayland.windowManager.hyprland.settings.bind = [
        "$mainMod CTRL, C, exec, hyprctl dispatch dpms off && hyprctl dispatch dpms on"
    ];

    wayland.windowManager.hyprland.settings.monitor = [
        "DP-5,2560x1440@240,0x0,1"
        verticalMonitor
        # Anything else (HDMI TV/projector): preferred mode, placed to the
        # right of the existing layout instead of overlapping it.
        ",preferred,auto-right,1"
    ];

    wayland.windowManager.hyprland.settings.exec-once = [
        # GDM's own greeter runs Mutter, which poisons the nvidia hardware
        # cursor plane with its sprite before Hyprland ever starts (so this
        # happens on every login/reboot, not just switching back from a
        # GNOME session). cursor:no_hardware_cursors (hyprland.nix) stops
        # Hyprland from writing to that plane, but doesn't clear what's
        # already in it, so the stale sprite shows as a second cursor until
        # something forces a modeset. A quick DPMS off/on does that - but
        # exec-once fires as soon as Hyprland itself is up, which can be
        # before GDM's outgoing Mutter session actually releases the cursor
        # plane, so the toggle has to wait a moment or it races the handoff
        # and runs before the plane gets poisoned instead of after. Hyprland
        # doesn't log exec-once executions at all, so this logs its own run
        # (with output of each dispatch) - the ghost cursor keeps recurring
        # despite this fix, and there was no way to tell whether it's actually
        # running without this.
        "echo \"=== $(date -Is) ===\" >> ${config.home.homeDirectory}/.cache/dpms-startup-fix.log; sleep 2; ${pkgs.hyprland}/bin/hyprctl dispatch dpms off >> ${config.home.homeDirectory}/.cache/dpms-startup-fix.log 2>&1; ${pkgs.hyprland}/bin/hyprctl dispatch dpms on >> ${config.home.homeDirectory}/.cache/dpms-startup-fix.log 2>&1"
        "artemis-startup-apps"
    ];

    # DP-5 (AOC Q27G4ZD, 240Hz) is Adaptive-Sync capable. vrr=2 turns it on
    # for fullscreen windows only (i.e. games), so it's a no-op on the
    # desktop and on DP-6 if that panel doesn't support it.
    wayland.windowManager.hyprland.settings.misc.vrr = 2;

    # Always open Vesktop/Spotify on workspace 2 (DP-6), silently, so they
    # land there directly instead of needing a script to move them after
    # the fact. Electron apps often carry fixed-size hints that make
    # Hyprland auto-float them, so also force them tiled.
    wayland.windowManager.hyprland.settings.windowrule = [
        "float off, match:class ^(vesktop)$"
        "float off, match:class ^(Spotify)$"
        "workspace 2 silent, match:class ^(vesktop)$"
        "workspace 2 silent, match:class ^(Spotify)$"
    ];

    # Odd workspaces on the primary horizontal monitor (DP-5), even on the
    # vertical one (DP-6).
    wayland.windowManager.hyprland.settings.workspace = [
        "1, monitor:DP-5"
        "2, monitor:DP-6"
        "3, monitor:DP-5"
        "4, monitor:DP-6"
        "5, monitor:DP-5"
        "6, monitor:DP-6"
        "7, monitor:DP-5"
        "8, monitor:DP-6"
        "9, monitor:DP-5"
        "10, monitor:DP-6"
    ];

    # Deadlock (and possibly other XWayland/Proton games) size their render
    # surface off the XWayland virtual root at creation time, which is the
    # bounding box of *all* outputs. With DP-6 rotated vertical next to DP-5,
    # that box is oversized/misshapen, so the game only draws into the
    # top-left slice of it. Disabling DP-6 until the game window appears,
    # then re-enabling it, makes the surface init at DP-5's real size.
    # Steam launch options: `deadlock-launch %command%`
    home.packages = [
        inputs.grimoire.packages.${pkgs.system}.default

        (pkgs.writeShellScriptBin "artemis-startup-apps" ''
            #!/usr/bin/env bash
            set -e

            ${pkgs.hyprland}/bin/hyprctl dispatch exec vesktop
            ${pkgs.hyprland}/bin/hyprctl dispatch exec spotify

            for i in $(seq 1 60); do
                ${pkgs.hyprland}/bin/hyprctl clients | grep -q "class: vesktop" && break
                sleep 0.5
            done

            # Spotify's window can replace itself (splash -> main) right
            # after launch, so wait a moment before resizing. Target Vesktop
            # by class rather than focusing it first, so this never steals
            # focus from whatever workspace is actually active.
            sleep 1
            ${pkgs.hyprland}/bin/hyprctl dispatch resizewindowpixel "exact 1080 1000,class:^(vesktop)$"
        '')

        (pkgs.writeShellScriptBin "deadlock-launch" ''
            #!/usr/bin/env bash
            set -e

            ${pkgs.hyprland}/bin/hyprctl keyword monitor "DP-6,disable" || true

            (
                for i in $(seq 1 60); do
                    ${pkgs.hyprland}/bin/hyprctl clients | grep -q "class: steam_app_1422450" && break
                    sleep 0.5
                done
                sleep 1
                ${pkgs.hyprland}/bin/hyprctl keyword monitor "${verticalMonitor}"

                # Floating windows that were reflowed onto DP-5 while DP-6 was
                # disabled keep their old pixel coordinates once DP-6 comes
                # back, which can leave them positioned off of every monitor.
                # Re-center KeePassXC (workspace 10, DP-6) and hand focus back
                # to the game.
                sleep 0.5
                if ${pkgs.hyprland}/bin/hyprctl clients | grep -q "class: org.keepassxc.KeePassXC"; then
                    ${pkgs.hyprland}/bin/hyprctl dispatch focuswindow "class:^(org.keepassxc.KeePassXC)$"
                    ${pkgs.hyprland}/bin/hyprctl dispatch centerwindow
                    ${pkgs.hyprland}/bin/hyprctl dispatch focuswindow "class:^(steam_app_1422450)$"
                fi
            ) &

            exec ${pkgs.gamemode}/bin/gamemoderun "$@"
        '')
    ];
}
