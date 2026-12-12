#!/system/bin/sh
# 「操作」按钮入口：点一下在浏览器里打开本模块页面。
#
# 为什么不用 file://：Android 7 起跨应用传 file:// 会被拦，主流手机浏览器也基本
# 不认 file:// 地址，点下去常常是「没反应」。这里用管理器自带的 busybox httpd
# 把 webroot/ 起在 127.0.0.1 上，只走本机回环，不对外开放、不依赖网络。
#
# 放在模块根目录，文件名必须是 action.sh，首行必须是 shebang，否则部分管理器里
# 点「操作」不会有任何反应。

# 兜底写法：管理器注入了就用注入值，没注入才自己算
: "${MODDIR:=${0%/*}}"

# 端口只在本机回环上监听；换端口记得同步改页面里的接口地址
PORT=18080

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

# 没有 -f 时 httpd 自己转后台。已经在跑的话这次会失败，页面照样能打开，不用管。
"$BB" httpd -p 127.0.0.1:$PORT -h "$MODDIR/webroot" >/dev/null 2>&1

am start -a android.intent.action.VIEW -d "http://127.0.0.1:$PORT/" >/dev/null 2>&1