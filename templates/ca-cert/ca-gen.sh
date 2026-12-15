#!/system/bin/sh
# 生成自签根 CA，一次产出 PEM / DER / 私钥 / 系统库文件名
#
# 用法: sh ca-gen.sh [输出目录] [有效天数] [CN 名]
# 示例: sh ca-gen.sh ./out 3650 "My Local CA"
#
# 依赖: openssl 1.1.1+（用到了 -addext）。Android 系统分区不带 openssl，
#       请在电脑上跑，或 Termux 里 pkg install openssl。设备侧只负责拷文件。
set -eu

OUT=${1:-ca}
DAYS=${2:-3650}
CN=${3:-Local Root CA}

if ! command -v openssl >/dev/null 2>&1; then
    echo "缺 openssl：请在电脑侧执行，或 Termux 里 pkg install openssl" >&2
    exit 1
fi

mkdir -p "$OUT"

# 4096 位 RSA。不用 ECDSA 是因为部分旧 WebView / 老 Java 实现对曲线支持不全，
# 握手直接失败，比密钥长点更麻烦。
openssl genrsa -out "$OUT/ca.key" 4096 2>/dev/null
chmod 600 "$OUT/ca.key"

# basicConstraints pathlen:0 —— 这张 CA 只签叶子证书，不许再往下签 CA。
# keyUsage 必须 critical，且只给 keyCertSign+cRLSign，多给了系统反而可能拒。
openssl req -x509 -new -nodes -key "$OUT/ca.key" -sha256 -days "$DAYS" \
    -subj "/C=CN/O=Local CA/CN=$CN" \
    -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -addext "subjectKeyIdentifier=hash" \
    -out "$OUT/ca.crt"

openssl x509 -in "$OUT/ca.crt" -outform DER -out "$OUT/ca.der"

# 系统库按 subject_hash_old 找文件名。Android 7+ 内部用新哈希，
# 但 /system/etc/security/cacerts 这套目录至今仍按 old 哈希命名，
# 所以两个都算出来，落盘用 old，新哈希只打印备查。
H_OLD=$(openssl x509 -in "$OUT/ca.crt" -subject_hash_old -noout)
H_NEW=$(openssl x509 -in "$OUT/ca.crt" -subject_hash -noout)
cp -f "$OUT/ca.crt" "$OUT/$H_OLD.0"

printf '证书      : %s\n' "$OUT/ca.crt"
printf '私钥      : %s （不要入库、不要进模块包）\n' "$OUT/ca.key"
printf 'DER       : %s\n' "$OUT/ca.der"
printf '系统库名  : %s.0\n' "$H_OLD"
printf '新旧哈希  : old=%s  new=%s\n' "$H_OLD" "$H_NEW"