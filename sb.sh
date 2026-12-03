#!/usr/bin/env bash

sb() {
    local BIN="${SB_BIN:-/opt/homebrew/bin/sketchybar}"
    local CFG="${SB_CONFIG:-$HOME/.config/sketchybar/sketchybarrc}"
    local MODE="${SB_MODE:-auto}"
    _exists() {
        command -v "$1" >/dev/null 2>&1
    }
    _running() {
        pgrep -x sketchybar >/dev/null 2>&1
    }
    # brew services registers a LaunchAgent plist; checking for it is instant,
    # whereas `brew services list` boots Ruby (~1s) on every sb call.
    _brew_label() {
        local l
        for l in sh.brew.sketchybar homebrew.mxcl.sketchybar; do
            [[ -f "$HOME/Library/LaunchAgents/$l.plist" ]] && {
                echo "$l"
                return 0
            }
        done
        return 1
    }
    _using_brew() {
        [[ "$MODE" == "brew" ]] && return 0
        [[ "$MODE" == "manual" ]] && return 1
        _brew_label >/dev/null && return 0
        # stopped via brew services (plist removed) but still a brew-installed service
        _exists brew && [[ -d "${HOMEBREW_PREFIX:-/opt/homebrew}/opt/sketchybar" ]]
    }
    _start_manual() {
        if ! _exists "$BIN"; then
            echo "sb: sketchybar not found at $BIN"
            return 1
        fi
        nohup "$BIN" --config "$CFG" >/dev/null 2>&1 &
        disown
    }
    _stop_manual() {
        pkill -x sketchybar 2>/dev/null
    }
    _restart_manual() {
        _stop_manual
        sleep 0.2
        _start_manual
    }
    _reload_soft() {
        "$BIN" --reload >/dev/null 2>&1 || return 1
    }
    local cmd="${1:-toggle}"
    case "$cmd" in
    toggle) if _running; then
        if _using_brew; then
            brew services stop sketchybar >/dev/null 2>&1 || true
        else
            _stop_manual
        fi
        echo "sb: stopped"
    else
        if _using_brew; then
            brew services start sketchybar >/dev/null 2>&1 || true
        else
            _start_manual
        fi
        echo "sb: started"
    fi ;;
    start)
        if _running; then
            echo "sb: already running"
            return 0
        fi
        if _using_brew; then
            brew services start sketchybar
        else
            _start_manual
        fi
        ;;
    stop)
        if ! _running; then
            echo "sb: not running"
            return 0
        fi
        if _using_brew; then
            brew services stop sketchybar
        else
            _stop_manual
        fi
        ;;
    restart) if _using_brew; then
        # kickstart -k restarts the already-loaded agent directly (no Ruby)
        local label
        label="$(_brew_label)" && launchctl kickstart -k "gui/$(id -u)/$label" 2>/dev/null ||
            brew services restart sketchybar
    else
        _restart_manual
    fi ;;
    reload)
        if ! _running; then
            echo "sb: not running"
            return 1
        fi
        _reload_soft && echo "sb: reloaded" || {
            echo "sb: soft reload failed; doing restart"
            sb restart
        }
        ;;
    status) if _running; then
        if _using_brew; then
            echo "sb: running (brew $(_brew_label || echo unknown))"
        else
            echo "sb: running (manual)"
        fi
    else
        echo "sb: stopped"
    fi ;;
    *)
        echo "sb: usage: sb [toggle|start|stop|restart|reload|status]"
        return 1
        ;;
    esac
}

# Only auto-invoke when this file is executed directly (`sb.sh toggle`,
# `./sb.sh restart`). When it's *sourced* — to load the `sb` function into
# an interactive shell — `$@` is whatever the shell's own args happen to be
# (usually none), which used to fall through to `cmd="toggle"` and silently
# flip the bar's running state every time the shell config was reloaded.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    sb "$@"
fi
