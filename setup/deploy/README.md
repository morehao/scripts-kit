# Deploy

服务部署脚本集合。（环境初始化脚本见 `../bootstrap`。）

## 脚本列表

| 脚本 | 说明 | 依赖 |
|------|------|------|
| `deploy_mihomo.sh` | 通过订阅地址部署 Mihomo 代理服务（Docker） | Docker / Docker Compose |
| `deploy_caddy.sh` | 部署 Caddy 反向代理（自动 HTTPS），含 nginx 冲突处理 | Docker / Compose |

## 使用方法

```bash
cd setup/deploy
chmod +x deploy_mihomo.sh
./deploy_mihomo.sh -u "https://your-subscription-url"
```

- `-u` 为必填。订阅需返回**明文 Clash/Mihomo YAML**（含 `proxies`），脚本仅提取 `proxies` / `proxy-groups`，其余字段忽略；base64 编码的订阅需自行解码后再用。
- 依赖 `python3` 与 `python3-yaml`，脚本会做前置检查。
- 更多参数说明见脚本内帮助：`./deploy_mihomo.sh --help`

部署 Caddy 反向代理：

```bash
./deploy_caddy.sh -s ./caddy -e "ops@example.com" -y
```

参数（`-s` 配置源目录 / `-e` ACME 邮箱 / `-y` 非交互停用 nginx 冲突）见 `./deploy_caddy.sh --help`。
