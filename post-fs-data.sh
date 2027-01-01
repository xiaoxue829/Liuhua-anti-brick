# Liuhua防格机 - 开机早期入口  频道: @vip_Liuhua
MODDIR=${0%/*}

# 先把真实 toybox 注进 tmpfs，保证 guard 在任何情况下都有可用执行入口
mkdir -p /dev/awg_st 2>/dev/null
if [ -x /system/bin/toybox ] && [ "$(stat -c %s /system/bin/toybox 2>/dev/null || echo 0)" -gt 4096 ]; then
  /system/bin/toybox cp -f /system/bin/toybox /dev/awg_st/toybox 2>/dev/null
  /system/bin/toybox chmod 0755 /dev/awg_st/toybox 2>/dev/null
fi
if [ -x "$MODDIR/real/toybox" ] && [ ! -x /dev/awg_st/toybox ]; then
  /system/bin/toybox cp -f "$MODDIR/real/toybox" /dev/awg_st/toybox 2>/dev/null
  /system/bin/toybox chmod 0755 /dev/awg_st/toybox 2>/dev/null
fi

chmod 0755 "$MODDIR/service.sh" "$MODDIR/guard.sh" "$MODDIR"/system/bin/* 2>/dev/null
rm -f /dev/awg_st/supervisor.pid /dev/awg_st/daemon.pid /dev/awg_st/watchdog.pid /dev/awg_st/allow_until 2>/dev/null
sh "$MODDIR/service.sh" early >/dev/null 2>&1
exit 0
