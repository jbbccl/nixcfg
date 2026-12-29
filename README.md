# nixcfg

## 配置主机

在 `host/<主机名>/configuration.nix` 中设置功能开关，例如 `features.codex.enable = true;`。

```bash
nix run .#matrix                  # 查看各主机的功能开关
nix run .#explain -- pc cloudflared  # 查询某项配置来自哪里
nix eval --raw .#checks.x86_64-linux.features.drvPath
nix eval .#nixosConfigurations.lap.config.system.build.toplevel.drvPath
```

## 同步

首次使用时，在每台参与主机的仓库根目录以普通用户运行 `nix run .#sync-id`。提交已暂存的身份文件，让各机更新到包含双方身份的配置并应用。

用 `easync` 查看连接和同步进度。AI 会话自动同步。交接 Minecraft 存档前先退出游戏，等传输完成再在另一台机器拉取。

| 操作 | 命令 |
| --- | --- |
| 在原机发布存档 | `easync push minecraft` |
| 在另一台机器接收 | `easync pull minecraft` |
| 查看版本前缀 | `easync list minecraft` |
| 导出副本到新目录 | `easync export minecraft <前缀> ~/world-copy` |
| 恢复旧存档并发布为新版本 | `easync restore minecraft <前缀>` |

[配置共享、处理分叉和迁移存档](features/network/sync/README.md)

## 在下游 Flake 中使用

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

在主机配置中设置 `core.user.username`、`secrets.path` 和硬件配置。更新并应用时运行以下命令。

```bash
nix flake update nixcfg
sudo nixos-rebuild switch --flake .#myhost
```
