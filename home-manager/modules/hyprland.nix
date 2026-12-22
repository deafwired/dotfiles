{ config, pkgs, lib, ... }:
let
    # Hyprland refuses to fullscreen a pinned window, so for the pinned
    # Firefox PiP window: unpin -> fullscreen, and re-pin when leaving
    # fullscreen. Everything else gets a plain fullscreen toggle.
    smartFullscreen = pkgs.writeShellScript "smart-fullscreen" ''
        hyprctl=${pkgs.hyprland}/bin/hyprctl
        jq=${pkgs.jq}/bin/jq
        read -r title pinned full addr < <($hyprctl -j activewindow | $jq -r '[.title, .pinned, (.fullscreen != 0), .address] | @tsv')
        if [ "$title" = "Picture-in-Picture" ]; then
            if [ "$full" = "true" ]; then
                $hyprctl dispatch fullscreen
                [ "$pinned" = "true" ] || $hyprctl dispatch pin
            else
                [ "$pinned" = "true" ] && $hyprctl dispatch pin
                # Hyprland restores the window to its "last floating
                # position" on un-fullscreen, which goes stale once the
                # window has been carried to another workspace (it comes
                # back centred). A +1/-1 nudge refreshes it first.
                $hyprctl --batch "dispatch movewindowpixel 1 0,address:$addr ; dispatch movewindowpixel -1 0,address:$addr"
                sleep 0.1
                $hyprctl dispatch fullscreen
            fi
        else
            $hyprctl dispatch fullscreen
        fi
    '';
in
{
    home.file.".config/hypr/rofi.sh".source = ./rofi.sh;

    # Hyprland is now launched via uwsm (programs.hyprland.withUWSM in
    # nixos/modules/hyprland.nix). uwsm imports the session environment and,
    # critically, unsets it and stops graphical-session.target itself when
    # Hyprland exits. Letting Hyprland's own systemd integration also import/
    # export env vars and toggle hyprland-session.target here duplicated that
    # work and never actually got cleaned up on exit (nothing was stopping
    # the target), which is what left stale WAYLAND_DISPLAY/XDG_CURRENT_DESKTOP/
    # HYPRLAND_INSTANCE_SIGNATURE behind and broke the next GNOME login.
    wayland.windowManager.hyprland.systemd.enable = false;

    services.swayosd = {
        enable = true;
        stylePath = pkgs.writeText "swayosd-style.css" ''
            @define-color base00 ${config.lib.stylix.colors.withHashtag.base00};
            @define-color base05 ${config.lib.stylix.colors.withHashtag.base05};
            @define-color base0B ${config.lib.stylix.colors.withHashtag.base0B};

            * {
                font-family: "${config.stylix.fonts.monospace.name}";
            }

            window#osd {
                border-radius: 0;
                border: 5px solid @base0B;
                background: @base00;
            }

            window#osd #container {
                margin: 16px;
            }

            window#osd image,
            window#osd label {
                color: @base05;
            }

            window#osd progressbar:disabled,
            window#osd image:disabled {
                opacity: 0.5;
            }

            window#osd progressbar,
            window#osd segmentedprogress {
                min-height: 6px;
                border-radius: 0;
                background: transparent;
                border: none;
            }

            window#osd trough,
            window#osd segment {
                min-height: inherit;
                border-radius: inherit;
                border: none;
                background: alpha(@base05, 0.3);
            }

            window#osd progress,
            window#osd segment.active {
                min-height: inherit;
                border-radius: inherit;
                border: none;
                background: @base0B;
            }

            window#osd segment {
                margin-left: 8px;
            }

            window#osd segment:first-child {
                margin-left: 0;
            }
        '';
    };

    programs.hyprlock = {
        enable = true;
        settings = {
            general = {
                disable_loading_bar = true;
                grace = 5;
                hide_cursor = true;
            };

            background = [
                {
                    path = "screenshot";
                    blur_passes = 3;
                    blur_size = 8;
                }
            ];

            input-field = [
                {
                    monitor = "";
                    size = "250, 50";
                    position = "0, -80";
                    dots_center = true;
                    fade_on_empty = false;
                    outline_thickness = 3;
                    outer_color = "rgb(${config.lib.stylix.colors.base0B})";
                    inner_color = "rgb(${config.lib.stylix.colors.base00})";
                    font_color = "rgb(${config.lib.stylix.colors.base05})";
                    check_color = "rgb(${config.lib.stylix.colors.base0D})";
                    fail_color = "rgb(${config.lib.stylix.colors.base08})";
                    placeholder_text = ''<span foreground="##${config.lib.stylix.colors.base04}">Password...</span>'';
                }
            ];

            label = [
                {
                    monitor = "";
                    text = "$TIME12";
                    color = "rgb(${config.lib.stylix.colors.base05})";
                    font_size = 90;
                    position = "0, 80";
                    halign = "center";
                    valign = "center";
                }
                {
                    monitor = "";
                    text = "$USER";
                    color = "rgb(${config.lib.stylix.colors.base04})";
                    font_size = 16;
                    position = "0, -160";
                    halign = "center";
                    valign = "center";
                }
            ];
        };
    };

    services.hypridle = {
        enable = true;
        settings = {
            general = {
                lock_cmd = "pidof hyprlock || hyprlock";
                before_sleep_cmd = "loginctl lock-session";
                # A bare "dpms on" doesn't force a full modeset, so it doesn't
                # clear the stale nvidia hardware cursor sprite left over from
                # before suspend (see cursor.no_hardware_cursors above) - off
                # then on does, the same toggle that clears it after login.
                after_sleep_cmd = "hyprctl dispatch dpms off && hyprctl dispatch dpms on";
            };

            listener = [
                {
                    timeout = 600;
                    on-timeout = "loginctl lock-session";
                }
                {
                    timeout = 900;
                    on-timeout = "hyprctl dispatch dpms off";
                    on-resume = "hyprctl dispatch dpms on";
                }
            ];
        };
    };

    # graphical-session.target also fires for GNOME logins (it's not
    # Hyprland-specific), where hypridle's ext-idle-notifier-v1 doesn't
    # exist, so it would otherwise fail and restart every RestartSec
    # forever. HYPRLAND_INSTANCE_SIGNATURE is only ever present in a real
    # Hyprland session (imported in the exec-once below), so this adds it
    # alongside home-manager's own WAYLAND_DISPLAY condition (ConditionEnvironment
    # lines AND together) to skip the unit cleanly instead.
    systemd.user.services.hypridle.Unit.ConditionEnvironment =
        lib.mkForce [ "WAYLAND_DISPLAY" "HYPRLAND_INSTANCE_SIGNATURE" ];

    wayland.windowManager.hyprland = {
        enable = true;
        portalPackage = null;
        configType = "hyprlang";
        settings = {
            "$mainMod" = "SUPER";
            "$terminal" = "kitty";
            "$browser" = "firefox";
            "$fileManager" = "files";
            "$menu" = "~/.config/hypr/rofi.sh";

            env = [
                "GTK_IM_MODULE,ibus"
                "QT_IM_MODULE,ibus"
                "XMODIFIERS,@im=ibus"
            ];

            general = {
                gaps_in = 5;
                gaps_out = 20;
                border_size = 5;
                "col.active_border" = "rgb(${config.lib.stylix.colors.base0B})";
                "col.inactive_border" = "rgba(${config.lib.stylix.colors.base02}80)";
                resize_on_border = false;
                allow_tearing = false;
                layout = "dwindle";
            };

            cursor = {
                no_warps = true;
                # nvidia leaves a stale cursor sprite in the hardware cursor
                # plane when switching away from another session (e.g. back
                # from GNOME) without a reboot, showing up as a second cursor.
                # Forcing software cursors makes Hyprland redraw it every
                # frame instead of relying on that plane.
                no_hardware_cursors = true;
            };
            
            exec-once = [
                # xdg-desktop-portal.service is already running by the time
                # this fires (something D-Bus-activates it early), carrying
                # whatever XDG_CURRENT_DESKTOP was last imported - GNOME's,
                # if this is a GNOME->Hyprland switch. It picks its backend
                # list (xdg.portal.config.*.default) from that var once, at
                # its own startup, so a stale GNOME value makes it route
                # screen share to backends that don't implement ScreenCast
                # under Hyprland, failing every time with "No such interface
                # org.freedesktop.impl.portal.ScreenCast". Restarting it
                # after the env import makes it re-read XDG_CURRENT_DESKTOP
                # and pick the right (hyprland/gtk) backends.
                "systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE && hash dbus-update-activation-environment 2>/dev/null && dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE && systemctl --user start swayosd.service; systemctl --user stop xdg-desktop-portal-gnome.service xdg-desktop-portal.service 2>/dev/null; systemctl --user start xdg-desktop-portal.service"
                "ibus-daemon -drxb"
                "swaybg -i ${config.stylix.image}"
                "waybar -b mainBar"
                "[workspace special:magic silent] obsidian"
                "[workspace 10 silent] keepassxc"
                "valent --gapplication-service"
            ];
    
            decoration = {
                rounding = 0;
                active_opacity = 1;
                inactive_opacity = 1;
                shadow = {
                    enabled = true;
                    range = 4;
                    render_power = 3;
                    color = "rgba(1a1a1aee)";
                };

                blur = {
                    enabled = true;
                    size = 3;
                    passes = 1;
                    vibrancy = 0.1696;
                };
            };

            animations = {
                enabled = true;
                bezier = "myBezier, 0.05, 0.9, 0.1, 1.05";
                animation = [
                    "windows, 1, 7, myBezier"
                    "windowsOut, 1, 7, default, popin 80%"
                    "border, 1, 10, default"
                    "borderangle, 1, 8, default"
                    "fade, 1, 7, default"
                    "workspaces, 1, 6, default"
                ];
            };
            
            dwindle = {
                preserve_split = true;
            };

            master = {
                new_status = "master";
            };

            misc = {
                force_default_wallpaper = 1;
                disable_hyprland_logo = true;
            };

            input = {
                kb_layout = "us";
                kb_options = "caps:escape";
                follow_mouse = 1;
                touchpad = {
                    natural_scroll = true;
                };
            };

            gesture = "3, horizontal, workspace";

            bindm = [
                # Move/resize windows with mainMod + LMB/RMB and dragging
                "$mainMod, mouse:272, movewindow"
                "$mainMod, mouse:273, resizewindow"
            ];

            bind = [
                "$mainMod, RETURN, exec, $terminal"
                "$mainMod, BACKSLASH, exec, $browser"
                "$mainMod SHIFT, P, exec, $browser --private-window"
                "$mainMod SHIFT, C, exec, hyprpicker -a"
                "$mainMod, O, exec, [workspace special:magic silent] obsidian"
                "$mainMod, C, exec, hyprlock"

                "$mainMod, Q, killactive,"
                "$mainMod&Shift_L, Q, exit,"
                "$mainMod, E, exec, $fileManager"
                "$mainMod, V, togglefloating,"
                "$mainMod, R, exec, $menu"
                "$mainMod, P, pseudo," # dwindle
                "$mainMod, SPACE, layoutmsg, togglesplit" # dwindle

                # Move focus with mainMod + vim movement
                "$mainMod, h, movefocus, l"
                "$mainMod, l, movefocus, r"
                "$mainMod, k, movefocus, u"
                "$mainMod, j, movefocus, d"

                # Move workspace with arrow keys
                "$mainMod, RIGHT, workspace, e+1"
                "$mainMod, LEFT, workspace, e-1"
                "$mainMod SHIFT, LEFT, movetoworkspace, e-1"
                "$mainMod SHIFT, RIGHT, movetoworkspace, e+1"

                # Switch workspaces with mainMod + [0-9]
                "$mainMod, 1, workspace, 1"
                "$mainMod, 2, workspace, 2"
                "$mainMod, 3, workspace, 3"
                "$mainMod, 4, workspace, 4"
                "$mainMod, 5, workspace, 5"
                "$mainMod, 6, workspace, 6"
                "$mainMod, 7, workspace, 7"
                "$mainMod, 8, workspace, 8"
                "$mainMod, 9, workspace, 9"
                "$mainMod, 0, workspace, 10"

                # toggle fullscreen
                "SUPER,F,exec,${smartFullscreen}"

                # Move active window to a workspace with mainMod + SHIFT + [0-9]
                "$mainMod SHIFT, 1, movetoworkspace, 1"
                "$mainMod SHIFT, 2, movetoworkspace, 2"
                "$mainMod SHIFT, 3, movetoworkspace, 3"
                "$mainMod SHIFT, 4, movetoworkspace, 4"
                "$mainMod SHIFT, 5, movetoworkspace, 5"
                "$mainMod SHIFT, 6, movetoworkspace, 6"
                "$mainMod SHIFT, 7, movetoworkspace, 7"
                "$mainMod SHIFT, 8, movetoworkspace, 8"
                "$mainMod SHIFT, 9, movetoworkspace, 9"
                "$mainMod SHIFT, 0, movetoworkspace, 10"

                # special workspace
                "$mainMod, S, togglespecialworkspace, magic"
                "$mainMod ALT, S, movetoworkspace, special:magic"

                # Screenshots
                "$mainMod SHIFT, S, exec, grimblast copy area"
                "$mainMod ALT SHIFT, S, exec, grimblast save area"
                ", PRTSCR, exec, grimblast copy"
                # Annotate: select area -> draw -> Enter copies to clipboard
                "$mainMod SHIFT, A, exec, grimblast save area - | satty --filename - --early-exit --copy-command wl-copy --actions-on-enter save-to-clipboard"
                # Draw on the image currently in the clipboard
                "$mainMod SHIFT, E, exec, wl-paste --type image/png | satty --filename - --early-exit --copy-command wl-copy --actions-on-enter save-to-clipboard"

                # Scroll through existing workspaces with mainMod + scroll
                "$mainMod, mouse_down, workspace, e+1"
                "$mainMod, mouse_up, workspace, e-1"


                # Waybar
                "$mainMod, M, exec, pkill -SIGUSR1 waybar"
                "$mainMod, W, exec, pkill -SIGUSR2 waybar"
            ];

            # Hardware keys (external keyboard and laptop F-keys): repeat while
            # held (e) and work on the lock screen (l).
            bindel = [
                ", XF86MonBrightnessUp, exec, swayosd-client --brightness raise"
                ", XF86MonBrightnessDown, exec, swayosd-client --brightness lower"
                ", XF86AudioRaiseVolume, exec, swayosd-client --output-volume raise"
                ", XF86AudioLowerVolume, exec, swayosd-client --output-volume lower"
            ];

            bindl = [
                ", XF86AudioMute, exec, swayosd-client --output-volume mute-toggle"
                ", XF86AudioPlay, exec, playerctl play-pause"
                ", XF86AudioPause, exec, playerctl play-pause"
                ", XF86AudioNext, exec, playerctl next"
                ", XF86AudioPrev, exec, playerctl previous"
            ];
            windowrule = [
                "suppress_event maximize, match:class .*"
                "workspace special:magic silent, match:class ^(obsidian|Obsidian)$"
                "float on, match:class ^(org.keepassxc.KeePassXC)$"
                "size 900 700, match:class ^(org.keepassxc.KeePassXC)$"
                # Firefox picture-in-picture: float, keep on top, and pin so it
                # follows you across every workspace.
                "float on, match:title ^(Picture-in-Picture)$"
                "pin on, match:title ^(Picture-in-Picture)$"
                "keep_aspect_ratio on, match:title ^(Picture-in-Picture)$"
            ];
        };
    };
}
