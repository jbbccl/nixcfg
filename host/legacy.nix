{lib, ...}: let
  alias = old: new:
    lib.mkAliasOptionModule (lib.splitString "." old) (["features"] ++ lib.splitString "." new);
  group = prefix: map (name: alias "${prefix}.${name}" name);
in {
  imports = lib.concatLists [
    (group "modules.lang" ["c-cpp.enable" "go.enable" "java.enable" "javascript.enable" "python.enable" "rust.enable"])
    (group "modules.services" ["audio.enable" "audio.bluetooth" "kmscon.enable" "ssh.enable" "xkb.enable"])
    (group "modules.shells" ["fish.enable" "git.enable" "zsh.enable"])
    (group "modules.virtual" ["container.enable" "i915-sriov.enable" "kvm.enable" "nix-ld.enable" "portable.enable" "waydroid.enable"])

    (group "desktop.base" ["gtk.enable" "gtk.themeName" "gtk.themePackage" "qt.enable" "qt.kvantumName" "qt.kvantumPackage" "qt.style"])
    (map (name: alias "desktop.base.${name}" "theme.${name}") ["cursorName" "cursorSize" "fontName" "fontSize" "iconThemeName"])
    (group "desktop.browser" ["brave.enable"])
    (group "desktop.dispMgr" ["noctalia-greeter.enable"])
    (group "desktop.editor" ["neovim.enable" "vscodium.enable" "zed.enable"])
    (group "desktop.fileMgr" ["thunar.enable" "yazi.enable"])
    (group "desktop.input" ["fcitx5.enable" "rime.enable" "rime.shareDir"])
    (group "desktop.media" ["gwenview.enable" "mpv.enable"])
    (group "desktop.shell.wall" ["awww.enable" "waypaper.enable"])
    (group "desktop.term" ["kitty.enable"])
    (group "desktop.winMgr" ["labwc.enable" "niri.enable" "niri.mouseAccelSpeed"])
    (group "desktop.winMgr.base" ["polkit.enable" "xdg.enable" "xwayland.enable"])

    (group "apps.game" [
      "gamepad.autoStart" "gamepad.device" "gamepad.enable" "gamepad.keymap" "gamepad.toggleKey"
      "hmcl.enable" "linuwowo.enable" "steam.enable" "wine.enable" "wine.package"
    ])
    (group "apps.pentest" ["wireshark.enable" "yakit.chromePath" "yakit.enable" "yakit.keepFetchInputs"])
    (group "apps.services.ai" ["antigravity.enable" "apiKeyEnv.enable" "codex.enable" "dsh.enable" "opencode.enable" "pi.enable"])
    (group "apps.services.k8s" ["k3s.enable" "kind.enable"])
    (group "apps.services.proxy" [
      "mihomo.dnsMode" "mihomo.enable" "mihomo.tun.excludeInterface" "mihomo.tun.excludeUid" "mihomo.tun.routeExcludeAddress"
    ])
    (group "apps.services.remote" ["cloudflared.default" "cloudflared.enable" "cloudflared.ingress" "cloudflared.tunnelName"])
    (group "apps.services.remote.private" [
      "easytier.enable" "easytier.ipv4" "easytier.peerSecrets" "easytier.peers" "easytier.relayTunnel"
      "vnc.auto" "vnc.enable"
    ])
    (group "apps.toolkits" ["disk.enable" "localsend.enable" "safeeyes.enable" "typst.enable"])
    [
      (lib.mkRenamedOptionModule ["apps" "toolkits" "vm-managers" "enable"] ["programs" "virt-manager" "enable"])
      (alias "desktop.base.theme" "theme.mode")
      (alias "desktop.browser.default" "browser.default")
      (alias "desktop.shell._noctalia.enable" "noctalia.enable")
      (alias "apps.pentest.packages.enable" "pentest-packages.enable")
      (alias "apps.toolkits.packages.enable" "desktop-packages.enable")
      (alias "apps.services.remote.private.streaming.sunshine" "sunshine.enable")
      (alias "apps.services.remote.private.streaming.moonlight" "moonlight.enable")
    ]
  ];
}
