# nixcfg — 模块化 NixOS 配置

功能实现在模块中，共同默认值放在预设中，单台机器的选择放在 `host/<name>/configuration.nix`。

## 目录分层

- `core/`：主用户`core.user.username`与分辨率
- `features/`：按用途组织的可选功能
- `profile/`：共享预设
- `host/`：`common.nix` 注册能力
- `secrets/__secrets__.nix`：管理 sops 密钥与 age 配置

## 查看和调整配置

```bash
nix run .#matrix
nix run .#explain -- pc cloudflared
nix eval --raw .#checks.x86_64-linux.features.drvPath
```

### 主机只写差异

功能统一使用 `features.<名称>.enable`。主机导入 `lite`、`daily` 和 `dev`，每个默认值都可单独覆盖。


## 主机同步

`daily` 默认启用同步功能。三台日用机导入 [host/sync.nix](host/sync.nix)，按资源自由选择同步方案（`features.sync.shares.<id>.mode`）：
- `"direct"` 用于已启用的 `agy`、`codex`、`dsh` 会话，由 Syncthing 实时同步，保留 30 天阶梯历史版本。
- `"zstd"` 用于 `minecraft` 存档，整包交接。默认沿版本关系保留最近 5 个不同的压缩包，另保护分支顶端和本机当前版本。清理会跳过尚未收到清单的包。

从 `direct` 切换到 `zstd` 时，先退出游戏，将非空的 `.stversions` 和需要保留的忽略项移到存档目录外。发现这些文件时，`pull` 和 `restore` 会停止替换，即使指定了 `--discard-local`。

**各参与主机首次启用前初始化身份并提交仓库（出现已配对对端后自动启动 `syncthing`）：**
```bash
nix run .#sync-id
```

**日常查看组网与收发快照：**
```bash
easync                        # 合并显示 easytier-cli peer、Syncthing 进度与快照状态
easync push [minecraft]       # 打包发布 zstd 快照并自动清理超额旧包
easync pull [minecraft]       # 拉取快照（遇本地误开未提交变动或双端分叉自动拦截提示）
easync list [minecraft]       # 查看保留的历史快照
easync restore minecraft <id> # 回滚到指定历史快照
syncthing browser             # 打开本机 127.0.0.1:8384 Web 面板
```

## 作为下游 Flake 框架引用

`flake.nix` 导出了 `lib.mkSystem` 与 `nixosModules.{common, lite, daily, dev, allin}`，独立个人仓库可直接作为底座引用，无需重复锁 `nixpkgs` / `home-manager` / `sops-nix`：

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

下游主机的 `configuration.nix` 只需声明 `core.user.username`、`secrets.path = ./secrets;` 以及各自的硬件和模块开关；同步上游更新时执行：

```bash
nix flake update nixcfg
sudo nixos-rebuild switch --flake .#myhost
```
