# Engwiz

[Engwiz](https://github.com/9bingyin/engwiz) 是用 Zig 编写的 eBPF 透明代理网关，支持 `x86_64-linux` 和 `aarch64-linux`。NixOS 模块 `nixosModules.engwiz` 以 root 运行服务，在宿主机网卡和 cgroup v2 上挂载 eBPF 程序。

## 配置

用 `ip -br link` 查看网卡名，把 `eth0` 换成实际的出口网卡。下面的示例阻止 `curl` 联网，其他流量直连。

```nix
{ inputs, ... }:
{
  imports = [ inputs.nur-9bingyin.nixosModules.engwiz ];

  services.engwiz = {
    enable = true;
    settings = {
      gateway.wan = [ "eth0" ];
      route.rules = [
        "PROCESS-NAME,curl,block"
        "MATCH,direct"
      ];
      dns = {
        listen = [ "127.0.0.1:53" ];
        upstream = "1.1.1.1:53";
      };
    };
  };
}
```

示例中的 DNS 只监听本机。模块不修改系统 DNS，也不开放防火墙端口。内部接口 `engwiz-host` 由 Engwiz 管理，模块会让 dhcpcd、NetworkManager 和 systemd-networkd 跳过该接口。

### 配置项

`services.engwiz.settings` 和 `services.engwiz.configFile` 必须二选一。

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `enable` | `false` | 开机启动 `engwiz.service` |
| `package` | 本仓库 `engwiz` 包 | 替换软件包 |
| `settings` | `{ }` | 生成 `/etc/engwiz/config.json`。构建平台能运行目标程序时，用 `engwiz check` 校验 |
| `configFile` | `null` | 启动和重载时读取的 JSON 或 JSONC 文件路径 |

`settings` 会写入所有用户可读的 Nix store。本地规则集和 GeoIP、GeoSite 文件要在构建时可读。配置包含凭证或依赖仅在运行时可读的本地文件时，用字符串指定外部文件，例如 `configFile = "/run/secrets/engwiz.jsonc";`。服务无法访问家目录。

要自动更新远程规则集或 GeoIP、GeoSite 数据，请设置 `gateway.data_dir = "/var/lib/engwiz";`，并为各数据文件指定相对路径。模块会创建这个可写目录。构建时不会下载远程文件。

`dns.hijack = [ "tcp+udp://any:53" ];` 可在指定网卡上透明接管 IPv4 和 IPv6 的 TCP、UDP 53 端口流量。`dns.cache_size` 指定 DNS 缓存条目上限，默认 `0` 表示不缓存。更多示例见[上游参考配置](https://github.com/9bingyin/engwiz/blob/main/docs/config.json)。

## 重载配置

修改 `settings` 后执行 `sudo nixos-rebuild switch`，服务会通过 SIGHUP 重载配置。`log_level` 支持热重载，可选 `error`、`warn`、`info`（默认）、`debug` 和 `trace`。`trace` 还会记录 eBPF 内核事件。更换软件包或修改 `gateway.link` 会重启服务。

原地更新外部文件后，用 `sudo systemctl reload engwiz.service` 重载。修改链路模式时改用 `sudo systemctl restart engwiz.service`。重载失败时 Engwiz 可能继续使用旧配置，用 `sudo journalctl -u engwiz.service -b` 查看是否出现 `reloaded generation`。
