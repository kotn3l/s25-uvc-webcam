#!/system/bin/sh
# usb_irq.sh on|off
# The USB controller (dwc3) interrupt is pinned to CPU 0, which is busy with the
# camera, the JPEG encoder and the UI. Isochronous slots are 125 us apart, so a
# late interrupt loses part of a frame and the PC drops it. "on" moves the
# interrupt to a quieter core and keeps that core out of deep idle (wake-up
# latency 222 us). Its handler thread also runs at normal priority and waits
# behind the camera service, so it is made real-time like the UVC thread.
# "off" restores all three.
CPU=3
SAVE=/dev/.deviceaswebcam_irq

IRQ=$(grep -m1 -E '[[:space:]]dwc3$' /proc/interrupts | cut -d: -f1 | tr -d ' ')
[ -n "$IRQ" ] || { echo "! dwc3 interrupt not found"; exit 0; }

irq_thread() {
    for p in /proc/[0-9]*; do
        [ "$(cat $p/comm 2>/dev/null)" = "irq/$IRQ-dwc3" ] && { echo ${p#/proc/}; return; }
    done
}

case "$1" in
    on)
        [ -e "$SAVE" ] || cat /proc/irq/$IRQ/smp_affinity_list > "$SAVE"
        echo $CPU > /proc/irq/$IRQ/smp_affinity_list
        for s in /sys/devices/system/cpu/cpu$CPU/cpuidle/state*; do
            [ "${s##*state}" = 0 ] || echo 1 > $s/disable
        done
        T=$(irq_thread)
        [ -n "$T" ] && /system/bin/chrt -f -p $T 50
        echo "- USB interrupt $IRQ moved to CPU $CPU"
        ;;
    off)
        [ -e "$SAVE" ] && cat "$SAVE" > /proc/irq/$IRQ/smp_affinity_list && rm -f "$SAVE"
        for s in /sys/devices/system/cpu/cpu$CPU/cpuidle/state*; do
            echo 0 > $s/disable
        done
        T=$(irq_thread)
        [ -n "$T" ] && /system/bin/chrt -o -p $T 0
        ;;
esac
