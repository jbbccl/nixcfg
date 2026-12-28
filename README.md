# nixcfg — 模块化 NixOS 配置

功能实现在模块中，共同默认值放在预设中，单台机器的选择放在 `host/<name>/configuration.nix`。

## 目录分层

- `core/`：系统底座、主用户（`core.user.username`）与硬件显示契约（`core.host.scale` / `core.host.monitors`）
- `features/`：按用途组织的可选功能，由 `features/__features__.nix` 显式注册
- `profile/`：共享预设，互相不 import（`lite` 最小可用桌面、`daily` 日用增量、`dev` 六种语言 + Zsh + 容器、`allin` 全功能预设）
- `host/`：`common.nix` 注册能力层，`<name>/` 为各主机入口（`lap`、`pc`、`hjl`、`install-iso`）
- `secrets/__secrets__.nix`：管理 sops 密钥与 age 配置

### 功能目录

| `features/` 下的目录 | 管理内容 |
|---|---|
| `system/` | 音频、键盘、控制台、nix-ld、便携应用 |
| `shell/` | Fish、Zsh、Git、Kitty |
| `desktop/` | 主题、登录界面、窗口管理器、桌面组件、输入法 |
| `development/` | 语言工具链、编辑器、AI 工具 |
| `network/` | SSH、代理、远程访问、隧道 |
| `virtualization/`、`ops/` | 虚拟化和容器、Kubernetes |
| `security/`、`games/` | 安全测试、游戏和兼容层 |
| `browser/`、`files/`、`media/`、`tools/` | 浏览器、文件和磁盘、影音、通用工具 |

功能目录处于同一层。新增模块时，在所属目录的 `__<name>__.nix` 中显式导入。配置文件和脚本随模块放置。以 Niri 为例，声明位于 `features/desktop/wm/niri/niri.nix`，矩阵分组为 `features/desktop/wm`，开关为 `features.niri.enable`。

## 查看和调整配置

```bash
nix run .#matrix
nix run .#explain -- pc cloudflared
nix eval --raw .#checks.x86_64-linux.features.drvPath
```

矩阵按功能声明所在目录分组，列出各主机求值后的开关（`on` 开启，`-` 关闭）和选项说明首行。NixOS 原生选项单独分组。`explain` 使用矩阵第一列的名称，显示选项路径、生效状态和提供该值的文件。它只列出生效定义，不跟踪完整依赖链或查询运行中的进程。第三条命令检查新旧选项、预设覆盖、端口和 ISO 凭据。

### 主机只写差异

功能统一使用 `features.<名称>.enable`，参数和开关放在一起。文件移动或重新分类时，主机配置可以保持不变。日用机导入 `lite`、`daily` 和 `dev`，每个默认值都可单独覆盖。

```nix
features = {
  java.enable = false;
  zed.enable = false;
  niri.mouseAccelSpeed = -0.2;
  mihomo.dnsMode = "redir-host";
};
```

| 调整项 | 位置 |
|---|---|
| 桌面常用软件包、渗透测试工具包 | `features.desktop-packages.enable`、`features.pentest-packages.enable` |
| 桌面主题、默认浏览器 | `features.theme.mode`、`features.browser.default` |
| 串流客户端、服务端 | `features.moonlight.enable`、`features.sunshine.enable` |
| 虚拟机管理器 | NixOS 原生 `programs.virt-manager.enable` |
| 主机显示器、主用户、密钥目录 | `core.host`、`core.user.username`、`secrets.path` |

`host/common.nix` 导入 `host/legacy.nix`，原有 `modules.*`、`desktop.*` 和 `apps.*` 功能路径仍能使用。迁移时直接替换旧路径，避免同时写两份值。`modules.lang.list` 仍提供语言默认值，单项开关优先。旧串流总开关显式设为 `false` 时仍禁用两端。

- `features.apiKeyEnv.enable` 默认跟随 CLI 工具。ISO 显式关闭凭据注入，保留 OpenCode 和共享技能。
- EasyTier 自身不放行 6080、25565。三台日用机显式导入 `host/private-ports.nix` 保留手动服务的接口规则。自动启动 noVNC 时，VNC 模块按监听地址放行 6080。设置 `features.easytier.relayTunnel` 会同时启用 Cloudflared。
- Niri 和 Labwc 的 Mod+E 优先打开 Thunar，缺少 Thunar 时使用 Kitty 启动 Yazi。两种方式均不可用时省略绑定。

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
