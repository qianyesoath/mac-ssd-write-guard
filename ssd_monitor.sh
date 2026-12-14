#!/bin/bash
set -euo pipefail
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH LC_ALL=C
umask 077
prod="$HOME/Library/Application Support/Mac SSD Write Guard"
disk0() {
  /usr/sbin/ioreg -r -c IOBlockStorageDriver -d 3 -l | /usr/bin/awk '
    /<class IOBlockStorageDriver, id 0x[[:xdigit:]]+/ {
      id=$0; sub(/^.*<class IOBlockStorageDriver, id /,"",id); sub(/,.*/,"",id); w=""
    }
    id!="" && match($0,/"Bytes \(Write\)"=[0-9]+/) {
      v=substr($0,RSTART,RLENGTH); sub(/^[^=]+=/,"",v); if(w=="")w=v
    }
    /"BSD Name" = "disk0"$/ && w!="" {n++; d=id; bytes=w}
    END{if(n!=1)exit 1; print d,bytes}'
}
clock_sample() {
  # Darwin's CLOCK_MONOTONIC spans system sleep; paired with wall time to flag clock jumps and boots.
  /usr/bin/perl -MTime::HiRes=clock_gettime,CLOCK_MONOTONIC,time -e \
    'my $u=clock_gettime(CLOCK_MONOTONIC); my $t=time(); printf "%d %d\n", $t,$u;'
}
native_alert() {
  /usr/bin/osascript -e 'on run argv' \
    -e 'display dialog (item 1 of argv) with title "SSD 写入量提醒" buttons {"知道了"} default button 1 with icon caution giving up after 25' \
    -e 'end run' -- "$1" >/dev/null
}
smart() {
  local p output rc=0
  for p in /opt/homebrew/bin/smartctl /usr/local/bin/smartctl /usr/local/sbin/smartctl /opt/homebrew/sbin/smartctl /usr/sbin/smartctl; do
    if [[ -x "$p" ]]; then
      output=$("$p" -a /dev/disk0 2>&1) || rc=$?
      printf '%s\n' "$output" | /usr/bin/grep -Ei 'Data Units Written|Percentage Used|Available Spare|Media and Data Integrity Errors' || true
      printf 'smartctl_exit=%d\n' "$rc"
      return "$rc"
    fi
  done
  printf 'smartctl 未安装；整盘写入监控不依赖它，SSD 寿命数据尚不能读。\n' >&2
  return 3
}
mode="${1:---monitor}"
case "$mode" in
  --smart) smart; exit ;;
  --test)
    [[ $# -eq 1 ]] || exit 2
    native_alert "这是一次测试，未检测到 SSD 异常。真正告警时，请打开「活动监视器 → 磁盘」，查看已写入字节涨得最快的进程。"
    exit ;;
  --snapshot)
    [[ $# -eq 1 ]] || exit 2
    read -r now up < <(clock_sample)
    read -r driver w < <(disk0)
    printf '%s %s %s %s\n' "$now" "$up" "$driver" "$w"
    exit ;;
  --monitor)
    [[ $# -le 1 ]] || exit 2
    root="$prod"; fixture=0 ;;
  --fixture)
    [[ $# -eq 6 && "$2" == /tmp/* && "$2" != /tmp/*/../* && "$2" != */.. ]] || exit 2
    root="$2"; now="$3"; up="$4"; driver="$5"; w="$6"; fixture=1 ;;
  *) printf 'usage: %s [--monitor|--snapshot|--smart|--test]\n' "$0" >&2; exit 2 ;;
esac
[[ ! -L "$root" ]] || exit 2
/bin/mkdir -p "$root"
[[ -d "$root" && -O "$root" ]] || exit 2
# launchd will not overlap the same job; manual runs should not overlap it.
/bin/mkdir "$root/.lock" 2>/dev/null || exit 4
tmp=""
trap 'if [[ -n "$tmp" ]]; then /bin/rm -f -- "$tmp"; fi; /bin/rmdir "$root/.lock"' EXIT
hist="$root/samples.tsv"; log="$root/monitor.log"; stamp="$root/last-probe"
for f in "$hist" "$log" "$stamp"; do
  [[ ! -L "$f" && ( ! -e "$f" || -f "$f" ) ]] || exit 2
done
log_event() {
  # The only rotated file belongs to this monitor.
  if [[ -s "$log" ]] && [[ $(/usr/bin/stat -f '%z' "$log") -gt 32768 ]]; then
    tmp=$(/usr/bin/mktemp "$root/.event.XXXXXXXX")
    /usr/bin/tail -n 90 "$log" >"$tmp"
    /bin/mv -f -- "$tmp" "$log"; tmp=""
  fi
  printf '%s\n' "$1" >>"$log"
}
if [[ "$fixture" == 0 ]]; then
  row=$(clock_sample && disk0) || {
    now=$(/bin/date +%s); day=$(/bin/date -r "$now" '+%F')
    if ! /usr/bin/grep -Fq " day=$day event=probe_unavailable " "$log" 2>/dev/null; then
      log_event "ts=$now day=$day event=probe_unavailable reason=counter_or_clock"
    fi
    exit 3
  }
  read -r now up <<< "$(/usr/bin/sed -n '1p' <<< "$row")"
  read -r driver w <<< "$(/usr/bin/sed -n '2p' <<< "$row")"
fi
[[ "$now" =~ ^[1-9][0-9]{0,11}$ && "$up" =~ ^(0|[1-9][0-9]{0,11})$ && "$driver" =~ ^0x[0-9a-fA-F]+$ && "$w" =~ ^(0|[1-9][0-9]{0,17})$ && "$up" -le "$now" ]] || exit 3
day=$(/bin/date -r "$now" '+%F')
old_t=0; old_u=0; old_d=""; old_w=0
if [[ -s "$hist" ]]; then
  read -r old_t old_u old_d old_w < <(/usr/bin/tail -n 1 "$hist") || exit 3
  [[ "$old_t" =~ ^[1-9][0-9]{0,11}$ && "$old_u" =~ ^(0|[1-9][0-9]{0,11})$ && "$old_d" =~ ^0x[0-9a-fA-F]+$ && "$old_w" =~ ^(0|[1-9][0-9]{0,17})$ ]] || exit 3
fi
if [[ "$now" -eq "$old_t" && "$up" -eq "$old_u" && "$driver" == "$old_d" && "$w" -eq "$old_w" ]]; then exit 0; fi
drift=$((now - up - (old_t-old_u)))
if [[ "$old_t" -eq 0 || "$now" -le "$old_t" || "$up" -lt "$old_u" || "$driver" != "$old_d" || "$w" -lt "$old_w" || "$drift" -lt -3 || "$drift" -gt 3 ]]; then
  if [[ "$old_t" -gt 0 ]]; then
    log_event "ts=$now day=$day event=new_baseline reason=boot_device_or_clock_changed"
  else
    log_event "ts=$now day=$day event=first_baseline"
  fi
  : > "$hist"
fi
window() {
  [[ -s "$hist" ]] || return 0
  /usr/bin/awk -v now="$now" -v up="$up" -v d="$driver" -v w="$w" -v span="$1" '
    BEGIN {best=121}
    NF==4 && $3==d && $4<=w && $1<now && $2<=up {
      age=now-$1; md=age-(up-$2); gap=age-span;
      if(gap<0)gap=-gap;
      if(gap<=120 && gap<best && md>=-3 && md<=3) {best=gap;delta=w-$4;elapsed=age}
    }
    END {if(best<=120) printf "%.0f %d\n",delta,elapsed}
  ' "$hist"
}
one=$(window 3600); daily=$(window 86400)
tmp=$(/usr/bin/mktemp "$root/.sample.XXXXXXXX")
if [[ -s "$hist" ]]; then
  /usr/bin/awk -v min="$((now-93600))" 'NF==4 && $1>=min' "$hist" | /usr/bin/tail -n 119 > "$tmp"
fi
printf '%s %s %s %s\n' "$now" "$up" "$driver" "$w" >>"$tmp"
/bin/mv -f -- "$tmp" "$hist"; tmp=""
if [[ -n "$daily" ]]; then
  read -r amount seconds <<< "$daily"
  if ! /usr/bin/grep -Fq " day=$day event=daily " "$log" 2>/dev/null; then
    log_event "ts=$now day=$day event=daily window_seconds=$seconds bytes=$amount"
  fi
elif ! /usr/bin/grep -Fq " day=$day event=daily_pending " "$log" 2>/dev/null; then
  log_event "ts=$now day=$day event=daily_pending reason=no_comparable_24h_window"
fi
alerts=""
keys=""
consider() {
  local data="$1" threshold="$2" key="$3" cool="$4" amount seconds last
  [[ -n "$data" ]] || return 0
  read -r amount seconds <<< "$data"
  [[ "$amount" -gt "$threshold" ]] || return 0
  last=$(/usr/bin/awk -v k="kind=$key" '$0~/event=alarm_sent/ && $4==k {t=$1;sub(/^ts=/,"",t);last=t} END{print last+0}' "$log")
  [[ "$last" -eq 0 || "$now" -lt "$last" || $((now-last)) -ge "$cool" ]] || return 0
  alerts="${alerts}$((seconds/60)) 分钟内整盘写入约 $((amount/1000000000)) GB。
"
  keys="$keys $key"
}
consider "$one" 100000000000 hourly 21600
consider "$daily" 500000000000 daily 86400
if [[ -n "$alerts" ]]; then
  alerts="${alerts}这是调查线，不代表硬盘故障。请打开「活动监视器 → 磁盘」，比较一分钟内各进程的已写入字节。监控不会停止任何软件。"
  delivered=0
  if [[ "$fixture" == 1 ]]; then printf 'WOULD_ALERT %s\n' "$alerts"; delivered=1
  elif native_alert "$alerts"; then delivered=1
  fi
  for key in $keys; do
    if [[ "$delivered" == 1 ]]; then log_event "ts=$now day=$day event=alarm_sent kind=$key"
    elif ! /usr/bin/grep -Fq " day=$day event=popup_failed kind=$key" "$log" 2>/dev/null; then
      log_event "ts=$now day=$day event=popup_failed kind=$key"
    fi
  done
fi
