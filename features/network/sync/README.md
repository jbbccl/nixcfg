# 主机同步

## 共享配置

`daily` 默认启用 `features.sync`。应用模块声明相对主目录的路径和忽略规则，[host/sync.nix](../../../host/sync.nix) 分配参与主机并选择同步模式：

| 资源 | 参与主机 | 模式 |
| --- | --- | --- |
| `agy`、`codex`、`dsh` | 启用了相应应用的 `lap`、`pc` | `direct`：实时直连同步，保留 30 天阶梯历史 |
| `minecraft` | `lap`、`pc`、`hjl` | `zstd`：整包手动交接，防双端文件拼接 |

本机存在共享资源时 Syncthing 自动启动，并在 `~/.local/state/syncthing` 持久保存身份。

## 配对与状态

共享同一资源的主机之间需双向配对：双方各运行 `easync pair <对端主机名>`，从 EasyTier 地址读取候选 ID，与对方 `easync id` 核对一致后确认。解绑用 `easync unpair <主机名>`。

运行 `easync` 查看 EasyTier 对端、Syncthing 进度和本地快照状态；`syncthing browser` 可打开本机管理界面。

## 存档交接（`zstd`）

1. 退出游戏，在原机运行 `easync push minecraft`，用 `easync` 确认传输完成。
2. 在接收端运行 `easync pull minecraft` 整包替换存档目录（若本地有未发布改动，输入 `discard` 才会覆盖）。
3. `easync list minecraft` 查看历史版本（`*` 为分支顶端）：
   - **解决离线分叉 / 回滚历史版本**：运行 `easync pull minecraft --choose <前缀>` 选定任意 `cached` 快照并发布为新顶端。
   - **旁路查看旧档**：直接从 `~/.local/share/easync/minecraft/*.tar.zst` 解压到外部目录即可。

Syncthing 同步 `~/.local/share/easync/<资源名>` 下的 `.tar.zst` 与 `.json` 清单，本机当前版本记在 `~/.local/state/easync/<资源名>.head`。`keep`（默认 5）沿版本关系保留最近的快照包及所有分支顶端。
