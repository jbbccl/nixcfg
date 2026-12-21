{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.apps.game.linuwowo;

  luwSrc = pkgs.fetchFromGitHub {
    owner = "loystonpais";
    repo = "linuwowo";
    rev = "edbce651b3816ca08f2c8d243b045caef6710858";
    hash = "sha256-j4X2kQvftZ1GTBrgHDdm4bgTq+IUwQWAoz40FLoWhBQ=";
  };

  protonName = "GE-Proton11-1-LinUwUx-patch";
  protonUrl = "https://github.com/loystonpais/linuwowo/releases/download/${protonName}/${protonName}.tar.gz";
  protonSha256 = "3d24c0e2a28984d75b1e041ffcb8503263224aeed71ef13a23654a1af493c8c7";
  protonDir = "/home/${username}/.local/share/linuwowo/${protonName}";

  linuwowoRun = pkgs.writeShellScriptBin "linuwowo-run" ''
    set -euo pipefail
    proton_dir="${protonDir}"
    if [ ! -x "$proton_dir/proton" ]; then
      cache_dir="$HOME/.cache/linuwowo"
      tarball="$cache_dir/${protonName}.tar.gz"
      mkdir -p "$cache_dir" "$(dirname "$proton_dir")"
      ${lib.getExe pkgs.aria2} -c -x 16 -s 16 -k 4M --file-allocation=none \
        --checksum="sha-256=${protonSha256}" \
        -d "$cache_dir" -o "${protonName}.tar.gz" "${protonUrl}"
      tmp="$(mktemp -d "$(dirname "$proton_dir")/.${protonName}.XXXXXX")"
      trap 'rm -rf "$tmp"' EXIT
      tar -xf "$tarball" --strip-components=1 -C "$tmp"
      rm -rf "$proton_dir"
      mv "$tmp" "$proton_dir"
      trap - EXIT
    fi
    [ $# -ge 1 ] || { echo "Proton ready: $proton_dir"; exit 0; }
    exe="$(realpath "$1")"
    shift
    cd "$(dirname "$exe")"
    export PROTONPATH="$proton_dir"
    export WINEPREFIX="''${WINEPREFIX:-$HOME/.local/share/linuwowo/prefix}"
    export GAMEID="''${GAMEID:-0}"
    export WINEDLLOVERRIDES="''${WINEDLLOVERRIDES:-dinput8=n,b;reflex=n,b;winmm=n,b;version=n,b}"
    # export PROTON_USE_SDL="''${PROTON_USE_SDL:-1}"
    # export SDL_GAMECONTROLLERCONFIG="''${SDL_GAMECONTROLLERCONFIG:-030000005e0400008e02000010010000,Microsoft X-Box 360 pad,a:b0,b:b1,x:b2,y:b3,back:b6,guide:b8,start:b7,leftstick:b9,rightstick:b10,leftshoulder:b4,rightshoulder:b5,dpup:h0.1,dpdown:h0.4,dpleft:h0.8,dpright:h0.2,leftx:a0,lefty:a1,rightx:a3,righty:a4,lefttrigger:a2,righttrigger:a5,platform:Linux,}"
    exec ${lib.getExe pkgs.umu-launcher} "$exe" "$@"
  '';

  kernel = config.boot.kernelPackages.kernel;
  # 走 kbuild modules_install 以生成 nixpkgs kmodigest 所需的 .ko.cer
  emulationPkg =
    (config.boot.kernelPackages.callPackage "${luwSrc}/cpuid-fault-emulation.nix" {})
    .overrideAttrs (_: {
      installPhase = ''
        make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build M=$PWD \
          ${lib.concatStringsSep " " (map lib.escapeShellArg (kernel.commonMakeFlags ++ [
            "KBUILD_OUTPUT=${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
            "DEPMOD=true"
            "INSTALL_MOD_STRIP=1"
          ]))} \
          INSTALL_MOD_PATH=$out INSTALL_MOD_DIR=extra modules_install
      '';
    });

  kmodPath = lib.makeBinPath (with pkgs; [kmod gnugrep]);
in {
  options.apps.game.linuwowo.enable = lib.mkEnableOption "LinUwUx runtime (AMD cpuid_fault_emulation + GE-Proton)";

  config = lib.mkIf cfg.enable {
    hardware.graphics.enable32Bit = true;
    environment.systemPackages = [linuwowoRun];

    boot.kernelParams = ["clearcpuid=umip"];
    boot.extraModulePackages = [emulationPkg];

    security.polkit.enable = true;
    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            action.lookup("unit") == "cpuid-fault-emulation.service" &&
            (action.lookup("verb") == "start" || action.lookup("verb") == "stop" || action.lookup("verb") == "restart") &&
            subject.user == "${username}") {
          return polkit.Result.YES;
        }
      });
    '';

    # 按需启停，避免抢占 KVM
    systemd.services.cpuid-fault-emulation = {
      description = "CPUID Fault Emulation";
      wantedBy = [];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = pkgs.writeShellScript "cpuid-fault-emulation-start" ''
          export PATH=${kmodPath}:$PATH
          modprobe -r kvm_amd kvm_intel kvm 2>/dev/null || true
          modprobe cpuid_fault_emulation
        '';
        ExecStop = pkgs.writeShellScript "cpuid-fault-emulation-stop" ''
          export PATH=${kmodPath}:$PATH
          modprobe -r cpuid_fault_emulation
          modprobe kvm 2>/dev/null || true
          grep -q AuthenticAMD /proc/cpuinfo && modprobe kvm_amd 2>/dev/null || modprobe kvm_intel 2>/dev/null || true
        '';
      };
    };

    home-manager.users.${username} = {config, ...}: {
      home.file = {
        ".config/heroic/tools/proton/${protonName}".source =
          config.lib.file.mkOutOfStoreSymlink protonDir;
        ".steam/root/compatibilitytools.d/${protonName}".source =
          config.lib.file.mkOutOfStoreSymlink protonDir;
      };
    };
  };
}
