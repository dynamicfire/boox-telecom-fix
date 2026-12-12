#!/system/bin/sh
MODDIR=${0%/*}
LOGFILE=/data/local/tmp/telecom-fix.log
JAR=/system/framework/telephony-common.jar
log() { echo "$(date): $*" >> $LOGFILE; }
echo "$(date): Boox telecom+sms fix v1.4 starting ($(getprop ro.build.display.id))" > $LOGFILE

# Wait for the telecom and SMS services
WAITED=0
while [ $WAITED -lt 120 ]; do
    if service check telecom 2>/dev/null | grep -q "not found" || service check isms 2>/dev/null | grep -q "not found"; then
        sleep 2
        WAITED=$((WAITED + 2))
    else
        break
    fi
done
log "telecom/isms ready after ${WAITED}s"

helper() { CLASSPATH=$MODDIR/booxtel.dex app_process /system/bin BooxTelephony "$@" 2>&1; }

if unzip -p $JAR 'classes*.dex' | grep -q onyx_telephony_sms_enabled; then
    # Firmware 4.3+: Boox keeps both switches in Settings.Global and reads them at boot,
    # and exposes both on binder. Turn them on; nothing in /system is replaced.
    settings put global onyx_telephony_calling_enabled 1
    settings put global onyx_telephony_sms_enabled 1
    log "settings calling=$(settings get global onyx_telephony_calling_enabled) sms=$(settings get global onyx_telephony_sms_enabled)"
    log "$(helper calling sms)"
else
    # Firmware 4.1.1: outgoing calls via binder; SMS via the replaced telephony-common.jar
    log "$(helper calling)"
    if [ -d "$MODDIR/system" ]; then log "SMS: telephony-common.jar replaced by this module"; else log "SMS: not enabled (unsupported firmware)"; fi
fi

# Incoming calls: Boox drops them while the default dialer is its own org.codeaurora.dialer.
# Any other default dialer passes the check (the package does not have to be installed).
# Leave a dialer the user picked alone.
DIALER=$(telecom get-default-dialer 2>/dev/null)
case "$DIALER" in
    ""|null|org.codeaurora.dialer)
        log "default dialer was '$DIALER': $(telecom set-default-dialer com.google.android.dialer 2>&1)" ;;
    *)
        log "default dialer is $DIALER: left as is" ;;
esac
log "Fix complete"
