#!/system/bin/sh
# ---------------------------------------------------------------------------
# post-fs-data：开机最早期，data 已挂载、zygote 还没起。
# 适合：挂载/替换系统文件、resetprop、准备目录。
#
# 注意：这个阶段是【阻塞】的，Magisk 给的上限约 10 秒。
#       在这里 sleep、等网络、跑重活，会直接拖慢开机甚至被强杀。
#       要等开机完成请用 boot-completed.sh，要常驻请用 service.sh。
#
# MMT 安装时会自动注入 MODPATH / MODDIR / MODID，下面的兜底只在
# 原生 Magisk 模式（没有 common/functions.sh）下才真正生效。
# ---------------------------------------------------------------------------
: "${MODDIR:=${0%/*}}"
: "${MODPATH:=$MODDIR}"

# ---- 动态检测：进入打点（整段可删，删掉不影响模块运行）----
# tools/verify.ps1 靠这里判断"这一段到底跑没跑"：
#   run/ 下没有任何 pfd.* 文件  -> 这一段从未执行（没重启 / 被禁用 / 没装上）
#   有 pfd.start 没有 pfd.end   -> 脚本中途退出，或被 10 秒上限强杀
# 两次 echo 是纯重定向，微秒级，不占这个阶段的 10 秒预算。
_RUN=$MODDIR/run
mkdir -p "$_RUN" 2>/dev/null
echo "$(date +%s)" > "$_RUN/pfd.start" 2>/dev/null
# ---- 打点结束 ----

# 你的逻辑写在下面。默认什么都不做。

# ---- 动态检测：退出打点（整段可删）----
# 如果上面用了 exec（进程替换），这行不会执行，verify 会报"未正常结束"，属预期。
# 想让 exec 也被正确识别，把 exec 换成 命令 & 即可。
_rc=$?
echo "$(date +%s) $_rc" > "$_RUN/pfd.end" 2>/dev/null
# ---- 打点结束 ----