# nixcfg — 模块化 NixOS 配置

功能实现在模块中，共同默认值放在预设中，单台机器的选择放在 `host/<name>/configuration.nix`。

## 目录分层

- `core/`：系统底座、主用户（`core.user.username`）与硬件显示契约（`core.host.scale` / `core.host.monitors`）
- `modules/`、`desktop/`、`apps/`：能力模块层，`__*__.nix` 仅负责显式 `imports` 与按需拉起共享资源，功能按需启用
- `profile/`：共享预设，互相不 import（`lite` 最小可用桌面、`daily` 日用增量、`dev` 六种语言 + Zsh + 容器、`allin` 全功能预设）
- `host/`：`common.nix` 注册能力层，`<name>/` 为各主机入口（`lap`、`pc`、`hjl`、`install-iso`）
- `secrets/__secrets__.nix`：管理 sops 密钥与 age 配置

## 查看和调整配置

```bash
nix run .#matrix
nix eval --json .#nixosConfigurations.pc.options.apps.services.remote.cloudflared.enable.files
nix eval --raw .#checks.x86_64-linux.features.drvPath
```

矩阵按主机列出求值后的功能开关（`on` 开启，`-` 关闭），不代表进程运行状态。第二条命令显示生效定义的位置，第三条检查预设覆盖、旧接口、端口和 ISO 凭据。

`lap`、`pc`、`hjl` 导入 `lite`、`daily`、`dev`。只在某台机器关闭 Java 或 Zed 时，在该主机写 `modules.lang.java.enable = false;` 或 `desktop.editor.zed.enable = false;`。旧 `modules.lang.list` 仍提供语言默认值，独立开关优先。虚拟机管理器使用原生 `programs.virt-manager.enable`，旧 `apps.toolkits.vm-managers.enable` 会提示迁移。

- `apps.services.ai.apiKeyEnv.enable` 默认跟随 CLI 工具。ISO 显式关闭凭据注入，保留 OpenCode 和共享技能。
- `apps.services.remote.private.streaming` 下分别设置 `moonlight` 和 `sunshine`。旧的 `enable = false;` 仍能禁用两者。
- 仅开启 EasyTier 不再放行 6080、25565。三台日用机显式导入 `host/private-ports.nix` 保留手动服务的接口规则。自动启动 noVNC 时，VNC 模块按监听地址放行 6080。设置 `easytier.relayTunnel` 会同时启用 Cloudflared。
- Niri 和 Labwc 的 Mod+E 优先打开 Thunar，缺少 Thunar 时使用 Kitty 启动 Yazi。两种方式均不可用时省略绑定。

## 作为下游 Flake 框架引用

`flake.nix` 导出了 `lib.mkSystem` 与 `nixosModules.{common, lite, daily, dev, allin}`，独立个人仓库可直接作为底座引用，无需重复锁 `nixpkgs` / `home-manager` / `sops-nix`：

```nix
{
  inputs.nixcfg.url = "github:jbbccl/nixcfg";

  outputs = { nixcfg, ... }: {
    nixosConfigurations.myhost = nixcfg.lib.mkSystem "myhost" [
      nixcfg.nixosModules.common
      nixcfg.nixosModules.lite
      nixcfg.nixosModules.daily
      ./host/myhost/configuration.nix
    ];
  };
}
```

下游主机的 `configuration.nix` 只需声明 `core.user.username`、`secrets.path = ./secrets;` 以及各自的硬件和模块开关；同步上游更新时执行：

```bash
nix flake update nixcfg
sudo nixos-rebuild switch --flake .#myhost
```
