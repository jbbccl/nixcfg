# 主机同步

## 共享配置

`daily` 默认启用 `features.sync`。应用模块声明相对主目录的路径和忽略规则，[host/sync.nix](../../../host/sync.nix) 分配参与主机并选择同步模式：

| 资源 | 参与主机 | 模式 |
| --- | --- | --- |
| `agy`、`agy-annotations`、`codex`、`dsh` | 启用了相应应用的 `lap`、`pc` | `direct`：实时直连同步，保留 30 天阶梯历史 |
| `minecraft` | 启用了 HMCL 的 `lap`、`pc`、`hjl` | `direct`：实时直连同步（需防双端离线拼接时可设为 `zstd`） |
| `ludusavi` | 启用了 Ludusavi 的 `lap`、`pc` | `direct`：同步 [Ludusavi 试用备份](../../../README.md#试用-ludusavi)，按发布主机分目录 |

若各主机目录路径不同，可在 [host/sync.nix](../../../host/sync.nix) 按 `${hostName}` 映射（或在单机 `host/<主机>/configuration.nix` 覆盖 `features.sync.shares.<共享名>.path`）：

```nix
features.sync.shares.minecraft.path =
  { pc = "Game/Mite/saves/float copy"; lap = "Games/saves/my-world"; hjl = ".minecraft/saves/world"; }.${hostName} or null;
```

本机存在共享资源时 Syncthing 自动启动，并在 `~/.local/state/syncthing` 持久保存身份。

## Codex 会话

默认只同步 `~/.codex/sessions`。文件到达或快照拉取完成后，[Codex 启动脚本](../../development/ai/codex/codex.nix) 在下次启动时通过本机 `thread/read` 补录缺失索引。若设置了 `CODEX_HOME`，请让共享路径对应其下的 `sessions` 目录。SQLite 数据库、登录凭据和本机归档保持独立。

已打开的 Codex 需要重启。也可以直接运行 `codex resume --all`，同时查看其他工作目录的对话。子代理和附属会话不会单独列为主对话。避免在两台机器同时续写同一对话，Syncthing 的冲突副本不会被自动合并。

## 自动配对与状态

声明共享与 `hosts` 后，`syncthing-autopair` 通过 EasyTier 私网 IP 自动配对。启动时快速探测后，仍缺少设备 ID 的主机从 30 秒开始加倍重试，最长间隔 5 分钟。配齐后停止定时探测，由 Syncthing 事件、NetworkManager 联网和休眠唤醒触发重检。对端重装换证会自动换绑，手动暂停的设备保持暂停。

从 `hosts` 移除主机会撤销其访问权。本机在 `~/.local/state/easync/managed-folders` 记录托管的目录 ID，下次配置时会取消已删除或改名的旧共享，保留本地文件。首次升级前已删除的声明没有记录，需在 Syncthing 管理界面核对遗留共享。

`eznc` 和 `eznc status` 只读取 EasyTier 对端、配对状态、Syncthing 进度及快照状态，不触发扫描。刚改动的文件可能尚未计入进度。`syncthing browser` 可打开本机管理界面。

## 暂停、恢复同步与重置索引

`eznc pause <共享名>` 和 `eznc resume <共享名>` 只修改本机该共享的 Syncthing 目录暂停状态。`direct` 控制应用目录的同步，`zstd` 控制快照目录的传输。暂停期间仍可在本机操作快照。

遇到 `folder marker missing` 时，运行 `eznc reset <共享名>` 重建索引和 `.stfolder`，并为直连目录补齐 `.stignore`。省略共享名会重置所有本机共享。重置保留原有暂停状态。若重建中途失败，修复报错后重新执行即可。

## 手动重拉直连存档

以 `minecraft` 为例，先关闭各端游戏，确认对端仍有完整存档。以下步骤只在需要重拉的机器上执行。

1. 运行 `eznc pause minecraft`，用 `eznc` 确认该目录显示 `Paused`。
2. 将整个旧存档目录移到共享范围之外，保留备份。隐藏的历史目录 `.stversions` 也会随之移走。
3. 运行 `eznc reset minecraft`，共享会保持暂停。若备份中有 `.stversions`，此时将它移回新目录以保留历史。
4. 运行 `eznc resume minecraft`，用 `eznc` 查看进度。核对新存档后再处理旧副本。

## 历史恢复（`direct`）

先关闭各端游戏或相关应用，确保本机该共享已恢复同步。

- **删除已传到其他机器**。在收到删除的机器运行 `eznc restore minecraft`。逐项核对缺失文件及其最近的归档时间，输入 `restore` 才会补回并同步。已有文件会跳过，列表可能包含更早主动删除的文件。只需恢复一个文件时可改用下一条命令。
- **选择单个文件的旧版**。运行 `eznc restore minecraft level.dat`，也可指定 `region/r.0.0.mca` 等共享内相对路径。选择版本序号，再输入 `restore` 确认覆盖。恢复结果会同步到其他机器。

[Syncthing 的版本历史](https://docs.syncthing.net/users/versioning.html)只记录本机接收到的远端覆盖和删除。发起删除的机器可能没有对应历史。逐文件恢复无法保证整个世界处于同一时间点。恢复的文件会使用当前修改时间，以免重建索引后旧删除记录再次胜出。重置索引或重拉都无法撤回已传播的删除。

## 快照交接（`mode = "zstd"`）

为共享配置 `mode = "zstd"` 后，改为整包手动交接以防双端离线拼接：

1. 关闭相关应用，在原机运行 `eznc push <共享名>`，用 `eznc` 确认传输完成。
2. 在接收端运行 `eznc pull <共享名>` 整包替换目录（若本地有未发布改动，输入 `discard` 才会覆盖）。
3. `eznc list <共享名>` 查看历史版本（`*` 为分支顶端）：
   - **解决离线分叉 / 回滚历史版本**：运行 `eznc pull <共享名> --choose <前缀>` 选定任意 `cached` 快照并发布为新顶端。
   - **查看旧快照**：直接从 `~/.local/share/easync/<共享名>/*.tar.zst` 解压到外部目录即可。

替换目录时，`discard` 也不会授权删除被忽略的应用文件。例如 [HMCL](../../games/hmcl.nix) 忽略的 `session.lock` 若仍在本地，请先确认游戏已关闭，再将锁文件移出目录后重试。

若交换目录后发现旧目录发生变化或无法校验，`pull` 会报告已安装新快照并给出保留的旧目录路径。先核对旧目录中的改动，再决定如何处理。本机版本记录此时尚未更新。

Syncthing 同步 `~/.local/share/easync/<共享名>` 下的 `.tar.zst` 与 `.json` 清单，本机当前版本记在 `~/.local/state/easync/<共享名>.head`。仅发布新版本时清理旧包，按 `keep`（默认 5）保留最近的快照包及所有分支顶端。普通拉取不清理。
