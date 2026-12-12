# Magisk module installer hook (sourced by Magisk's installer).
# Picks how to enable SMS for this firmware:
#  - firmware with Boox's own switches (4.3+): nothing in /system is replaced
#  - P6 Pro firmware 4.1.1 (the build the bundled jar comes from): replace telephony-common.jar
#  - anything else: refuse to install, so a jar from another build is never mounted

JAR=/system/framework/telephony-common.jar
JAR_FIRMWARE=2025-12-27_10-26_4.1.1-rel_1227_da97faa71
BB=/data/adb/magisk/busybox
MODEL=$(getprop ro.product.model)
FIRMWARE=$(getprop ro.build.display.id)

ui_print "=========================================="
ui_print "  Boox P6 Pro Telecom Fix v1.4"
ui_print "=========================================="
ui_print "  Model:    $MODEL"
ui_print "  Firmware: $FIRMWARE"

# Read the stock jar, from a private mount namespace if a module (e.g. v1.3) replaces it.
STOCK=$TMPDIR/telephony-common.jar
if grep -q " $JAR " /proc/self/mountinfo; then
    $BB unshare -m --propagation private sh -c \
        "while grep -q ' $JAR ' /proc/self/mountinfo; do umount -l $JAR || exit 1; done; cp $JAR $STOCK" \
        || abort "! Could not read the original telephony-common.jar"
else
    cp "$JAR" "$STOCK" || abort "! Could not read $JAR"
fi

if unzip -p "$STOCK" 'classes*.dex' | grep -q onyx_telephony_sms_enabled; then
    ui_print "- This firmware has Boox's own calling/SMS switches."
    ui_print "  No system file will be replaced."
    rm -rf "$MODPATH/system"
elif [ "$MODEL" = "P6ProC" ] && [ "$FIRMWARE" = "$JAR_FIRMWARE" ]; then
    ui_print "- Firmware 4.1.1: telephony-common.jar will be replaced (SMS patch)."
    echo "$JAR_FIRMWARE" > "$MODPATH/jar.firmware"
else
    rm -f "$STOCK"
    abort "! Unsupported model or firmware. Nothing was installed. Please open an issue with your model and firmware."
fi
rm -f "$STOCK"

ui_print "- Done. Reboot to apply."
ui_print "=========================================="
