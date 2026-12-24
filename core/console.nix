{pkgs, ...}: {
  console = {
    enable = true;
    earlySetup = true;
    font = "ter-v22b";
    packages = [pkgs.terminus_font];
    useXkbConfig = true;
    # Catppuccin Macchiato 16-color TTY palette
    colors = [
      "24273a" "ed8796" "a6da95" "eed49f" "8aadf4" "f5bde6" "8bd5ca" "b8c0e0"
      "5b6078" "ed8796" "a6da95" "eed49f" "8aadf4" "f5bde6" "8bd5ca" "a5adcb"
    ];
  };
}
