#!/bin/bash

###############################################################################
# 智能窗口激活器 - Linux/macOS 版本
# 支持 VS Code、Terminal、iTerm2 的智能检测和激活
###############################################################################

# 脚本目录
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 配置
LOG_PATH="${HOME}/.claude/logs/window-activator.log"
PREFERRED_WINDOW="${1:-Auto}"

# 确保日志目录存在
mkdir -p "$(dirname "$LOG_PATH")"

# 日志函数
log() {
    local level="$1"
    local message="$2"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[$timestamp] [$level] $message" >> "$LOG_PATH"
}

# 检测操作系统
detect_os() {
    case "$(uname -s)" in
        Darwin)
            echo "macos"
            ;;
        Linux*)
            echo "linux"
            ;;
        *)
            echo "unknown"
            ;;
    esac
}

# 检测显示服务器（仅 Linux）
detect_display_server() {
    if [ "$XDG_SESSION_TYPE" = "wayland" ]; then
        echo "wayland"
    else
        echo "x11"
    fi
}

# 获取当前活跃窗口（macOS）
get_current_window_macos() {
    osascript -e 'tell application "System Events" to get name of first application process whose frontmost is true' 2>/dev/null
}

# 获取当前活跃窗口（Linux X11）
get_current_window_x11() {
    if command -v xdotool &> /dev/null; then
        local window_id=$(xdotool getactivewindow 2>/dev/null)
        if [ -n "$window_id" ]; then
            xdotool getwindowname "$window_id" 2>/dev/null
        fi
    elif command -v wmctrl &> /dev/null; then
        wmctrl -l 2>/dev/null | grep '*' | tail -1 | awk '{$1=$2=$3=""; print substr($0,4)}'
    fi
}

# 获取当前活跃窗口（Linux Wayland）
get_current_window_wayland() {
    # Wayland 限制较多，尝试使用 gdbus（GNOME）
    if command -v gdbus &> /dev/null; then
        gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell \
            --method org.gnome.Shell.Eval "global.display.focus_window.name" 2>/dev/null | \
            grep -o '"[^"]*"' | head -1 | tr -d '"'
    fi
}

# 获取当前活跃窗口
get_current_window() {
    local os=$(detect_os)

    case "$os" in
        macos)
            get_current_window_macos
            ;;
        linux)
            local display_server=$(detect_display_server)
            case "$display_server" in
                wayland)
                    get_current_window_wayland
                    ;;
                *)
                    get_current_window_x11
                    ;;
            esac
            ;;
        *)
            echo ""
            ;;
    esac
}

# 判断是否为开发窗口
is_dev_window() {
    local window_name="$1"
    local dev_patterns="Visual Studio Code|Terminal|iTerm|Hyper|Alacritty|kitty|gnome-terminal|konsole"

    echo "$window_name" | grep -iE "$dev_patterns" > /dev/null
    return $?
}

# 检测 VS Code 是否运行（macOS）
check_vscode_macos() {
    pgrep -x "Code" > /dev/null 2>&1
    return $?
}

# 检测 VS Code 是否运行（Linux）
check_vscode_linux() {
    pgrep -f "Visual Studio Code" > /dev/null 2>&1 || pgrep -x "code" > /dev/null 2>&1 || pgrep -x "code-oss" > /dev/null 2>&1
    return $?
}

# 检测终端是否运行（macOS）
check_terminal_macos() {
    pgrep -x "Terminal" > /dev/null 2>&1 || pgrep -x "iTerm2" > /dev/null 2>&1
    return $?
}

# 检测终端是否运行（Linux）
check_terminal_linux() {
    pgrep -f "gnome-terminal" > /dev/null 2>&1 || \
    pgrep -f "konsole" > /dev/null 2>&1 || \
    pgrep -f "xfce4-terminal" > /dev/null 2>&1 || \
    pgrep -x "alacritty" > /dev/null 2>&1 || \
    pgrep -x "kitty" > /dev/null 2>&1
    return $?
}

# 获取可用的开发窗口列表（macOS）
get_available_windows_macos() {
    local windows=""

    if check_vscode_macos; then
        windows="Visual Studio Code"
    fi

    if check_terminal_macos; then
        if [ -n "$windows" ]; then
            windows="$windows|Terminal"
        else
            windows="Terminal"
        fi
    fi

    echo "$windows"
}

# 获取可用的开发窗口列表（Linux）
get_available_windows_linux() {
    local windows=""

    if check_vscode_linux; then
        windows="Visual Studio Code"
    fi

    if check_terminal_linux; then
        if [ -n "$windows" ]; then
            windows="$windows|Terminal"
        else
            windows="Terminal"
        fi
    fi

    echo "$windows"
}

# 获取可用的开发窗口列表
get_available_windows() {
    local os=$(detect_os)

    case "$os" in
        macos)
            get_available_windows_macos
            ;;
        linux)
            get_available_windows_linux
            ;;
        *)
            echo ""
            ;;
    esac
}

# 激活窗口（macOS）
activate_window_macos() {
    local app_name="$1"

    # 标准化应用名称
    case "$app_name" in
        *Code*|*code*)
            app_name="Visual Studio Code"
            ;;
        *Terminal*)
            # 优先使用 iTerm2，否则使用 Terminal.app
            if pgrep -x "iTerm2" > /dev/null 2>&1; then
                app_name="iTerm"
            else
                app_name="Terminal"
            fi
            ;;
    esac

    osascript -e "tell application \"$app_name\" to activate" 2>/dev/null
    return $?
}

# 激活窗口（Linux X11）
activate_window_x11() {
    local window_pattern="$1"

    # 先尝试 wmctrl
    if command -v wmctrl &> /dev/null; then
        wmctrl -a "$window_pattern" 2>/dev/null
        if [ $? -eq 0 ]; then
            return 0
        fi
    fi

    # 回退到 xdotool
    if command -v xdotool &> /dev/null; then
        local window_id=$(xdotool search --name "$window_pattern" 2>/dev/null | head -1)
        if [ -n "$window_id" ]; then
            xdotool windowactivate "$window_id" 2>/dev/null
            return $?
        fi
    fi

    return 1
}

# 激活窗口（Linux Wayland）
activate_window_wayland() {
    local window_pattern="$1"

    # Wayland 限制较多，尝试使用 gdbus（GNOME 特定）
    if command -v gdbus &> /dev/null; then
        # 尝试通过启动应用
        case "$window_pattern" in
            *Code*|*code*)
                if pgrep -f "code" > /dev/null 2>&1; then
                    # VS Code 已在运行，但 Wayland 无法直接激活
                    log "WARNING" "Wayland 环境下无法直接激活窗口，请使用 Alt+Tab 切换"
                    return 1
                else
                    code &> /dev/null &
                    return $?
                fi
                ;;
            *Terminal*)
                # 尝试启动默认终端
                gnome-terminal &> /dev/null &
                return $?
                ;;
        esac
    fi

    return 1
}

# 激活窗口
activate_window() {
    local window_pattern="$1"
    local os=$(detect_os)

    case "$os" in
        macos)
            activate_window_macos "$window_pattern"
            ;;
        linux)
            local display_server=$(detect_display_server)
            case "$display_server" in
                wayland)
                    activate_window_wayland "$window_pattern"
                    ;;
                *)
                    activate_window_x11 "$window_pattern"
                    ;;
            esac
            ;;
        *)
            return 1
            ;;
    esac
}

# 主激活逻辑
activate_dev_window() {
    log "INFO" "=== 窗口激活任务开始 ==="

    # 获取当前窗口
    local current_window=$(get_current_window)
    log "INFO" "当前活跃窗口: ${current_window:-未知}"

    if [ -n "$current_window" ] && is_dev_window "$current_window" && [ "$PREFERRED_WINDOW" = "Auto" ]; then
        log "INFO" "当前已在开发窗口，无需切换"
        return 0
    fi

    # 获取可用窗口
    local available_windows=$(get_available_windows)

    if [ -z "$available_windows" ]; then
        log "WARNING" "未找到可用的开发窗口"
        return 1
    fi

    log "INFO" "可用窗口: $available_windows"

    # 选择目标窗口
    local target_window=""

    if [ "$PREFERRED_WINDOW" != "Auto" ]; then
        case "$PREFERRED_WINDOW" in
            VSCode)
                target_window="Visual Studio Code"
                ;;
            Terminal)
                target_window="Terminal"
                ;;
        esac

        # 检查选中的窗口是否可用
        if ! echo "$available_windows" | grep -q "$target_window"; then
            log "WARNING" "偏好的窗口 ($PREFERRED_WINDOW) 未找到，使用默认优先级"
            target_window=$(echo "$available_windows" | cut -d'|' -f1)
        fi
    else
        # 默认选择第一个（VS Code 优先）
        target_window=$(echo "$available_windows" | cut -d'|' -f1)
    fi

    # 激活窗口
    log "INFO" "激活窗口: $target_window"

    if activate_window "$target_window"; then
        log "INFO" "=== 窗口激活成功 ==="
        return 0
    else
        log "ERROR" "=== 窗口激活失败 ==="
        return 1
    fi
}

# 执行激活
activate_dev_window
