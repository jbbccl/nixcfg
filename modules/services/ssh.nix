{
  username,
  config,
  lib,
  pkgs,
  ...
}: {
  options.modules.services.ssh.enable = lib.mkEnableOption "ssh (github key)";

  config = lib.mkIf config.modules.services.ssh.enable {
    sops.secrets.github = {
      sopsFile = config.secrets.path + "/ssh_github.key";
      format = "binary";
      key = "";
      mode = "0600";
      owner = username;
      group = "users";
    };

    home-manager.users.${username} = {
      home.packages = [pkgs.sshs pkgs.sshfs];
      # 节点 22 端口
      home.file.".ssh/config" = {
        text = ''
          Include config.d/*.conf

          Host github.com
              HostName ssh.github.com
              Port 443
              User git
              IdentityFile ${config.sops.secrets.github.path}
              IdentitiesOnly yes
        '';
      };
    };
  };
}
