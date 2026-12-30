# 主机同步

## 共享配置

`daily` 默认启用 `features.sync`。应用模块声明相对主目录的路径和忽略规则，[host/sync.nix](../../../host/sync.nix) 分配参与主机并选择同步模式：

| 资源 | 参与主机 | 模式 |
| --- | --- | --- |
| `agy`、`codex`、`dsh` | 启用了相应应用的 `lap`、`pc` | `direct`：实时直连同步，保留 30 天阶梯历史 |
| `minecraft` | `lap`、`pc`、`hjl` | `direct`：实时直连同步（需防双端离线拼接时可设为 `zstd`） |

若各主机目录路径不同，可在 [host/sync.nix](../../../host/sync.nix) 按 `${hostName}` 映射（或在单机 `host/<主机>/configuration.nix` 覆盖 `features.sync.shares.<共享名>.path`）：

```nix
features.sync.shares.minecraft.path =
  { pc = "Game/Mite/saves/float copy"; lap = "Games/saves/my-world"; hjl = ".minecraft/saves/world"; }.${hostName} or null;
```

本机存在共享资源时 Syncthing 自动启动，并在 `~/.local/state/syncthing` 持久保存身份。

## 自动配对与状态

无需填写设备 ID 或手动配对。声明共享与 `hosts` 后，`syncthing-autopair` 基于 EasyTier 私网 IP 自动发现并绑定对端（通过 Syncthing 事件流长连接监听对端连入，并由 NetworkManager 联网与休眠唤醒信号触发重检，零轮询）；对端重装换证时自动换绑，移出 `hosts` 时自动撤权。

运行 `easync` 查看 EasyTier 对端、对端信任状态、Syncthing 同步进度（以及启用 `mode = "zstd"` 时的快照状态）；`syncthing browser` 可打开本机管理界面。

## 快照交接（`mode = "zstd"`）

为共享配置 `mode = "zstd"` 后，改为整包手动交接以防双端离线拼接：

1. 关闭相关应用，在原机运行 `easync push <共享名>`，用 `easync` 确认传输完成。
2. 在接收端运行 `easync pull <共享名>` 整包替换目录（若本地有未发布改动，输入 `discard` 才会覆盖）。
3. `easync list <共享名>` 查看历史版本（`*` 为分支顶端）：
   - **解决离线分叉 / 回滚历史版本**：运行 `easync pull <共享名> --choose <前缀>` 选定任意 `cached` 快照并发布为新顶端。
   - **旁路查看旧档**：直接从 `~/.local/share/easync/<共享名>/*.tar.zst` 解压到外部目录即可。

Syncthing 同步 `~/.local/share/easync/<共享名>` 下的 `.tar.zst` 与 `.json` 清单，本机当前版本记在 `~/.local/state/easync/<共享名>.head`。`keep`（默认 5）沿版本关系保留最近的快照包及所有分支顶端。
