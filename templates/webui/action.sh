#!/system/bin/sh
# 「操作」按钮入口：点一下在浏览器里打开本模块页面。
#
# 为什么不用 file://：Android 7 起跨应用传 file:// 会被拦，主流手机浏览器也基本
# 不认 file:// 地址，点下去常常是「没反应」。这里用管理器自带的 busybox httpd
# 把 webroot/ 起在 127.0.0.1 上，只走本机回环，不对外开放、不依赖网络。
#
# 为什么端口不写死：一台手机上可能装了好几个带页面的模块，谁先点谁占端口。端口
# 写死的话，后点的模块服务起不来、浏览器却照样打开那个地址，看到的是前一个模块
# 的页面。所以从 18080 起逐个试，占到哪个用哪个，页面地址跟着实际端口走。
#
# 放在模块根目录，文件名必须是 action.sh，首行必须是 shebang，否则部分管理器里
# 点「操作」不会有任何反应。

# 兜底写法：管理器注入了就用注入值，没注入才自己算
: "${MODDIR:=${0%/*}}"

WEBROOT="$MODDIR/webroot"
PORTS='18080 18081 18082 18083 18084 18085 18086 18087 18088 18089'

if [ ! -d "$WEBROOT" ]; then
    echo "缺少 webroot/ 目录，没有页面可开"
    exit 1
fi

BB=''
for c in /data/adb/magisk/busybox /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox; do
    if [ -x "$c" ]; then
        BB=$c
        break
    fi
done
if [ -z "$BB" ]; then
    BB=$(command -v busybox 2>/dev/null)
fi
if [ -z "$BB" ]; then
    echo "找不到 busybox，起不了本地页面服务"
    exit 1
fi

# 回收上一次遗留的页面服务。httpd 是守护式启动，脚本拿不到它真正的进程号，
# 所以按命令行认：凡命令行里同时是 httpd、且挂的就是本模块 webroot 的进程收掉。
# 不收的话，每点一次「操作」就多留一个占端口、占进程的残留。
reclaim_old_httpd() {
    # 先用 /proc/<pid>/comm 预筛（纯 shell 内置 read，不 fork），只对 httpd/busybox
    # 才去读 cmdline。否则几百上千个进程各 fork 一次 tr，点一下要等好几秒。
    for proc in /proc/[0-9]*; do
        pid=${proc#/proc/}
        # /proc 下还有 8350_reg 这类非数字目录，不是进程，跳过
        case "$pid" in ''|*[!0-9]*) continue ;; esac
        comm=''
        # 整块带 2>/dev/null：进程可能在扫描中途退出，重定向报错不该冒到用户眼前
        { read -r comm < "$proc/comm"; } 2>/dev/null || continue
        case "$comm" in
            *httpd*|*busybox*) ;;
            *) continue ;;
        esac
        cmd=$( { tr '\0' ' ' < "$proc/cmdline"; } 2>/dev/null )
        case "$cmd" in
            *"$WEBROOT"*) kill "$pid" 2>/dev/null ;;
        esac
    done
}

reclaim_old_httpd

# 端口是否已被占用：看内核里有没有进程在该端口 LISTEN（状态 0A）
port_busy() {
    HEX=$(printf '%04X' "$1" 2>/dev/null)
    [ -n "$HEX" ] || return 1
    for f in /proc/net/tcp /proc/net/tcp6; do
        [ -r "$f" ] || continue
        if "$BB" awk -v h=":$HEX" '$2 ~ h && $4 == "0A" { f = 1 } END { exit !f }' "$f" 2>/dev/null; then
            return 0
        fi
    done
    return 1
}

PORT=''
for p in $PORTS; do
    port_busy "$p" && continue
    # 不带 -f：httpd 自己守护化到后台，脚本起完即返回，不挂住管理器终端
    "$BB" httpd -p "127.0.0.1:$p" -h "$WEBROOT" >/dev/null 2>&1
    i=0
    while [ "$i" -lt 20 ]; do
        if port_busy "$p"; then
            PORT=$p
            break
        fi
        sleep 0.1 2>/dev/null || sleep 1
        i=$((i + 1))
    done
    [ -n "$PORT" ] && break
done

if [ -z "$PORT" ]; then
    echo "18080-18089 都被占用，没能起本地页面服务"
    exit 1
fi

# 服务确认起来了才开浏览器：起不来还照开，看到的就是别人的页面
am start -a android.intent.action.VIEW -d "http://127.0.0.1:$PORT/" >/dev/null 2>&1
echo "页面服务已起: http://127.0.0.1:$PORT/"