# UU Steam Deck 插件

`uuplugin` 是网易 UU 主机加速的 Steam Deck 插件，仅支持 `x86_64-linux`。只安装软件包不会启动后台服务。用 NixOS 模块 `nixosModules.uuplugin` 启动服务。

## 配置

```nix
{ inputs, lib, ... }:
{
  imports = [ inputs.nur-9bingyin.nixosModules.uuplugin ];

  nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "uuplugin";

  services.uuplugin = {
    enable = true;
    autoStart = false;
    openFirewall = true;
    firewallInterface = "wlan0";
  };
}
```

在运行插件的设备上用 `ip -br link` 查找接口名，把 `wlan0` 换成接入该局域网的接口。如果已有 `allowUnfreePredicate`，把 `uuplugin` 加到现有规则中。

### 配置项

这些选项都在 `services.uuplugin` 下。

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `enable` | `false` | 安装 `uuplugin.service` |
| `autoStart` | `true` | 开机启动服务。设为 `false` 后手动启动 |
| `package` | 本仓库 `uuplugin` 包 | 替换软件包 |
| `openFirewall` | `false` | 放行 TCP `14554`、`16363` 和 UDP `16363` |
| `firewallInterface` | `null` | `openFirewall` 启用时只在指定接口放行。`null` 表示所有接口 |

## 绑定和验证

上面的示例不会开机启动服务。应用配置后，用 `sudo systemctl start uuplugin.service` 启动，用 `sudo systemctl stop uuplugin.service` 停止。`openFirewall` 配置的端口在服务停止时仍然放行。

让手机和运行插件的设备接入同一局域网。在手机上打开「UU 主机加速」，搜索并绑定设备，再开启游戏加速。验证延迟时，用同一游戏服务器对比开启和关闭加速时的游戏内延迟和丢包。

如果手机找不到设备，先检查 `firewallInterface` 是否指向手机所在的局域网，再查看服务状态和日志：

```shell
systemctl status uuplugin.service
sudo journalctl -u uuplugin.service -b
```

## 提示

插件以 root 运行。加速期间会修改主机的路由和防火墙规则。设备状态保存在 `/var/lib/uuplugin`，重启服务不会清除绑定。
