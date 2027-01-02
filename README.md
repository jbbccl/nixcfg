# nixcfg

## 配置主机

在 `host/<主机名>/configuration.nix` 中设置功能开关，例如 `features.codex.enable = true;`。

```bash
nix run .#matrix                  # 查看各主机的功能开关
nix run .#explain -- pc cloudflared  # 查询某项配置来自哪里
nix run .#secrets                 # 按当前主机补齐缺失的 sops 文件与 YAML 键
nix eval --raw .#checks.x86_64-linux.features.drvPath
nix eval .#nixosConfigurations.lap.config.system.build.toplevel.drvPath
```

## 同步

应用模块声明共享路径和忽略规则，[host/sync.nix](host/sync.nix) 指定参与主机。系统通过 EasyTier 私网 IP 自动配对，仅对尚未配对的主机定时重试。配齐后由 Syncthing 事件、联网和唤醒触发重检。重装换证会自动换绑，移出 `hosts` 会自动撤权。Codex 在下次启动时补录同步来的会话。

用 `eznc` 查看 EasyTier 连接、对端信任状态与 Syncthing 同步进度。所有共享均实时双向同步，保留 30 天阶梯历史。需要手动交接整份存档时，可用 [Ludusavi](#试用-ludusavi) 管理独立存档副本。

`eznc pause <共享名>` 和 `eznc resume <共享名>` 只暂停或恢复本机该共享的同步。遇到 `folder marker missing` 时用 `eznc reset [共享名]` 重建本机索引和目录标记。

重拉直连存档前请关闭游戏，确认对端有完整副本。先用 `eznc pause minecraft` 暂停同步，移走旧目录，再运行 `eznc reset minecraft`。将旧目录中的 `.stversions`（如有）移回新目录后，运行 `eznc resume minecraft`。若删除已传到对端，请在收到删除的主机上恢复历史。

| 直连存档操作 | 命令 |
| --- | --- |
| 预览并补回缺失文件各自的最近版本 | `eznc restore minecraft` |
| 选择单个文件的历史版本 | `eznc restore minecraft level.dat` |

[共享配置与历史恢复说明](features/network/sync/README.md)

### Ludusavi

`lap` 和 `pc` 启用 Ludusavi，通过 Syncthing 交接存档快照。`ludu` 支持目录路径和本机短名映射。详细用法见 [游戏存档交接](features/games/README.md)。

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

语言工具链通过 `features.<语言>.enable` 单独配置，`allin` 默认启用全部六种工具链。
