{ pkgs, ... }:
{
    # SSH to the server through the cloudflared tunnel (no open port needed)
    programs.ssh = {
        enable = true;
        enableDefaultConfig = false;
        matchBlocks = {
            "ssh.deafwired.dev" = {
                user = "matt";
                proxyCommand = "${pkgs.cloudflared}/bin/cloudflared access ssh --hostname %h";
            };
            "*" = { };
        };
    };
}
