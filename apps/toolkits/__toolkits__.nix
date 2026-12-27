{lib, ...}: {
  imports = [
    ./packages.nix
    ./localsend.nix
    ./typst.nix
    (lib.mkRenamedOptionModule ["apps" "toolkits" "vm-managers" "enable"] ["programs" "virt-manager" "enable"])
    ./disk.nix
    ./safeeyes.nix
  ];
}
