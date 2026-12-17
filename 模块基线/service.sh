#!/system/bin/sh
# ---------------------------------------------------------------------------
# service：开机后期，zygote 已启动，与系统并行运行。
# 适合：常驻守护进程、定时任务、需要长期跑的逻辑。
#
# 注意：这个脚本【不是】前台进程，Magisk 在后台执行它。
#       要常驻必须自己处理循环与退出；脚本本身返回不代表进程结束。
#       不要在里面对 UI 做操作，此时用户界面可能还没就绪。
#
# MMT 安装时会自动注入 MODPATH / MODDIR / MODID，下面的兜底只在
# 原生 Magisk 模式（没有 common/functions.sh）下才真正生效。
# ---------------------------------------------------------------------------
: "${MODDIR:=${0%/*}}"
: "${MODPATH:=$MODDIR}"

# 权限由进程 umask 决定，不靠调用方的默认值（adb/su 侧常见 000：mkdir 建 777、>> 建 666）
umask 022

# ---- 动态检测：进入打点（整段可删，删掉不影响模块运行）----
# 写在模块自己的数据目录 /data/adb/<id>/run，不写模块目录（升级会整体替换）。
# 优先用安装期注入的 MODID；没有注入（原生 Magisk 模式）才从 MODDIR 推，
# 且 MODDIR 必须确实指向 /data/adb/modules/<id>，否则视为取不到。
_ID=''
if [ -n "$MODID" ]; then
  _ID=$MODID
else
  case "$MODDIR" in
    /data/adb/modules/*) _ID=${MODDIR#/data/adb/modules/} ;;
  esac
fi
# 只认合法 id：小写字母开头，只含 a-z0-9._-。手动 `sh 脚本名` 执行时
# MODDIR 会算出 "service.sh"，从别处执行会算出 "tmp"，不拦就会在
# /data/adb 下建出清不掉的垃圾目录。
case "$_ID" in
  ''|[!a-z]*|*[!a-z0-9._-]*) _ID='' ;;
esac
_RUN=/data/adb/$_ID/run
[ -n "$_ID" ] && mkdir -p "$_RUN" 2>/dev/null
[ -n "$_ID" ] && echo "$(date +%s)" > "$_RUN/svc.start" 2>/dev/null
# ---- 打点结束 ----

# ---- 限流库：lib/ratelimit.sh（整段可删）----
# 目标级令牌桶：同一 host/IP 在短窗口内重复才拒绝，跨目标并行不受影响（§16）。
# 模块里没有这个库时整段跳过，不影响启动。
if [ -n "$_ID" ] && [ -f "$MODDIR/lib/ratelimit.sh" ]; then
  STATE_DIR=/data/adb/$_ID
  . "$MODDIR/lib/ratelimit.sh"
  rl_gc
fi
# 你的逻辑写在下面。默认什么都不做。

# ---- 动态检测：退出打点（整段可删）----
# 常驻型模块（末尾 exec 守护进程、或写成死循环）不会执行到这里，
# 这是设计如此：verify 只把 svc.start 当"启动过"的证据，
# 有没有真在跑靠进程和功能探针判断，不靠这个 end。
# $? 是上面最后一条命令的退出码。默认模板里上面没有业务命令，
# 记到的其实是打点自身的结果；把逻辑写进来之后它才代表你的退出码。
_rc=$?
[ -n "$_ID" ] && echo "$(date +%s) $_rc" > "$_RUN/svc.end" 2>/dev/null
# ---- 打点结束 ----
