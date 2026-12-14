#!/bin/bash
set -euo pipefail
cd -- "$(dirname "$0")/.."
base=$(mktemp -d /tmp/ssd-monitor-fixtures.XXXXXXXX)
cleanup(){ /bin/rm -r -- "$base"; }
trap cleanup EXIT
t=1760000000
u=250000
d=0x100002
run(){ local n="$1" w="$2" a="$3" account="$4"; shift 4; ./ssd_monitor.sh --fixture "$base/$account" "$((t+n))" "$((u+n+a))" "$d" "$w"; }
check(){ if ! eval "$1"; then printf 'FAIL %s\n' "$2"; exit 1; fi; printf 'PASS %s\n' "$2"; }
out=$(run 0 20000 0 exact)
out=$(run 3600 100000020000 0 exact)
check '[[ -z "$out" ]]' exact_hourly_threshold_does_not_alert
out=$(run 0 20000 0 burst)
out=$(run 3600 100000020001 0 burst)
check '[[ "$out" == *WOULD_ALERT* ]]' just_over_hour_threshold_alerts
out=$(run 3610 120000020001 0 burst)
check '[[ -z "$out" ]]' cool_down_prevents_repeat
out=$(run 0 900000 0 reset)
out=$(run 3600 500000 0 reset)
check '[[ -z "$out" ]] && grep -q "event=new_baseline" "$base/reset/monitor.log"' counter_reset_not_counted
out=$(run 0 900000 0 reboot)
out=$(run 3600 120000020001 -250000 reboot)
check '[[ -z "$out" ]] && grep -q "event=new_baseline" "$base/reboot/monitor.log"' different_boot_not_counted
out=$(run 0 900000 0 sleepgap)
out=$(run 5400 120000020001 0 sleepgap)
check '[[ -z "$out" ]]' no_fake_hourly_after_long_gap
out=$(run 0 0 0 daily)
out=$(run 86400 500000000001 0 daily)
check '[[ "$out" == *WOULD_ALERT* ]] && grep -q "window_seconds=86400 bytes=500000000001" "$base/daily/monitor.log"' rolling_day_alert_and_log
out=$(run 0 0 0 mismatch)
d=0x4098
out=$(run 3600 120000000000 0 mismatch)
check '[[ -z "$out" ]] && grep -q "event=new_baseline" "$base/mismatch/monitor.log"' driver_change_not_counted
out=$(run 0 0 0 timeshift)
out=$(run 3600 120000000000 4 timeshift)
check '[[ -z "$out" ]] && grep -q "event=new_baseline" "$base/timeshift/monitor.log"' wall_clock_jump_fails_closed

d=0x100002
out=$(run 0 0 0 dailyexact)
out=$(run 86400 500000000000 0 dailyexact)
check '[[ -z "$out" ]]' exact_daily_threshold_does_not_alert
out=$(run 0 0 0 samesample)
out=$(run 0 0 0 samesample)
check '[[ -z "$out" && $(wc -l < "$base/samesample/samples.tsv") -eq 1 ]]' duplicate_sample_not_logged
out=$(run 0 0 0 bounded)
awk -v s="$t" -v u="$u" 'BEGIN{for(i=0;i<500;i++)print s+i,u+i,"0x100002",i}' > "$base/bounded/samples.tsv"
out=$(run 501 999 0 bounded)
check '[[ $(wc -l < "$base/bounded/samples.tsv") -eq 120 ]]' bounds_sample_history
ln -s "$base/bounded" "$base/link-out"
if ./ssd_monitor.sh --fixture "$base/link-out" "$t" "$u" "$d" 100 >/dev/null 2>&1; then echo 'FAIL symlink_directory_refused'; exit 1; fi
echo 'PASS symlink_directory_refused'
