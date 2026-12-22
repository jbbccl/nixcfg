# nixcfg — 模块化 NixOS 配置

赛博积木架构：能力层全默认关闭 + `host/{common,desktop,daily}.nix` 底座组合 + 各主机 `configuration.nix` 按模块独立拆装。

## 目录分层

- `core/`：系统底座、主用户（`core.user.username`）与硬件显示契约（`core.host.scale` / `core.host.monitors`）
- `modules/`、`desktop/`、`apps/`：能力模块层，`__*__.nix` 仅负责显式 `imports` 与按需拉起共享资源，所有叶子模块默认 `false`
- `host/`：平级共享底座（`common.nix` 含 CLI 基础、`desktop.nix` 纯净桌面、`daily.nix` 日用套件）与各主机入口（`lap`、`pc`、`hjl`、`install-iso`）
- `secrets/__secrets__.nix`：管理 sops 密钥与 age 配置
