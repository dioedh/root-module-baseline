#!/system/bin/sh
# service 阶段：把合并后的证书库注入 conscrypt APEX 与已运行进程（Android 14+）
#
# 用法：拷成模块根的 service.sh；或由自己的 service.sh 后台调用
#      （本脚本会等 boot_completed，别在 post-fs-data 阶段调）
#
# 为什么 14+ 要这么绕：证书库进了 /apex/com.android.conscrypt/cacerts，
# APEX 是只读挂载，magic mount 覆盖 /system/etc/security/cacerts 对它无效。
# 只能自己把 /system/etc/security/cacerts 换成 tmpfs，填好内容，
# 再 bind 进 APEX 和各进程的 mount namespace。
set -u

APEX=/apex/com.android.conscrypt/cacerts
SYS=/system/etc/security/cacerts
TMP=/data/local/tmp/ca-cert-tmp
LOG=/data/local/tmp/ca-cert.log

: > "$LOG" 2>/dev/null || LOG=/dev/null
log() { echo "[$(date '+%m-%d %H:%M:%S')] $*" >> "$LOG" 2>/dev/null; }

# 证书库还没出来就动手，必然失败。等 boot_completed，最多等 180 秒。
n=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ]; do
    n=$((n + 1))
    [ "$n" -gt 180 ] && { log "等 boot_completed 超时，放弃注入"; exit 0; }
    sleep 1
done

[ -d "$APEX" ] || { log "没有 $APEX，非 14+ 机型，退出"; exit 0; }
[ -d "$SYS" ] || { log "没有 $SYS，退出"; exit 0; }

if ! command -v nsenter >/dev/null 2>&1; then
    log "缺 nsenter（toybox 未提供），无法注入 APEX，退出"
    exit 0
fi

# 收集阶段：APEX 原库 + 系统库 + 用户证书，全放进临时目录
rm -rf "$TMP"
mkdir -p "$TMP" && chmod 0700 "$TMP" || { log "建不出 $TMP，退出"; exit 0; }

n_src=0
for d in "$APEX" "$SYS"; do
    for f in "$d"/*; do
        [ -f "$f" ] || continue
        cp -f "$f" "$TMP/$(basename "$f")" 2>/dev/null && n_src=$((n_src + 1))
    done
done

# 用户证书：多用户遍历，DER 转 PEM，名字沿用系统给的文件名
n_usr=0
for u in /data/misc/user/*; do
    d=$u/cacerts-added
    [ -d "$d" ] || continue
    for f in "$d"/*; do
        [ -f "$f" ] || continue
        base=$(basename "$f")
        if grep -q -- '-----BEGIN CERTIFICATE-----' "$f" 2>/dev/null; then
            cp -f "$f" "$TMP/$base" 2>/dev/null || continue
        else
            {
                echo '-----BEGIN CERTIFICATE-----'
                base64 < "$f" | tr -d '\n' | fold -w 64
                echo
                echo '-----END CERTIFICATE-----'
            } > "$TMP/$base" 2>/dev/null || continue
        fi
        n_usr=$((n_usr + 1))
    done
done

# 落位阶段：把 $SYS 顶成 tmpfs，再灌内容。tmpfs 起来后原目录内容仍在底层，不影响。
mount -t tmpfs tmpfs "$SYS" 2>/dev/null || { log "mount tmpfs 到 $SYS 失败，退出"; rm -rf "$TMP"; exit 0; }
for f in "$TMP"/*; do
    [ -f "$f" ] || continue
    mv -f "$f" "$SYS/$(basename "$f")" 2>/dev/null || true
done
chown 0:0 "$SYS"/* 2>/dev/null || true
chmod 0755 "$SYS"/* 2>/dev/null || true
# 标签错的话，挂进进程也读不到
chcon u:object_r:system_file:s0 "$SYS"/* 2>/dev/null || restorecon -R "$SYS" 2>/dev/null || true
rm -rf "$TMP"

# 注入函数：把 $SYS bind 进目标进程的 mount namespace
inject() {
    _pid=$1
    [ -d "/proc/$_pid" ] || return 0
    nsenter --mount="/proc/$_pid/ns/mnt" -- mount --bind "$SYS" "$APEX" 2>/dev/null \
        || nsenter -t "$_pid" -m -- mount --bind "$SYS" "$APEX" 2>/dev/null \
        || return 1
    return 0
}

# zygote 是后续所有 App 的父进程，先注它，新起的 App 自动继承
ok=0
fail=0
for zn in zygote zygote64; do
    zp=$(pidof "$zn" 2>/dev/null) || continue
    for p in $zp; do
        if inject "$p"; then ok=$((ok + 1)); else fail=$((fail + 1)); fi
        # 已在跑的子进程不会重新继承，逐个补挂
        for c in $(ps -o PID -P "$p" 2>/dev/null | grep -v PID); do
            [ "$c" = "$p" ] && continue
            if inject "$c"; then ok=$((ok + 1)); else fail=$((fail + 1)); fi
        done
    done
done

log "完成：来源 $n_src 个，用户证书 $n_usr 个；注入成功 $ok 个进程，失败 $fail 个"
[ "$fail" -gt 0 ] && log "有进程注入失败：老进程可能要重启，或 SELinux 拦了 bind"
exit 0