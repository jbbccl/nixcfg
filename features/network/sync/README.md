# 主机同步

## 共享配置

`daily` 默认启用 `features.sync`。应用模块声明相对主目录的路径和忽略规则，[host/sync.nix](../../../host/sync.nix) 分配参与主机并选择同步模式：

| 资源 | 参与主机 | 模式 |
| --- | --- | --- |
| `agy`、`agy-annotations`、`codex`、`dsh` | 启用了相应应用的 `lap`、`pc` | `direct`：实时直连同步，保留 30 天阶梯历史 |
| `minecraft` | 启用了 HMCL 的 `lap`、`pc`、`hjl` | `direct`：实时直连同步（需防双端离线拼接时可设为 `zstd`） |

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

无需填写设备 ID 或手动配对。声明共享与 `hosts` 后，`syncthing-autopair` 基于 EasyTier 私网 IP 自动发现并绑定对端（通过 Syncthing 事件流长连接监听对端连入，并由 NetworkManager 联网与休眠唤醒信号触发重检，零轮询）；对端重装换证时自动换绑，移出 `hosts` 时自动撤权。

运行 `eznc` 查看 EasyTier 对端、对端信任状态、Syncthing 同步进度（以及启用 `mode = "zstd"` 时的快照状态）；`syncthing browser` 可打开本机管理界面。

手工删除/替换同步目录（触发 `folder marker missing`）或需清空本机从对端重拉时，运行 `eznc reset [共享名]` 重置本机目录索引、补齐 `.stfolder`/`.stignore` 并重连对端（不向对端广播删除）。

## 快照交接（`mode = "zstd"`）

为共享配置 `mode = "zstd"` 后，改为整包手动交接以防双端离线拼接：

1. 关闭相关应用，在原机运行 `eznc push <共享名>`，用 `eznc` 确认传输完成。
2. 在接收端运行 `eznc pull <共享名>` 整包替换目录（若本地有未发布改动，输入 `discard` 才会覆盖）。
3. `eznc list <共享名>` 查看历史版本（`*` 为分支顶端）：
   - **解决离线分叉 / 回滚历史版本**：运行 `eznc pull <共享名> --choose <前缀>` 选定任意 `cached` 快照并发布为新顶端。
   - **查看旧快照**：直接从 `~/.local/share/easync/<共享名>/*.tar.zst` 解压到外部目录即可。

替换目录时，`discard` 也不会授权删除被忽略的应用文件。例如 [HMCL](../../games/hmcl.nix) 忽略的 `session.lock` 若仍在本地，请先确认游戏已关闭，再将锁文件移出目录后重试。

Syncthing 同步 `~/.local/share/easync/<共享名>` 下的 `.tar.zst` 与 `.json` 清单，本机当前版本记在 `~/.local/state/easync/<共享名>.head`。`keep`（默认 5）沿版本关系保留最近的快照包及所有分支顶端。
