{ pkgs, ... }:
{
    programs.ssh = {
        enable = true;
        enableDefaultConfig = false;

        # hand-written hosts (tux, artemis, home, kindle, ...)
        includes = [ "~/.ssh/config.personal" ];

        settings = {
            # SSH to the server through the cloudflared tunnel (no open port needed)
            "ssh.deafwired.dev" = {
                User = "matt";
                ProxyCommand = "${pkgs.cloudflared}/bin/cloudflared access ssh --hostname %h";
            };
            # `ssh home` goes through the same tunnel
            "home" = {
                HostName = "ssh.deafwired.dev";
                User = "matt";
                IdentityFile = "~/.ssh/laptop";
                ProxyCommand = "${pkgs.cloudflared}/bin/cloudflared access ssh --hostname %h";
            };
            "*" = { };
        };
    };
}
