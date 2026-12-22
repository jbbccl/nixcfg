# nixcfg — 模块化 NixOS 配置

赛博积木架构：能力层全默认关闭 + `profiles/` 角色组合 + `host/` 按机微调。

## 目录分层

- `core/`：系统底座、主用户（`core.user.username`）与硬件显示契约（`core.host.scale` / `core.host.monitors`）
- `modules/`、`desktop/`、`apps/`：能力模块层，`__*__.nix` 仅负责显式 `imports` 与按需拉起共享资源，所有叶子模块默认 `false`
- `profiles/`：角色预设层，基础链（`base.nix` → `desktop.nix` → `daily.nix`）搭配正交能力块（`dev.nix`、`ops.nix`、`sec.nix`），主机按需组合导入
- `host/`：主机入口（`lap`、`pc`、`hjl`、`install-iso`），统一引入 `host/common.nix` + 对应 `profile` 及本机硬件差异
- `secrets/__secrets__.nix`：管理 sops 密钥与 age 配置
