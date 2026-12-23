# nixcfg — 模块化 NixOS 配置

赛博积木架构：能力层全默认关闭 + `host/common.nix` 能力层注册 + `profile/{lite,daily,allin}.nix` 预设组合 + 各主机 `configuration.nix` 按模块独立拆装。

## 目录分层

- `core/`：系统底座、主用户（`core.user.username`）与硬件显示契约（`core.host.scale` / `core.host.monitors`）
- `modules/`、`desktop/`、`apps/`：能力模块层，`__*__.nix` 仅负责显式 `imports` 与按需拉起共享资源，所有叶子模块默认 `false`
- `profile/`：共享预设，互相不 import（`lite` 最小可用桌面、`daily` 日用增量、`allin` 显式开启全部开关）
- `host/`：`common.nix` 注册能力层，`<name>/` 为各主机入口（`lap`、`pc`、`hjl`、`install-iso`）
- `secrets/__secrets__.nix`：管理 sops 密钥与 age 配置

## 作为下游 Flake 框架引用

`flake.nix` 导出了 `lib.mkSystem` 与 `nixosModules.{common, lite, daily, allin}`，独立个人仓库可直接作为底座引用，无需重复锁 `nixpkgs` / `home-manager` / `sops-nix`：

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
