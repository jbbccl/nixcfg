{
  username,
  config,
  lib,
  pkgs,
  ...
}: let
  secretFile = config.secrets.path + "/ssh_github.key";
  hasSecret = config.secrets.ignoreMissing || builtins.pathExists secretFile;
in {
  options.features.ssh.enable = lib.mkEnableOption "ssh (github key)";

  config = lib.mkIf config.features.ssh.enable {
    warnings = lib.optional (!hasSecret) "features.ssh: 缺少 ${secretFile}，跳过 GitHub SSH 密钥";

    sops.secrets = lib.optionalAttrs hasSecret {
      github = {
        sopsFile = secretFile;
        format = "binary";
        key = "";
        mode = "0600";
        owner = username;
        group = "users";
      };
    };

    home-manager.users.${username} = {
      home.packages = [pkgs.sshs pkgs.sshfs];
      # 节点 22 端口
      home.file.".ssh/config" = {
        text =
          ''
            Include config.d/*.conf

            Host github.com
                HostName ssh.github.com
                Port 443
                User git
          ''
          + lib.optionalString hasSecret ''

            Match originalhost github.com exec "test -s ${config.sops.secrets.github.path}"
                IdentityFile ${config.sops.secrets.github.path}
                IdentitiesOnly yes
          '';
      };
    };
  };
}
