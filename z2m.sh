#!/bin/bash
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WEB_URL="http://localhost:8080"
ACTION="${1:-help}"
ADAPTER_PATH="${2:-}"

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
    echo "  ./z2m.sh adapter    选择或切换 Zigbee2MQTT 使用的 Dongle"
    echo "  ./z2m.sh adapter /dev/ttyUSB1"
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

get_env_value() {
    local key="$1"
    local env_file="$PROJECT_DIR/.env"

    [[ -f "$env_file" ]] || return 0
    awk -F= -v key="$key" '$1 == key {sub(/^[^=]*=/, ""); print; exit}' "$env_file"
}

set_env_value() {
    local key="$1"
    local value="$2"
    local env_file="$PROJECT_DIR/.env"
    local temp_file

    touch "$env_file"
    temp_file="$(mktemp "${env_file}.XXXXXX")" || return 1
    awk -v key="$key" -v value="$value" '
        $0 ~ "^[[:space:]]*" key "[[:space:]]*=" {
            print key "=" value
            found=1
            next
        }
        {print}
        END {if (!found) print key "=" value}
    ' "$env_file" > "$temp_file" && mv "$temp_file" "$env_file"
}

infer_adapter_type() {
    local value
    value="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"

    if [[ "$value" =~ efr32|mg21|mg24|ember|dongle[-_\ ]e([-_.\ ]|$)|dongle[-_\ ]plus[-_\ ]e([-_.\ ]|$) ]]; then
        echo "ember"
    elif [[ "$value" =~ cc253|cc26|cc2652|cc1352|zstack|dongle[-_\ ]p([-_.\ ]|$)|dongle[-_\ ]plus[-_\ ]p([-_.\ ]|$) ]]; then
        echo "zstack"
    else
        echo ""
    fi
}

get_adapter_candidates() {
    local path
    shopt -s nullglob
    local by_id=(/dev/serial/by-id/*)
    if ((${#by_id[@]} > 0)); then
        for path in "${by_id[@]}"; do
            [[ -e "$path" ]] && echo "$path"
        done
    else
        local tty_devices=(/dev/ttyUSB* /dev/ttyACM*)
        for path in "${tty_devices[@]}"; do
            [[ -e "$path" ]] && echo "$path"
        done
    fi
    shopt -u nullglob
}

configure_adapter() {
    go_project_dir

    local selected="$ADAPTER_PATH"
    local candidates=()
    local index
    local adapter_type
    local existing_type

    if [[ -n "$selected" ]]; then
        if [[ ! "$selected" =~ ^/dev/(ttyUSB|ttyACM)[0-9]+$ && ! "$selected" =~ ^/dev/serial/by-id/[^/]+$ ]]; then
            echo "==> 不支持的设备路径：$selected"
            echo "==> 示例：/dev/ttyUSB1 或 /dev/serial/by-id/usb-..."
            return 1
        fi
        if [[ ! -e "$selected" ]]; then
            echo "==> 当前环境中不存在设备：$selected"
            return 1
        fi
    else
        mapfile -t candidates < <(get_adapter_candidates)
        if ((${#candidates[@]} == 0)); then
            echo "==> 未检测到 Zigbee 串口设备。"
            echo "==> 请确认 USB Dongle 已连接，并检查 /dev/serial/by-id 或 /dev/ttyUSB*。"
            return 1
        fi

        echo "==> 检测到以下 Zigbee 串口设备："
        for index in "${!candidates[@]}"; do
            echo "  [$((index + 1))] ${candidates[$index]}"
        done

        while true; do
            read -r -p "请选择给 Zigbee2MQTT 使用的设备编号：" index
            if [[ "$index" =~ ^[0-9]+$ ]] && ((index >= 1 && index <= ${#candidates[@]})); then
                selected="${candidates[$((index - 1))]}"
                break
            fi
            echo "==> 输入无效，请输入列表中的编号。"
        done
    fi

    existing_type="$(get_env_value ZIGBEE_ADAPTER_TYPE)"
    adapter_type="$(infer_adapter_type "$selected")"
    [[ -n "$adapter_type" ]] || adapter_type="$existing_type"
    [[ -n "$adapter_type" ]] || adapter_type="zstack"

    set_env_value "ZIGBEE_ADAPTER_HOST" "$selected"
    set_env_value "ZIGBEE_ADAPTER" "/dev/ttyUSB0"
    set_env_value "ZIGBEE_ADAPTER_TYPE" "$adapter_type"

    echo "==> 已将 Zigbee2MQTT 切换到：$selected"
    echo "==> 容器内设备路径：/dev/ttyUSB0"
    echo "==> 适配器类型：$adapter_type"
    echo "==> 请核对适配器类型；路径名自动识别可能不准确。如不匹配，请手动修改 .env 中的 ZIGBEE_ADAPTER_TYPE 后重新创建容器。"
    echo "==> 正在重新创建 Zigbee2MQTT 容器..."
    docker compose up -d --force-recreate zigbee2mqtt || return 1
    docker compose logs --tail=20 zigbee2mqtt
}

case "$ACTION" in
    start)   start_z2m ;;
    stop)    stop_z2m ;;
    restart) restart_z2m ;;
    logs)    show_logs ;;
    shell)   enter_shell ;;
    open)    open_web ;;
    status)  show_status ;;
    adapter) configure_adapter ;;
    *)       show_help ;;
esac
