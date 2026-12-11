# ---------------------------------------------------------------------------
# 模块目录之外的脚本：Magisk 侧 boot-completed.sh 会被装成
# /data/adb/service.d/<id>-boot-completed.sh，uninstall 兜底脚本也在同一目录。
# 它们不随模块目录删除，这里按 id 精确回收，避免卸载后仍被开机拉起。
# 下面按模块目录名取 id，取不到就跳过。
# ---------------------------------------------------------------------------
# Magisk 正常卸载会带 MODPATH；原生模式或异常环境里它为空，退回脚本所在目录。
# 不兜底的话 _modid 取空，整段删除被跳过，卸载后 /data/adb/<id>/ 会留一堆残留。
: "${MODPATH:=${0%/*}}"
_modid=${MODPATH##*/}

# 保留名护栏：取空、取到 . / .. 、带路径分隔符，或取到系统目录名时一律跳过，
# 避免 rm -rf /data/adb/ 或 rm -rf /data 这种灾难。
case "$_modid" in
    ""|.|..|*/*|modules|modules_update|service.d|lspd|adb|mh|bin|magisk) _modid='' ;;
esac

[ -n "$_modid" ] && rm -f "/data/adb/service.d/$_modid-boot-completed.sh" "/data/adb/service.d/$_modid-uninstall.sh" 2>/dev/null

# 数据目录：模块所有运行期产物（打点、日志、缓存）都在 /data/adb/<id>/，
# 卸载时整目录删掉，模块目录之外不留任何东西。
[ -n "$_modid" ] && rm -rf "/data/adb/$_modid" 2>/dev/null

# Don't modify anything after this
if [ -f $INFO ]; then
  while read LINE; do
    if [ "$(echo -n $LINE | tail -c 1)" == "~" ]; then
      continue
    elif [ -f "$LINE~" ]; then
      mv -f $LINE~ $LINE
    else
      rm -f $LINE
      while true; do
        LINE=$(dirname $LINE)
        [ "$(ls -A $LINE 2>/dev/null)" ] && break 1 || rm -rf $LINE
      done
    fi
  done < $INFO
  rm -f $INFO
fi
