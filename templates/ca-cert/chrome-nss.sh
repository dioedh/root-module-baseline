#!/bin/sh
# 把自签 CA 装进 Linux 上 Chrome / Chromium 的 NSS 共享库
#
# 用法:
#   sh chrome-nss.sh list
#   sh chrome-nss.sh add <证书文件> [昵称]
#   sh chrome-nss.sh del <昵称>
#
# 背景：Linux 上 Chromium 不用系统 ca-certificates，走自己的 NSS 库。
# M146 起默认库是 ~/.local/share/pki/nssdb；如果机器上还有老的 ~/.pki/nssdb，
# Chromium 会优先用老库。所以这里按"存在哪个用哪个"选，而不是写死新路径。
set -eu

DB=${NSSDB:-}
if [ -z "$DB" ]; then
    if [ -d "$HOME/.pki/nssdb" ]; then
        DB="$HOME/.pki/nssdb"
    else
        DB="$HOME/.local/share/pki/nssdb"
    fi
fi

if ! command -v certutil >/dev/null 2>&1; then
    echo "缺 certutil：Debian/Ubuntu 装 libnss3-tools，Fedora 装 nss-tools" >&2
    exit 1
fi

ACTION=${1:-list}

case $ACTION in
    list)
        echo "NSS 库: $DB"
        certutil -d "sql:$DB" -L
        ;;
    add)
        CERT=${2:?用法: chrome-nss.sh add <证书文件> [昵称]}
        NICK=${3:-Local CA}
        [ -f "$CERT" ] || { echo "找不到证书: $CERT" >&2; exit 1; }

        mkdir -p "$DB" 2>/dev/null || true
        # 同名昵称先删再加，保证幂等：certutil -A 遇到同名会直接报错，
        # 而换过证书后留旧条目等于信任了另一张证书，必须覆盖。
        certutil -d "sql:$DB" -D -n "$NICK" 2>/dev/null || true
        # "C,," = 只作为 CA 信任（可签发 SSL 服务器证书），不当个人证书、不当签名证书
        certutil -d "sql:$DB" -A -t "C,," -n "$NICK" -i "$CERT"

        if certutil -d "sql:$DB" -L -n "$NICK" >/dev/null 2>&1; then
            echo "已装入: $NICK → $DB"
        else
            echo "装入后查不到 $NICK，失败" >&2
            exit 1
        fi
        echo "Chrome 需要完全退出再启动才读新库（不是关标签页）"
        ;;
    del)
        NICK=${2:?用法: chrome-nss.sh del <昵称>}
        certutil -d "sql:$DB" -D -n "$NICK"
        echo "已删除: $NICK"
        ;;
    *)
        echo "用法: chrome-nss.sh list | add <证书> [昵称] | del <昵称>" >&2
        exit 2
        ;;
esac