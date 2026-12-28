{
  config,
  lib,
  options,
  username,
  ...
}: let
  cfg = config.features.kitty;
in {
  options.features.kitty.enable = lib.mkEnableOption "kitty terminal";

  config = lib.mkIf cfg.enable {
    features = lib.optionalAttrs (options ? features.wm.terminal) {
      wm.terminal = lib.mkDefault ["kitty"];
    };

    home-manager.users.${username} = {
      programs.kitty = lib.mkForce {
        enable = true;
        extraConfig = ''
          include	current-theme.conf

          font_size			14
          font_family			Maple Mono NF CN ExtraLight
          bold_font			Maple Mono NF CN Bold
          italic_font			Maple Mono NF CN Italic
          bold_italic_font		Maple Mono NF CN Bold Italic
          font_features		MapleMono-NF-CN-ExtraLight +cv01 +ss02 +ss04 +ss05 +zero
          font_features		MapleMono-NF-CN-Bold +cv01 +ss02 +ss04 +ss05 +zero
          font_features		MapleMono-NF-CN-Italic +cv01 +ss02 +ss04 +ss05 +zero
          font_features		MapleMono-NF-CN-BoldItalic +cv01 +ss02 +ss04 +ss05 +zero

          remember_window_size		yes
          window_padding_width		0
          background_opacity			0.80
          background_blur				32

          tab_bar_edge                top
          tab_bar_style               powerline
          tab_powerline_style         slanted

          map ctrl+shift+\  launch --location=hsplit --cwd=current
          map ctrl+shift+'  launch --location=vsplit --cwd=current
          map ctrl+shift+;  launch --location=split --cwd=current
          map cmd+1 combine : send_key ctrl+space : send_key 1
          map home send_text all \x1b[H
          map end send_text all \x1b[F

          mouse_map left click grabbed,ungrabbed discard_event
          mouse_map ctrl+left press grabbed discard_event
          mouse_map ctrl+left release ungrabbed mouse_handle_click selection link prompt
        '';
      };

      xdg.configFile."kitty/current-theme.conf" = {
        force = true;
        source = ./config/current-theme.conf;
      };
    };

    xdg.terminal-exec = {
      enable = lib.mkDefault true;
      settings.default = ["kitty.desktop"];
    };
    xdg.mime.defaultApplications."x-scheme-handler/terminal" = lib.mkDefault "kitty.desktop";
    environment.sessionVariables = {
      TERMINAL = lib.mkDefault "kitty";
    };
  };
}
