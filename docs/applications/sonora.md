# Sonora

Sonora 是音乐流媒体客户端。`sonora` 包支持 `x86_64-linux` 和 `aarch64-linux`，可单独安装。用 NixOS 或 Home Manager 模块管理应用设置，二选一即可。

## 配置

NixOS 模块为所有用户安装 Sonora。设定 `settings` 后，启动脚本在每次启动时把它合并到当前用户的配置文件。

```nix
{ inputs, ... }:
{
  imports = [ inputs.nur-9bingyin.nixosModules.sonora ];

  programs.sonora = {
    enable = true;
    settings = {
      gapless = true;
      appearance.theme = "dark";
    };
  };
}
```

Home Manager 模块只为当前用户安装 Sonora。配置项与 NixOS 模块相同。除了每次启动时合并设置，Home Manager 在应用配置时也会合并设置。

```nix
{ inputs, ... }:
{
  imports = [ inputs.nur-9bingyin.homeModules.sonora ];

  programs.sonora.enable = true;
}
```

### 配置项

这些选项都在 `programs.sonora` 下。

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `enable` | `false` | 安装 Sonora |
| `package` | 本仓库 `sonora` 包 | 替换软件包 |
| `settings` | `{}` | 合并到 Sonora 配置文件的设置，键名与应用使用的 JSON 一致 |
| `finalPackage` | 由模块生成 | 只读。`settings` 为空时与 `package` 相同，否则包含合并设置的启动脚本 |

## 提示

Sonora 把设置保存在 `$XDG_CONFIG_HOME/sonora/settings.json`。未设置 `XDG_CONFIG_HOME` 时，文件在 `~/.config/sonora/settings.json`。

合并时只覆盖 `settings` 里声明的项。续播状态、窗口大小和位置等未声明的项会保留。从 Nix 配置删掉一项后，文件里的值也会保留。

使用 `settings` 时，配置文件必须可写。不要用 `xdg.configFile` 把它链接到 Nix store，也不要把密钥写进 `settings`。
