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

应用模块声明共享路径和忽略规则，[host/sync.nix](host/sync.nix) 指定参与主机。系统通过 EasyTier 私网 IP 自动配对，仅对尚未配对的主机定时重试。配齐后由 Syncthing 事件、联网和唤醒触发重检。重装换证会自动换绑，移出 `hosts` 会自动撤权。Codex 在下次启动时补录同步来的会话。

用 `eznc` 查看 EasyTier 连接、对端信任状态与 Syncthing 同步进度。当前 `agy`、`codex`、`dsh`、`minecraft` 均默认为 `direct` 实时同步；如需防双端离线拼接，可在 [host/sync.nix](host/sync.nix) 为对应共享设置 `mode = "zstd"`，再用以下命令手工交接快照：

| 操作 | 命令 |
| --- | --- |
| 查看快照状态与历史 | `eznc list <共享名>` |
| 在原机发布快照 | `eznc push <共享名>` |
| 在另一台机器接收 | `eznc pull <共享名>` |
| 选定分支或回滚旧版 | `eznc pull <共享名> --choose <前缀>` |

`eznc pause <共享名>` 和 `eznc resume <共享名>` 只暂停或恢复本机该共享的同步。对 `zstd` 共享，两条命令控制快照目录的传输。遇到 `folder marker missing` 时用 `eznc reset [共享名]` 重建本机索引和目录标记。

重拉直连存档前请关闭游戏，确认对端有完整副本。先用 `eznc pause minecraft` 暂停同步，移走旧目录，再运行 `eznc reset minecraft`。将旧目录中的 `.stversions`（如有）移回新目录后，运行 `eznc resume minecraft`。若删除已传到对端，请在收到删除的主机上恢复历史。

| 直连存档操作 | 命令 |
| --- | --- |
| 预览并补回缺失文件各自的最近版本 | `eznc restore minecraft` |
| 选择单个文件的历史版本 | `eznc restore minecraft level.dat` |

[配置共享与快照说明](features/network/sync/README.md)

### 试用 Ludusavi

`lap` 和 `pc` 启用 `features.ludusavi.enable`。用 `ludu` 直接传本机存档目录，末级目录名就是备份名。两端的父目录可以不同，同一台主机上不同游戏的存档需用不同名字。无需逐个修改 Nix。

正式 Minecraft 存档仍由三台主机直连同步。首次试用请关闭游戏，等同步完成，在 `lap` 用 Bash 复制一份独立存档。以下命令遇到已有试用目录会停止。

```bash
trial="$HOME/.local/share/ludusavi/trial"
mkdir -p "$trial" && mkdir "$trial/mc-test" &&
  rsync -rt --exclude=.stfolder --exclude=.stignore --exclude=.stversions --exclude='.syncthing.*' --exclude=session.lock \
    "$HOME/Game/Mite/.minecraft/MITE/saves/1.6.4/float copy/" "$trial/mc-test/"
```

在 `lap` 发布。等 `eznc` 显示 `ludusavi` 共享传完，再在 `pc` 查看和拉取。

```bash
# lap
ludu push ~/.local/share/ludusavi/trial/mc-test

# pc
ludu list ~/Game/saves/mc-test
ludu pull ~/Game/saves/mc-test --preview
ludu pull ~/Game/saves/mc-test
```

`push` 只写本机的备份子目录，忽略存档根目录的 `session.lock`，支持 `--preview`。Ludusavi 逐文件恢复，实际拉取前请移走已有的非空目录。预览不会写入存档。

`list` 按时间列出所有参与主机（含本机）的版本。标为「缺失」的 ZIP 可能仍在传输。`pull` 默认只从对端拉取。只有一个对端的最新版本可用时自动选取，多个可用时列出各自的最新版本供选择，回车取消。没有可用对端时会停止。指定 `--backup` 时只考虑该版本。

用 `--from` 直接选择来源，也可以指定本机恢复自己的备份。例如在 `pc` 上：

```bash
ludu pull ~/Game/saves/mc-test --from lap --preview
ludu pull ~/Game/saves/mc-test --from pc --backup '版本ID'
```

Syncthing 共享 `~/.local/share/ludusavi/backups/`，每台主机在 `<主机名>/<存档名>/` 各保留 5 份完整 ZIP。新增参与主机时，在该机启用 `features.ludusavi.enable` 并加入 [host/sync.nix](host/sync.nix) 的 `ludusavi.hosts`，再更新各端配置。授权涵盖整个备份目录，包括其他游戏和历史版本。

Home Manager 管理 `~/.config/ludusavi/config.yaml`。路径映射由 `ludu` 临时生成，请用 `ludu pull` 恢复这些备份。旧的 `minecraft` 备份仍可用同名目标目录拉取。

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
