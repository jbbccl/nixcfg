# 游戏存档交接

## Ludusavi

`lap` 和 `pc` 启用 `features.ludusavi.enable`。用 `ludu` 在两台机器间手动交接存档快照。正式 Minecraft 存档仍由三台主机直连同步，试用时请用独立副本。

### 用短名交接

用 `ludu map <本机目录> <短名>` 在每台机器上绑定一次。源端目录名可以包含空格，接收端目录可以尚未创建。

```bash
# lap
ludu map "$HOME/.local/share/ludusavi/trial/float copy" mc/save1
ludu push /mc/save1

# pc，等 eznc 显示 ludusavi 共享同步完成后拉取
ludu map ~/Game/saves/world1 mc/save1
ludu list /mc/save1
ludu pull /mc/save1 --preview
ludu pull /mc/save1
```

短名前的 `/` 表示使用映射。不带斜杠的名称按本机路径解析。上述备份存放在 `~/.local/share/ludusavi/backups/lap/mc/save1/`。映射只保存在本机的 `~/.local/state/ludu/`。换路径时先运行 `ludu unmap /mc/save1`，再重新绑定。解除映射会保留原存档和备份。

### 直接用目录名交接

用 Bash 复制一份独立存档。以下命令遇到已有试用目录会停止。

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

目录末级名称作为备份名。两端的父目录可以不同，同一台主机上的存档名称需要唯一。

### 命令

- `ludu push <路径>` 只写本机的备份子目录，忽略存档根目录的 `session.lock`。支持 `--preview`。
- `ludu list <路径>` 按时间列出所有参与主机的版本，包含本机。标为「缺失」的 ZIP 可能仍在传输。
- `ludu pull <路径>` 默认从对端拉取。只有一个对端的最新版本可用时自动选取，多个可用时提示选择。没有可用对端时停止。支持 `--preview`、`--from <主机>`、`--backup <版本ID>`。可以用 `--from` 指定本机版本。
- `ludu map <本机目录> <短名>` 保存本机路径映射。
- `ludu unmap <短名>` 解除映射，不删除原存档或备份。

Ludusavi 逐文件恢复。实际拉取前请移走已有的非空目录，避免旧文件残留。预览不会写入存档。

### 同步目录

Syncthing 共享 `~/.local/share/ludusavi/backups/`，每台主机在 `<主机名>/<存档名>/` 下各保留 5 份完整 ZIP。新增参与主机时，在该机启用 `features.ludusavi.enable` 并加入 [host/sync.nix](../../host/sync.nix) 的 `ludusavi.hosts`，再更新各端配置。授权涵盖整个备份目录，包括其他游戏和历史版本。

Home Manager 管理 `~/.config/ludusavi/config.yaml`。Ludusavi 路径重定向由 `ludu` 在运行时生成，请用 `ludu pull` 恢复这些备份。
