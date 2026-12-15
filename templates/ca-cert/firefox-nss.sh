#!/bin/sh
# 把 CA 装进 Firefox 自己的 NSS 证书库（cert9.db），Linux 桌面 / Android(Termux) 通用。
# Firefox 不读系统证书库，policies.json 只在桌面生效，Android 版只能直接写 NSS 库。
#
# 用法:
#   firefox-nss.sh list                       列出所有 profile 和库里的自制 CA
#   firefox-nss.sh add <证书> [昵称] [profile] 装证书（DER/PEM 都行，重名会先删再装）
#   firefox-nss.sh del <昵称> [profile]        删证书
#
# profile 省略时自动遍历：~/.mozilla/firefox、snap、librewolf、waterfox、
# 以及 Android 的 /data/data/org.mozilla.firefox/files/mozilla（需 root）。
set -eu

trust='C,,'          # C = 可作为 CA 签发，后半截空 = 不限制用途
nick_default='local-ca'

need_certutil() {
    command -v certutil >/dev/null 2>&1 || {
        echo "缺少 certutil（libnss3-tools / nss-tools / Termux 的 nss 包），无法直接写 NSS 库" >&2
        exit 1
    }
}

find_profiles() {
    for base in \
        "$HOME/.mozilla/firefox" \
        "$HOME/snap/firefox/common/.mozilla/firefox" \
        "$HOME/.librewolf" \
        "$HOME/.waterfox" \
        "$HOME/.mozilla/seamonkey" \
        /data/data/org.mozilla.firefox/files/mozilla \
        /data/data/org.mozilla.firefox/files/mozilla/../mozilla
    do
        [ -d "$base" ] || continue
        for p in "$base"/*; do
            [ -d "$p" ] || continue
            [ -f "$p/cert9.db" ] && echo "$p"
        done
    done
}

# 取证书的显示名：优先 openssl，没有就用文件名
cert_label() {
    if command -v openssl >/dev/null 2>&1; then
        openssl x509 -in "$1" -inform PEM -noout -subject 2>/dev/null && return 0
        openssl x509 -in "$1" -inform DER -noout -subject 2>/dev/null && return 0
    fi
    echo "证书文件: $1"
}

cmd=${1:-list}
case "$cmd" in
list)
    found=0
    for p in $(find_profiles); do
        found=1
        echo "== $p"
        if command -v certutil >/dev/null 2>&1; then
            certutil -d "sql:$p" -L 2>/dev/null | sed -n '1,40p' || echo "  (读不出，可能被占用或需权限)"
        else
            echo "  (无 certutil，跳过列举)"
        fi
    done
    [ "$found" -eq 1 ] || echo "没找到带 cert9.db 的 Firefox profile"
    ;;

add)
    [ $# -ge 2 ] || { echo "用法: $0 add <证书> [昵称] [profile]" >&2; exit 2; }
    cert=$1
    nick=${2:-$nick_default}
    target=${3:-}
    [ -f "$cert" ] || { echo "找不到证书: $cert" >&2; exit 2; }
    need_certutil
    echo "证书: $(cert_label "$cert")"

    if [ -n "$target" ]; then
        profiles=$target
    else
        profiles=$(find_profiles)
    fi
    [ -n "$profiles" ] || { echo "没找到 Firefox profile（cert9.db）" >&2; exit 1; }

    rc=0
    for p in $profiles; do
        # 先删同名再装，保证重复执行结果一致
        certutil -d "sql:$p" -D -n "$nick" >/dev/null 2>&1 || true
        if certutil -d "sql:$p" -A -t "$trust" -n "$nick" -i "$cert" >/dev/null 2>&1; then
            echo "已装入: $p"
        else
            echo "装入失败: $p" >&2
            rc=1
        fi
    done
    echo "提示: Firefox 需完全退出（含后台进程）再启动；Android 上还要保证 profile 没被占用"
    exit $rc
    ;;

del)
    [ $# -ge 2 ] || { echo "用法: $0 del <昵称> [profile]" >&2; exit 2; }
    nick=$1
    target=${2:-}
    need_certutil
    if [ -n "$target" ]; then profiles=$target; else profiles=$(find_profiles); fi
    [ -n "$profiles" ] || { echo "没找到 Firefox profile" >&2; exit 1; }
    rc=0
    for p in $profiles; do
        if certutil -d "sql:$p" -D -n "$nick" >/dev/null 2>&1; then
            echo "已删除: $p"
        else
            echo "库里没有该昵称: $p"
            rc=1
        fi
    done
    exit $rc
    ;;

*)
    sed -n '2,14p' "$0"
    exit 2
    ;;
esac