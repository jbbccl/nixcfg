{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.features.audio;
in {
  options.features.audio = {
    enable = lib.mkEnableOption "audio (pipewire)";
    bluetooth = lib.mkEnableOption "bluetooth support";
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      security.rtkit.enable = true;

      services.pipewire = {
        enable = true;
        alsa.enable = true;
        alsa.support32Bit = true;
        pulse.enable = true;
        # 避免 SOF UCM 声卡持久化锁定单个 profile，导致插拔耳机无法自动切换
        wireplumber.extraConfig."10-no-restore-profile" = {
          "wireplumber.settings" = {
            "device.restore-profile" = false;
          };
        };
      };
    }

    (lib.mkIf cfg.bluetooth {
      services.pipewire.wireplumber.extraConfig."10-bluez" = {
        "monitor.bluez.properties" = {
          "bluez5.enable-sbc-xq" = true;
          "bluez5.enable-msbc" = true;
          "bluez5.enable-hw-volume" = false;
          "bluez5.roles" = ["hsp_hs" "hsp_ag" "hfp_hf" "hfp_ag" "a2dp_sink" "a2dp_source"];
        };
      };

      hardware.bluetooth = {
        enable = true;
        powerOnBoot = true;
        settings = {
          General = {
            Experimental = true;
            FastConnectable = true;
            Privacy = "device";
          };
        };
      };

      environment.systemPackages = with pkgs; [bluetuith];
    })
  ]);
}
