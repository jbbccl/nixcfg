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

首次启动同步会在本机生成并保留 Syncthing 身份。用 `easync id` 查看设备 ID。配对时双方各运行一次 `easync pair <主机名>`，先核对命令显示的候选 ID 与对方 `easync id` 输出，再确认：

- lap 运行 `easync pair pc`，pc 运行 `easync pair lap`
- hjl 运行 `easync pair pc`，pc 运行 `easync pair hjl`

用 `easync unpair <主机名>` 取消配对。

用 `easync` 查看连接和同步进度。交接 Minecraft 存档前先退出游戏，等传输完成再在另一台机器拉取。

| 操作 | 命令 |
| --- | --- |
| 在原机发布存档 | `easync push minecraft` |
| 在另一台机器接收 | `easync pull minecraft` |
| 查看版本前缀 | `easync list minecraft` |
| 导出副本到新目录 | `easync export minecraft <前缀> ~/world-copy` |
| 恢复旧存档并发布为新版本 | `easync restore minecraft <前缀>` |

[配置共享、配对原理和迁移说明](features/network/sync/README.md)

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
