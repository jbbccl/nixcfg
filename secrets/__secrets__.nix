{
  username,
  pkgs,
  lib,
  self,
  ...
}: {
  options.secrets.path = lib.mkOption {
    type = lib.types.path;
    default = "${self}/secrets/${username}";
    description = "sops secrets directory, override per host to avoid key conflicts";
  };

  config = {
    sops.age.keyFile = "/root/.config/sops/age/keys.txt";
    environment.systemPackages = [pkgs.sops pkgs.age];
    environment.sessionVariables.SOPS_EDITOR = "vim --clean";
  };
}
