# nixcfg — 模块化 NixOS 配置

功能实现在模块中，共同默认值放在预设中，单台机器的选择放在 `host/<name>/configuration.nix`。

## 目录分层

- `core/`：主用户`core.user.username`与分辨率
- `features/`：按用途组织的可选功能
- `profile/`：共享预设
- `host/`：`common.nix` 注册能力
- `secrets/__secrets__.nix`：管理 sops 密钥与 age 配置

## 查看和调整配置

```bash
nix run .#matrix
nix run .#explain -- pc cloudflared
nix eval --raw .#checks.x86_64-linux.features.drvPath
```

### 主机只写差异

功能统一使用 `features.<名称>.enable`。主机导入 `lite`、`daily` 和 `dev`，每个默认值都可单独覆盖。


## 主机同步

`daily` 默认启用同步功能。Codex 和 DSH 在各自模块中声明会话类型和默认路径，启用应用本身不会授权共享。三台日用机导入 [host/sync.nix](host/sync.nix)，在这里分配每项资源的工作主机和中转主机。
**启用前先初始化**
```bash
nix run .#sync-id
```
主机有同步资源后提供`syncctl`
```bash
syncctl push minecraft                # 来源端发布版本
syncctl undo minecraft                # 撤销本机刚推送的版本，保留工作目录
syncctl status                        # 查看本地版本、已收到的分支和本地改动
syncctl pull minecraft                # 接收端应用，遇到本地改动或分叉则停止
syncctl history minecraft             # * 标记分支顶端
syncctl export minecraft 12ab34 ~/world-copy  # 用 history 显示的版本前缀导出
syncctl resolve minecraft             # 在一端选择并确认，另一端收到后 pull
syncctl restore minecraft 12ab34      # 从历史创建新版本，保留原历史
```

运行 `python3 features/network/sync/test_sync.py` 可在临时目录模拟两台主机，无需启动服务。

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
