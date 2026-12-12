#!/system/bin/sh
# The bundled telephony-common.jar is from P6 Pro firmware 4.1.1 only. After a system update,
# stop mounting it before Magisk mounts module files; service.sh then uses the new firmware's
# own switches if it has them.
MODDIR=${0%/*}
if [ -d "$MODDIR/system" ] && [ "$(getprop ro.build.display.id)" != "$(cat "$MODDIR/jar.firmware" 2>/dev/null)" ]; then
    mv "$MODDIR/system" "$MODDIR/system.off"
    sed -i "s|^description=.*|description=[System updated: the 4.1.1 telephony-common.jar is no longer mounted] Enables calls and SMS on Boox P6 Pro.|" "$MODDIR/module.prop"
fi
