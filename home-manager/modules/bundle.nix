{ device, lib, ... }:
{
    imports =
        [
            ./fish.nix
            ./firefox.nix
            ./thunderbird.nix
            ./hyprland.nix
            ./niri.nix
            ./waybar.nix
            ./dunst.nix
            ./starship.nix
            ./wofi.nix
            ./lazygit.nix
            ./kitty.nix
            ./ssh.nix
            ./stylix.nix
        ]
        ++ lib.optionals (device != "server") [ ./hyprland.nix ]
        ++ lib.optionals (device == "artemis") [ ./hyprland-artemis.nix ]
        ++ lib.optionals (device == "laptop") [ ./hyprland-laptop.nix ]
        ++ lib.optionals (device != "artemis" && device != "laptop" && device != "server") [ ./hyprland-default.nix ];
}
