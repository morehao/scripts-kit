# Bootstrap

服务器环境初始化脚本集合。（服务部署脚本见 `../deploy`。）

> 反向代理 / HTTPS 统一使用 Caddy，部署见 `../deploy/deploy_caddy.sh`；本初始化不安装 nginx。

## 脚本列表


| 脚本 | 说明 | 适用系统 |
|------|------|----------|
| `init_env.ubuntu.sh` | 基础环境 + Docker + Oh My Zsh 初始化 | Ubuntu / Debian |

## 使用方法

```bash
cd setup/bootstrap
chmod +x init_env.ubuntu.sh
./init_env.ubuntu.sh              # 默认只 apt update，不整机升级
sudo ./init_env.ubuntu.sh --upgrade   # 额外 apt upgrade（升级所有可升级包）
```

## 已安装能力

- Docker / Docker Compose（官方源）
- Git、curl、wget、vim 等基础工具
- 网络排查工具（net-tools、telnet、dnsutils），常用运维工具（htop、tree、jq、make、lsof、ncdu）
- zsh + Oh My Zsh + 插件（zsh-autosuggestions、zsh-syntax-highlighting），主题 cloud
- 现代 CLI 工具（bat、fd、fzf、ripgrep、autojump）
- fnm（Node.js 版本管理器）

> 安装完成后需**重新登录**或 `newgrp docker` 使 docker 组生效，`exec zsh` 切换 shell。