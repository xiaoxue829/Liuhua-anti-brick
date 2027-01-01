SKIPUNZIP=1
# Liuhua防格机  频道: @vip_Liuhua
MODDIR=${MODPATH}

ui_print "Liuhua防格机模块 v1.0"

ZIP=${ZIPFILE:-${3:-}}
[ -n "$ZIP" ] && [ -f "$ZIP" ] || abort "! zip path unavailable"

unzip -oq "$ZIP" -d "$MODDIR" 2>/dev/null \
  || abort "! extract failed"

[ -f "$MODDIR/module.prop" ] || abort "! module.prop missing"
for F in service.sh post-fs-data.sh sepolicy.rule guard.sh system/bin/rm system/bin/dd system/bin/mount; do
  [ -f "$MODDIR/$F" ] || abort "! missing $F"
done
for F in service.sh post-fs-data.sh guard.sh system/bin/rm system/bin/dd customize.sh; do
  sh -n "$MODDIR/$F" || abort "! syntax error: $F"
done

# 备份真实 toybox：guard 必须有一个不经过包装器的执行入口
mkdir -p "$MODDIR/real" 2>/dev/null
if [ -x /system/bin/toybox ] && [ ! -L /system/bin/toybox ]; then
  SZ=$(stat -c %s /system/bin/toybox 2>/dev/null || echo 0)
  if [ "$SZ" -gt 4096 ]; then
    cp -f /system/bin/toybox "$MODDIR/real/toybox" 2>/dev/null
    chmod 0755 "$MODDIR/real/toybox" 2>/dev/null
  fi
fi
[ -x "$MODDIR/real/toybox" ] || ui_print "! 未能备份 toybox，首次开机将由服务脚本自行补齐"

set_perm_recursive "$MODDIR" 0 0 0755 0644
set_perm "$MODDIR/service.sh" 0 0 0755
set_perm "$MODDIR/post-fs-data.sh" 0 0 0755
set_perm "$MODDIR/customize.sh" 0 0 0755
set_perm "$MODDIR/sepolicy.rule" 0 0 0644
set_perm "$MODDIR/guard.sh" 0 0 0755
[ -f "$MODDIR/real/toybox" ] && set_perm "$MODDIR/real/toybox" 0 0 0755
for W in "$MODDIR"/system/bin/*; do set_perm "$W" 0 0 0755; done
chmod 0755 "$MODDIR"/service.sh "$MODDIR"/post-fs-data.sh "$MODDIR"/guard.sh "$MODDIR"/real/toybox "$MODDIR"/system/bin/* 2>/dev/null
ui_print "- 安装完成，重启后生效"
