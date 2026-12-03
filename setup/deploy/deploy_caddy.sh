#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="/opt/caddy"
SRC_DIR="${SCRIPT_DIR}"
ACME_EMAIL=""
ASSUME_YES=0

log()  { echo "$(date '+%H:%M:%S') ✅ $*"; }
warn() { echo "$(date '+%H:%M:%S') ⚠️  $*"; }
err()  { echo "$(date '+%H:%M:%S') ❌ $*" >&2; }

usage() {
    cat << EOF
Usage: $(basename "$0") [-s <src_dir>] [-e <acme_email>] [-y]

Options:
    -s, --src      Caddy 配置源目录（含 docker-compose.yml/Caddyfile/conf.d），默认当前目录
    -e, --email    ACME 邮箱（写入 Caddyfile 全局块）
    -y, --yes      非交互（自动停用 nginx 冲突，默认仍需交互确认）
    -h, --help     显示本帮助

Example:
    $(basename "$0") -s ./caddy -e "ops@example.com" -y

EOF
    exit 1
}

check_docker() {
    if ! command -v docker &> /dev/null; then
        err "Docker 未安装。"
        echo "请先安装 Docker：https://docs.docker.com/get-docker/"
        exit 1
    fi

    if ! docker compose version &> /dev/null; then
        err "Docker Compose 未安装。"
        echo "请先安装 Docker Compose：https://docs.docker.com/compose/install/"
        exit 1
    fi
}

check_nginx_conflict() {
    # nginx 与 Caddy 不能同时占用 80/443，故需先停用 nginx（保留可回滚）
    if systemctl is-active --quiet nginx 2>/dev/null; then
        warn "检测到 nginx 正在运行，占用 80/443，Caddy 无法启动。"
        local disable_nginx=0
        if [ "${ASSUME_YES}" -eq 1 ]; then
            disable_nginx=1
            log "已启用 -y，自动停用 nginx"
        else
            local ans=""
            read -rp "是否停用并禁用 nginx（保留可回滚）？[y/N] " ans
            if [ "${ans}" = "y" ] || [ "${ans}" = "Y" ]; then
                disable_nginx=1
            fi
        fi

        if [ "${disable_nginx}" -eq 1 ]; then
            if sudo systemctl disable --now nginx; then
                log "nginx 已停用（如需回滚: sudo systemctl start nginx）"
            else
                err "停用 nginx 失败，请手动执行: sudo systemctl disable --now nginx"
                exit 1
            fi
        else
            warn "已跳过停用 nginx。Caddy 可能因 80/443 被占用而启动失败。"
        fi
    fi
}

check_src_dir() {
    if [ ! -f "${SRC_DIR}/docker-compose.yml" ]; then
        err "未找到 ${SRC_DIR}/docker-compose.yml，请用 -s 指定正确的 Caddy 配置源目录。"
        exit 1
    fi
    if [ ! -f "${SRC_DIR}/Caddyfile" ]; then
        err "未找到 ${SRC_DIR}/Caddyfile，请用 -s 指定正确的 Caddy 配置源目录。"
        exit 1
    fi
}

deploy_files() {
    echo "部署到 ${INSTALL_DIR} ..."
    sudo mkdir -p "${INSTALL_DIR}"

    # data/ 为运行时生成（证书等），不拷贝
    sudo cp "${SRC_DIR}/docker-compose.yml" "${INSTALL_DIR}/docker-compose.yml"
    sudo cp "${SRC_DIR}/Caddyfile" "${INSTALL_DIR}/Caddyfile"

    if [ -d "${SRC_DIR}/conf.d" ]; then
        sudo rm -rf "${INSTALL_DIR}/conf.d"
        sudo cp -r "${SRC_DIR}/conf.d" "${INSTALL_DIR}/conf.d"
    else
        warn "${SRC_DIR}/conf.d 不存在，跳过站点配置拷贝"
    fi

    log "配置文件已拷贝到 ${INSTALL_DIR}"
}

apply_acme_email() {
    if [ -z "${ACME_EMAIL}" ]; then
        warn "未指定 -e ACME 邮箱，将沿用 Caddyfile 中的邮箱配置"
        return
    fi
    # 替换 Caddyfile 全局块中的 email 行（已有则改，无则插入到全局块）
    if grep -qE '^\s*email\s' "${INSTALL_DIR}/Caddyfile"; then
        sudo sed -i "s|^\s*email .*| email ${ACME_EMAIL}|" "${INSTALL_DIR}/Caddyfile"
        log "ACME 邮箱已写入 Caddyfile: ${ACME_EMAIL}"
    else
        warn "Caddyfile 中未找到 email 行，请手动在全局块中配置: email ${ACME_EMAIL}"
    fi
}

start_container() {
    echo "启动 Caddy 容器..."
    cd "${INSTALL_DIR}"
    if ! sudo docker compose up -d; then
        err "容器启动失败。排查: cd ${INSTALL_DIR} && sudo docker compose logs"
        exit 1
    fi
    log "Caddy 容器已启动"
}

validate_config() {
    echo "校验 Caddy 配置..."
    if sudo docker compose -f "${INSTALL_DIR}/docker-compose.yml" exec -T caddy \
        caddy validate --config /etc/caddy/Caddyfile; then
        log "Caddyfile 校验通过"
    else
        err "Caddyfile 校验失败！"
        echo "回滚建议:"
        echo "  - 查看日志: cd ${INSTALL_DIR} && sudo docker compose logs"
        echo "  - 停容器:   cd ${INSTALL_DIR} && sudo docker compose down"
        echo "  - 恢复 nginx: sudo systemctl start nginx"
        exit 1
    fi
}

show_verification() {
    echo ""
    echo "=========================================="
    echo "  Caddy 部署完成！"
    echo "=========================================="
    echo ""
    echo "验证清单："
    echo "  curl -sI https://iam.nohowlab.top                    # 200，证书链有效"
    echo "  curl -sI http://iam.nohowlab.top                     # 301 -> https"
    echo "  curl -sI https://nohowlab.top                        # 301 -> iam.nohowlab.top"
    echo "  curl -s  https://iam.nohowlab.top/config.json        # 后端返回"
    echo "  curl -sI https://iam.nohowlab.top/v1/...             # 反代通"
    echo "  curl -sk https://iam.nohowlab.top | grep -i content-security-policy"
    echo "  docker logs caddy 2>&1 | grep -iE 'error|certificate obtained'"
    echo ""
    echo "说明："
    echo "  - 证书自动申请（Let's Encrypt）需 80 端口可达、DNS 已解析到本机。"
    echo "  - 容器状态: cd ${INSTALL_DIR} && sudo docker compose ps"
    echo "  - 查看日志: cd ${INSTALL_DIR} && sudo docker compose logs -f"
    echo "  - 回滚 nginx: sudo systemctl start nginx"
    echo ""
}

parse_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
            -s|--src)
                SRC_DIR="$2"
                shift 2
                ;;
            -e|--email)
                ACME_EMAIL="$2"
                shift 2
                ;;
            -y|--yes)
                ASSUME_YES=1
                shift
                ;;
            -h|--help)
                usage
                ;;
            *)
                echo "未知选项: $1"
                usage
                ;;
        esac
    done
}

main() {
    parse_args "$@"

    echo "开始部署 Caddy 反向代理..."
    echo ""

    check_docker
    check_src_dir
    check_nginx_conflict
    deploy_files
    apply_acme_email
    start_container
    validate_config
    show_verification
}

main "$@"
