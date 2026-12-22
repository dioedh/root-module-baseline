#!/system/bin/sh
# 把一张或多张证书装进系统信任库目录（一般指向模块的 overlay 目录）
#
# 用法: sh ca-install.sh <证书文件或目录> <目标系统库目录>
# 示例: sh ca-install.sh ./out /data/adb/modules/mycert/system/etc/security/cacerts
#
# 目标目录先建好再拷；同名文件直接覆盖，不同名共存。
# 设备上没有 openssl 时，只接受已经按 <hash>.0 命名好的文件（由 ca-gen.sh 在电脑侧产出）。
set -eu

SRC=${1:?用法: ca-install.sh <证书文件或目录> <目标系统库目录>}
DST=${2:?用法: ca-install.sh <证书文件或目录> <目标系统库目录>}

HAVE_OPENSSL=0
if command -v openssl >/dev/null 2>&1; then
    HAVE_OPENSSL=1
fi

# DER(二进制) → PEM；本来就是 PEM 就原样用。系统库只认 PEM。
to_pem() {
    _in=$1
    _out=$2
    if grep -q -- '-----BEGIN CERTIFICATE-----' "$_in" 2>/dev/null; then
        cp -f "$_in" "$_out"
    else
        {
            echo '-----BEGIN CERTIFICATE-----'
            base64 < "$_in" | tr -d '\n' | fold -w 64
            echo
            echo '-----END CERTIFICATE-----'
        } > "$_out"
    fi
}

mkdir -p "$DST"
# 临时目录放目标盘上，避免 /data/local/tmp 与 overlay 跨文件系统拷贝
TMP="$DST/.incoming.$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM

if [ -d "$SRC" ]; then
    set -- "$SRC"/*
else
    set -- "$SRC"
fi

ok=0
skip=0
for f in "$@"; do
    [ -f "$f" ] || continue
    name=$(basename "$f")

    if [ "$HAVE_OPENSSL" -eq 0 ]; then
        # 没有 openssl 就只能信文件名：必须是 8 位十六进制 + .0
        case $name in
            [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f].0) ;;
            *)
                echo "跳过（无 openssl，且文件名不是 <hash>.0）: $name" >&2
                skip=$((skip + 1))
                continue
                ;;
        esac
        cp -f "$f" "$DST/$name"
        chmod 0755 "$DST/$name"
        chown 0:0 "$DST/$name" 2>/dev/null || true
        echo "已装: $name"
        ok=$((ok + 1))
        continue
    fi

    pem="$TMP/$name.pem"
    to_pem "$f" "$pem"
    # 转完必须能被解析，否则就是半截文件或不是证书，不能往系统库里塞
    if ! openssl x509 -in "$pem" -noout -subject >/dev/null 2>&1; then
        echo "跳过（解析不出证书）: $name" >&2
        skip=$((skip + 1))
        continue
    fi

    h=$(openssl x509 -in "$pem" -subject_hash_old -noout 2>/dev/null || true)
    if [ -z "$h" ]; then
        h=$(openssl x509 -in "$pem" -subject_hash -noout)
    fi

    cp -f "$pem" "$DST/$h.0"
    chmod 0755 "$DST/$h.0"
    chown 0:0 "$DST/$h.0" 2>/dev/null || true
    subj=$(openssl x509 -in "$pem" -noout -subject 2>/dev/null | sed 's/^subject=//')
    echo "已装: $name → $h.0  ($subj)"
    ok=$((ok + 1))
done

echo "完成：装入 $ok 个，跳过 $skip 个，目标 $DST"