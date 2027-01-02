{
  username,
  pkgs,
  lib,
  self,
  config,
  ...
}: {
  options.secrets = {
    path = lib.mkOption {
      type = lib.types.path;
      default = "${self}/secrets/${username}";
      apply = path: "${path}";
      description = "sops secrets directory, override per host to avoid key conflicts";
    };
    ignoreMissing = lib.mkOption {
      type = lib.types.bool;
      default = false;
      internal = true;
      description = "ignore missing secret files when collecting declared sops.secrets";
    };
  };

  config = {
    # validateSopsFiles 也会关闭上游对文件属主冲突的检查。
    assertions = lib.mapAttrsToList (name: s: {
      assertion = (s.owner == null || s.uid == null || s.uid == 0) && (s.group == null || s.gid == null || s.gid == 0);
      message = "sops.secrets.${name}: owner/uid 和 group/gid 各只能指定一项";
    }) config.sops.secrets;
    sops = {
      age.keyFile = lib.mkDefault "/root/.config/sops/age/keys.txt";
      # 允许无密文/无私钥时完成评估与构建。
      validateSopsFiles = lib.mkDefault false;
    };
    environment.systemPackages = [pkgs.sops pkgs.age];
  };
}
