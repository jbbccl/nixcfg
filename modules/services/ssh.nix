{
  self,
  username,
  config,
  lib,
  pkgs,
  ...
}: {
  options.modules.services.ssh.enable = lib.mkEnableOption "ssh (github key)";

  config = lib.mkIf config.modules.services.ssh.enable {
    sops.secrets.github = {
      sopsFile = config.secrets.path + "/ssh_keys.yaml";
      mode = "0600";
      owner = "${username}";
      group = "users";
    };

    home-manager.users.${username} = {
      home.packages = [pkgs.sshs pkgs.sshfs];

      home.file.".ssh/config" = {
        text = ''
          Include config.d/*.conf

          Host github.com
              HostName github.com
              User git
              IdentityFile ${config.sops.secrets.github.path}
              IdentitiesOnly yes
        '';
      };
    };
  };
}
