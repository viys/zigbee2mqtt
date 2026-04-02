#!/bin/bash
# 目前功能支持不全

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WEB_URL="http://localhost:8080"
ACTION="${1:-help}"

show_help() {
    echo ""
    echo "Zigbee2MQTT Docker Helper"
    echo ""
    echo "Usage:"
    echo "  ./z2m.sh start      启动 Zigbee2MQTT + Mosquitto"
    echo "  ./z2m.sh stop       停止所有服务"
    echo "  ./z2m.sh restart    重启所有服务"
    echo "  ./z2m.sh logs       查看日志（实时）"
    echo "  ./z2m.sh shell      进入 Zigbee2MQTT 容器"
    echo "  ./z2m.sh open       显示 Web 页面地址"
    echo "  ./z2m.sh status     查看容器状态"
    echo ""
}

go_project_dir() {
    cd "$PROJECT_DIR" || exit 1
}

start_z2m() {
    go_project_dir
    echo "==> 启动 Zigbee2MQTT + Mosquitto..."
    docker compose up -d
}

stop_z2m() {
    go_project_dir
    echo "==> 停止 Zigbee2MQTT + Mosquitto..."
    docker compose down
}

restart_z2m() {
    go_project_dir
    echo "==> 重启 Zigbee2MQTT + Mosquitto..."
    docker compose restart
}

show_logs() {
    go_project_dir
    echo "==> 查看日志（Ctrl+C 退出）"
    docker compose logs -f
}

enter_shell() {
    go_project_dir
    echo "==> 进入 Zigbee2MQTT 容器"
    docker compose exec zigbee2mqtt sh
}

open_web() {
    go_project_dir
    echo "==> 打开 Zigbee2MQTT Web 页面"

    if command -v curl >/dev/null 2>&1 && curl -I -sS --max-time 2 "$WEB_URL" >/dev/null; then
        if command -v xdg-open >/dev/null 2>&1; then
            xdg-open "$WEB_URL" >/dev/null 2>&1 &
        else
            echo ""
            echo "Zigbee2MQTT Web 地址："
            echo "$WEB_URL"
            echo ""
        fi
        return
    fi

    echo "==> Web 前端暂时未就绪，先检查 Zigbee2MQTT 日志："
    docker compose ps
    echo ""
    docker compose logs --tail=30 zigbee2mqtt
}

show_status() {
    go_project_dir
    docker compose ps
}

case "$ACTION" in
    start)   start_z2m ;;
    stop)    stop_z2m ;;
    restart) restart_z2m ;;
    logs)    show_logs ;;
    shell)   enter_shell ;;
    open)    open_web ;;
    status)  show_status ;;
    *)       show_help ;;
esac
