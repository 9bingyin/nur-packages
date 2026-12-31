# Concord

[Concord](https://github.com/concord-net/concord) 是用 Rust 编写的代理内核。它读取 Clash 配置，按规则选择代理组，再通过组内节点的出站协议转发连接。Concord 既可独立运行，也可嵌入应用，由应用通过控制 API 管理。

本仓库提供 `x86_64-linux` 和 `aarch64-linux` 软件包。NixOS 模块 `nixosModules.concord` 以独立服务方式运行 Concord，使用 systemd 动态用户，工作目录为 `/var/lib/concord`。

## 配置

`services.concord.settings` 和 `services.concord.configFile` 必须二选一。配置中有节点密码、订阅地址或控制 API 密钥时，用 `configFile`，因为所有本机用户都能读取 Nix store 中的 `settings`。

### 外部配置和 Web 面板

用字符串指定配置文件的绝对路径，避免 Nix 把文件复制到 Nix store。systemd 将每个服务的凭据总大小限制为 1 MB，`configFile` 指向的文件也计入此限制。超出限制时，服务无法启动。

```nix
{ inputs, pkgs, ... }:
{
  imports = [ inputs.nur-9bingyin.nixosModules.concord ];

  services.concord = {
    enable = true;
    configFile = "/run/secrets/concord.yaml";
    webui = pkgs.metacubexd;
  };
}
```

模块将 `webui` 指定的目录只读挂载到服务内的 `/var/lib/concord/ui`。Concord 没有 `--ext-ui` 参数，还需在 `/run/secrets/concord.yaml` 中设置：

```yaml
external-controller: 127.0.0.1:9090
external-ui: ui
secret: "换成随机密钥"
```

打开 <http://127.0.0.1:9090/ui/>，用 `secret` 连接控制 API。[面板目录](https://github.com/concord-net/concord/blob/main/docs/usage.md#dashboards)必须位于工作目录内，路径不能经过符号链接。访问面板静态文件不需要密钥，不要把 `external-ui` 设为工作目录本身，否则会暴露 `config.yaml`。

### 声明式配置

下面的示例在本机 `7890` 端口接受 HTTP 和 SOCKS 代理连接，所有流量直连。其他字段见[上游配置示例](https://github.com/concord-net/concord/blob/main/docs/config.yaml)。

```nix
{ inputs, ... }:
{
  imports = [ inputs.nur-9bingyin.nixosModules.concord ];

  services.concord = {
    enable = true;
    settings = {
      mixed-port = 7890;
      rules = [ "MATCH,DIRECT" ];
    };
  };
}
```

### 配置项

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `enable` | `false` | 开机启动 `concord.service` |
| `package` | 本仓库 `concord` 包 | 替换软件包 |
| `settings` | `{ }` | 生成 `/etc/concord/config.yaml`。构建平台能运行目标程序时，用 `concord -t` 校验 |
| `configFile` | `null` | systemd 在启动服务时以凭据方式加载的 Clash 配置文件 |
| `webui` | `null` | 只读挂载到 `ui` 的面板目录 |
| `tunMode` | `false` | 允许访问 `/dev/net/tun` 和管理网络。还需在 YAML 中设置 `tun: {enable: true}` |
| `processesInfo` | `false` | 允许查看其他用户的进程，供 `PROCESS-NAME` 和 `PROCESS-PATH` 规则使用 |
| `bindPrivilegedPorts` | `false` | 允许监听特权端口，例如 DNS 的 53 端口 |

启用 `tunMode` 且系统使用 `systemd-resolved` 时，模块会添加 polkit 规则，允许 Concord 设置和恢复接口的 DNS 配置。

## 更新配置

- 修改 `settings` 后执行 `sudo nixos-rebuild switch`。仅配置内容变化时，服务通过 SIGHUP 重载，无需重启。
- 原地更新 `configFile` 指向的文件后，执行 `sudo systemctl restart concord.service`。`reload` 不会刷新 systemd 凭据。

Concord 会把加载的配置复制到 `/var/lib/concord/config.yaml`。不要直接修改这份副本，下次启动或重载时会覆盖它。
