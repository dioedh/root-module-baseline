#!/system/bin/sh
# post-fs-data 阶段：系统原库 + 用户证书，合并进模块 overlay（Android 7–13）
#
# 用法：拷成模块根的 post-fs-data.sh；或在自己的 post-fs-data.sh 里
#       `. "$MODDIR/tools/certs-to-system.sh"` 引入（注意 . 引入时 $0 不是模块路径，需先设 MODDIR）
#
# 14+ 不要用这个：证书库在 /apex/com.android.conscrypt，magic mount 盖不到，用 certs-to-apex.sh。
set -u

MODDIR=${MODDIR:-${0%/*}}
SYS=/system/etc/security/cacerts
APEX=/apex/com.android.conscrypt/cacerts
DST=$MODDIR$SYS
LOG=$MODDIR/ca-cert.log

mkdir -p "$MODDIR" 2>/dev/null || true
# 每次开机重写日志，避免无限增长
: > "$LOG" 2>/dev/null || LOG=/dev/null
log() { echo "[$(date '+%m-%d %H:%M:%S')] $*" >> "$LOG" 2>/dev/null; }

if [ -d "$APEX" ]; then
    log "检测到 $APEX：证书库在 APEX（Android 14+），本脚本不适用，请改用 certs-to-apex.sh"
    exit 0
fi

if [ ! -d "$SYS" ]; then
    log "没有 $SYS，系统库不存在，退出"
    exit 0
fi

# 先清后拷。不清的话，用户删掉的证书在 overlay 里还留着旧的，等于删了个寂寞。
rm -rf "$DST" 2>/dev/null || true
mkdir -p "$DST" || { log "建不出 $DST，退出"; exit 0; }

n_sys=0
for f in "$SYS"/*; do
    [ -f "$f" ] || continue
    cp -f "$f" "$DST/$(basename "$f")" 2>/dev/null && n_sys=$((n_sys + 1))
done

# 用户证书：必须遍历所有用户，只拷 user/0 的话分身和工作资料里照样不生效。
# 内容可能是 DER，系统库只认 PEM，所以逐个探头部再决定转不转。文件名沿用系统的 <hash>.0。
n_usr=0
for u in /data/misc/user/*; do
    d=$u/cacerts-added
    [ -d "$d" ] || continue
    for f in "$d"/*; do
        [ -f "$f" ] || continue
        base=$(basename "$f")
        target=$DST/$base
        if grep -q -- '-----BEGIN CERTIFICATE-----' "$f" 2>/dev/null; then
            cp -f "$f" "$target" 2>/dev/null || continue
        else
            {
                echo '-----BEGIN CERTIFICATE-----'
                base64 < "$f" | tr -d '\n' | fold -w 64
                echo
                echo '-----END CERTIFICATE-----'
            } > "$target" 2>/dev/null || continue
        fi
        chmod 0755 "$target" 2>/dev/null || true
        n_usr=$((n_usr + 1))
    done
done

# 权限与 SELinux 标签：标签不对，挂上去系统也读不到
chown 0:0 "$DST"/* 2>/dev/null || true
chmod 0755 "$DST"/* 2>/dev/null || true
chcon u:object_r:system_file:s0 "$DST" 2>/dev/null || restorecon -R "$DST" 2>/dev/null || true

log "完成：系统库 $n_sys 个，用户证书 $n_usr 个，落到 $DST（重启后生效）"
exit 0