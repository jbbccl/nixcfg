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

应用模块声明共享路径和忽略规则，[host/sync.nix](host/sync.nix) 指定参与主机。系统基于 EasyTier 私网 IP 自动发现并绑定对端（Syncthing 事件流长连接 + NetworkManager 联网与休眠唤醒触发，零轮询；重装换证自动换绑，移出 `hosts` 自动撤权）。Codex 在下次启动时补录同步来的会话。

用 `eznc` 查看 EasyTier 连接、对端信任状态与 Syncthing 同步进度。当前 `agy`、`codex`、`dsh`、`minecraft` 均默认为 `direct` 实时同步；如需防双端离线拼接，可在 [host/sync.nix](host/sync.nix) 为对应共享设置 `mode = "zstd"`，再用以下命令手工交接快照：

| 操作 | 命令 |
| --- | --- |
| 查看快照状态与历史 | `eznc list <共享名>` |
| 在原机发布快照 | `eznc push <共享名>` |
| 在另一台机器接收 | `eznc pull <共享名>` |
| 选定分支或回滚旧版 | `eznc pull <共享名> --choose <前缀>` |

手工删除或替换同步目录（触发 `folder marker missing`）或需清空本机重拉时，运行 `eznc reset [共享名]` 重置本机索引、补齐 `.stfolder`/`.stignore` 并重连对端（不向对端广播删除）。

[配置共享与快照说明](features/network/sync/README.md)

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
