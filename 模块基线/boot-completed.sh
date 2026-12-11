#!/system/bin/sh
# ---------------------------------------------------------------------------
# boot-completed：系统完全开机后才执行（sys.boot_completed=1）。
# 适合：需要系统就绪才能做的事，比如启动需要框架/网络的程序、
#       注册任务、拉起 UI。
#
# 注意：文件名必须是 boot-completed.sh。
#   - KernelSU：MMT 会把它装到 boot-completed.d，由 KSU 原生调度。
#   - Magisk：没有这个机制，MMT 会把它转到 service.d，并【自动】在外面
#     包一层 "等 sys.boot_completed=1 再 sleep 3" 的逻辑。
#   所以这里不要自己再写等待开机完成的循环，会变成等两次。
#
# MMT 安装时会自动注入 MODPATH / MODDIR / MODID，下面的兜底只在
# 原生 Magisk 模式（没有 common/functions.sh）下才真正生效。
# ---------------------------------------------------------------------------
: "${MODDIR:=${0%/*}}"
: "${MODPATH:=$MODDIR}"

# ---- 动态检测：进入打点（整段可删，删掉不影响模块运行）----
_RUN=$MODDIR/run
mkdir -p "$_RUN" 2>/dev/null
echo "$(date +%s)" > "$_RUN/boot.start" 2>/dev/null
# ---- 打点结束 ----

# 你的逻辑写在下面。默认什么都不做。

# ---- 动态检测：退出打点（整段可删）----
_rc=$?
echo "$(date +%s) $_rc" > "$_RUN/boot.end" 2>/dev/null
# ---- 打点结束 ----