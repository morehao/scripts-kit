#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="/opt/mihomo"
DATA_DIR="${INSTALL_DIR}/data"
SUBSCRIPTION_URL=""

usage() {
    cat << EOF
Usage: $(basename "$0") -u <subscription_url>

Options:
    -u, --url      Subscription URL (required)
    -h, --help     Show this help message

Example:
    $(basename "$0") -u "https://your-subscription-url"

EOF
    exit 1
}

check_docker() {
    if ! command -v docker &> /dev/null; then
        echo "Error: Docker is not installed."
        echo "Please install Docker first: https://docs.docker.com/get-docker/"
        exit 1
    fi

    if ! docker compose version &> /dev/null; then
        echo "Error: Docker Compose is not installed."
        echo "Please install Docker Compose first: https://docs.docker.com/compose/install/"
        exit 1
    fi
}

check_python() {
    if ! command -v python3 &> /dev/null; then
        echo "Error: python3 is not installed."
        echo "Please install it first: apt-get install -y python3"
        exit 1
    fi

    if ! python3 -c 'import yaml' &> /dev/null; then
        echo "Error: python3-yaml is not installed."
        echo "Please install it first: apt-get install -y python3-yaml"
        exit 1
    fi
}

create_directories() {
    echo "Creating directory structure..."
    mkdir -p "${DATA_DIR}"
}

download_subscription() {
    echo "Downloading subscription from ${SUBSCRIPTION_URL}..."

    local temp_file="${DATA_DIR}/proxies_temp.yaml"

    # -f：4xx/5xx 直接失败，避免把错误页当 yaml 保存
    if ! curl -fsSL -o "${temp_file}" "${SUBSCRIPTION_URL}"; then
        echo "Error: Failed to download subscription. Please check the URL."
        rm -f "${temp_file}"
        exit 1
    fi

    # 仅提取 proxies / proxy-groups；订阅中的 rules、proxy-providers 等会被忽略
    if ! proxies_temp="${temp_file}" proxies_out="${DATA_DIR}/proxies.yaml" python3 << 'PYTHON_EOF'; then
import os
import yaml
import sys

temp_file = os.environ['proxies_temp']
out_file = os.environ['proxies_out']

try:
    with open(temp_file, 'r') as f:
        data = yaml.safe_load(f)

    output = {
        'proxies': data.get('proxies', []),
        'proxy-groups': data.get('proxy-groups', [])
    }

    with open(out_file, 'w') as f:
        yaml.dump(output, f, allow_unicode=True, default_flow_style=False)

    print("Subscription processed successfully.")
except Exception as e:
    print(f"Error processing subscription: {e}")
    sys.exit(1)
PYTHON_EOF
        echo "Error: Failed to process subscription data."
        rm -f "${temp_file}"
        exit 1
    fi

    rm -f "${temp_file}"
}

generate_docker_compose() {
    # 用绝对路径，避免从其他目录 docker compose -f 启动时相对路径解析错误
    cat > "${INSTALL_DIR}/docker-compose.yml" << EOF
services:
  mihomo:
    image: metacubex/mihomo:latest
    container_name: mihomo
    restart: unless-stopped
    volumes:
      - ${INSTALL_DIR}/config.yaml:/root/.config/mihomo/config.yaml:ro
      - ${DATA_DIR}:/root/.config/mihomo
    devices:
      - /dev/net/tun:/dev/net/tun
    cap_add:
      - NET_ADMIN
    network_mode: host
    environment:
      - TZ=Asia/Shanghai
EOF
    echo "Generated docker-compose.yml"
}

generate_config() {
    cat > "${INSTALL_DIR}/config.yaml" << 'EOF'
mixed-port: 7890
allow-lan: false
bind-address: "127.0.0.1"
mode: rule
log-level: info
ipv6: true
external-controller: 127.0.0.1:9093

proxy-providers:
  mySub:
    type: file
    path: ./proxies.yaml
    health-check:
      enable: true
      interval: 600
      url: https://www.gstatic.com/generate_204

proxy-groups:
  - name: PROXY
    type: select
    use:
      - mySub

rules:
  - MATCH,PROXY
EOF
    echo "Generated config.yaml"
}

start_container() {
    echo "Starting Mihomo container..."
    cd "${INSTALL_DIR}"

    if ! docker compose up -d; then
        echo "Error: Failed to start container. Check logs with: docker compose logs"
        exit 1
    fi

    echo "Mihomo container started successfully."
}

show_verification() {
    echo ""
    echo "=========================================="
    echo "  Deployment Complete!"
    echo "=========================================="
    echo ""
    echo "Verify deployment with:"
    echo "  1. Check container status:"
    echo "     cd ${INSTALL_DIR} && docker compose ps"
    echo ""
    echo "  2. Check ports:"
    echo "     ss -tlnp | grep -E '7890|9093'"
    echo ""
    echo "  3. Test proxy:"
    echo "     curl -x http://127.0.0.1:7890 -s https://api.ip.sb/ip"
    echo ""
    echo "  4. View logs:"
    echo "     cd ${INSTALL_DIR} && docker compose logs -f"
    echo ""
}

parse_args() {
    if [ $# -eq 0 ]; then
        usage
    fi

    while [ $# -gt 0 ]; do
        case "$1" in
            -u|--url)
                if [ $# -lt 2 ] || [ -z "${2:-}" ]; then
                    echo "Error: -u/--url requires a value."
                    usage
                fi
                SUBSCRIPTION_URL="$2"
                shift 2
                ;;
            -h|--help)
                usage
                ;;
            *)
                echo "Unknown option: $1"
                usage
                ;;
        esac
    done

    if [ -z "${SUBSCRIPTION_URL}" ]; then
        echo "Error: Subscription URL is required."
        usage
    fi
}

main() {
    parse_args "$@"

    echo "Starting Mihomo deployment..."
    echo ""

    check_docker
    check_python
    create_directories
    download_subscription
    generate_docker_compose
    generate_config
    start_container
    show_verification
}

main "$@"
