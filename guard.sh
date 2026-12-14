#!/bin/bash
set -euo pipefail
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH LC_ALL=C
umask 077
info() { printf '%s\n' "$*"; }
error() { printf 'Mac SSD Write Guard: %s\n' "$*" >&2; exit 1; }
[[ "$(/usr/bin/uname -s)" == Darwin && "$(/usr/bin/uname -m)" == arm64 ]] || error 'Apple Silicon macOS only.'
uid=$(/usr/bin/id -u)
[[ "$uid" -ne 0 && -n "${HOME:-}" && "$HOME" == /* ]] || error 'Use your normal macOS user, not sudo.'
src=$(cd -- "$(dirname -- "$0")" && pwd -P)
label=local.mac-ssd-write-guard
support="$HOME/Library/Application Support"
agents="$HOME/Library/LaunchAgents"
target="$support/Mac SSD Write Guard"
own="$target/.owned-by-mac-ssd-write-guard"
script="$target/ssd_monitor.sh"
plist="$agents/$label.plist"
scope="gui/$uid"
service="$scope/$label"
assert_owned() {
  [[ -d "$target" && -O "$target" && ! -L "$target" && -f "$own" && -O "$own" && ! -L "$own" ]] &&
  [[ $(/bin/cat "$own") == "$label:1" ]]
}
check_regular() {
  local item="$1"
  [[ ! -L "$item" ]] || error 'Unexpected symbolic link; no files changed.'
  [[ ! -e "$item" || ( -f "$item" && -O "$item" ) ]] || error 'Unexpected file ownership/type; no files changed.'
}
gui() { /bin/launchctl print "$scope" >/dev/null 2>&1 || error 'A logged-in graphical session is required. Run this in Terminal on the Mac while signed in.'; }
help() { info 'Usage: ./guard.sh [install [--dry-run]|status|test|uninstall [--purge-report-data]]'; }
mode="${1:-status}"
case "$mode" in
install)
  [[ $# -le 2 ]] || { help; exit 2; }
  if [[ "${2:-}" == --dry-run ]]; then
    /bin/bash -n "$src/ssd_monitor.sh"
    /usr/bin/plutil -lint "$src/$label.plist"
    info 'Would create one login agent and two utility files in your account. No changes made.'
    exit
  fi
  [[ $# -eq 1 ]] || { help; exit 2; }
  /bin/bash -n "$src/ssd_monitor.sh"
  /usr/bin/plutil -lint "$src/$label.plist" >/dev/null
  gui
  [[ ! -L "$support" && ! -L "$agents" && ! -L "$target" ]] || error 'Unexpected symbolic link; install refused.'
  if [[ -e "$target" ]]; then assert_owned || error 'Existing directory is not marked as owned by this monitor; not touched.'; fi
  check_regular "$script"; check_regular "$plist"
  [[ ! -e "$script" && ! -e "$plist" ]] || error 'Already installed or path in use; nothing overwritten.'
  if /bin/launchctl print "$service" >/dev/null 2>&1; then error 'Launch label already loaded; nothing overwritten.'; fi
  /bin/mkdir -p "$support" "$agents"
  fresh=0; made_script=0; made_plist=0; tmp=""
  rollback() {
    local st=$?
    if [[ "$st" -ne 0 ]]; then
      # Stop only our entry, if bootstrapping actually registered it.
      if [[ "$made_plist" -eq 1 ]] && /bin/launchctl print "$service" >/dev/null 2>&1; then
        /bin/launchctl bootout "$service" || { info 'Could not undo agent registration; files kept for safe diagnosis.' >&2; return; }
      fi
      [[ "$made_plist" -ne 1 ]] || /bin/rm -f -- "$plist"
      [[ "$made_script" -ne 1 ]] || /bin/rm -f -- "$script"
      if [[ "$fresh" -eq 1 && ! -e "$target/samples.tsv" && ! -e "$target/monitor.log" ]]; then
        /bin/rm -f -- "$own"
        /bin/rmdir -- "$target" 2>/dev/null || true
      fi
    fi
    [[ -z "$tmp" ]] || /bin/rm -f -- "$tmp"
  }
  trap rollback EXIT
  if [[ ! -e "$target" ]]; then
    /bin/mkdir "$target"; fresh=1
    printf '%s\n' "$label:1" > "$own"
  fi
  # noclobber keeps pre-existing files untouched.
  ( set -C; : > "$script" ); made_script=1
  /bin/cat "$src/ssd_monitor.sh" > "$script"; /bin/chmod 700 "$script"
  tmp=$(/usr/bin/mktemp "$agents/.ssd-guard.XXXXXXXX")
  /bin/cat "$src/$label.plist" > "$tmp"
  /usr/bin/plutil -replace ProgramArguments.0 -string "$script" "$tmp"
  /usr/bin/plutil -lint "$tmp" >/dev/null
  ( set -C; : > "$plist" ); made_plist=1
  /bin/cat "$tmp" > "$plist"
  /bin/launchctl bootstrap "$scope" "$plist"
  /bin/launchctl print "$service" >/dev/null
  info 'Registered the per-user monitor. Check status and run an explicit test dialog to verify desktop delivery.'
  ;;
status)
  [[ $# -le 1 ]] || { help; exit 2; }
  if ! assert_owned; then info 'No installation owned by this utility was found.'; exit; fi
  if /bin/launchctl print "$service" >/dev/null 2>&1; then info 'Login agent is registered.'; else info 'Agent could not be verified in this login session.'; fi
  if [[ -f "$target/monitor.log" && ! -L "$target/monitor.log" ]]; then /usr/bin/tail -n 10 "$target/monitor.log"; else info 'No recorded baseline yet.'; fi
  ;;
test)
  [[ $# -eq 1 ]] || { help; exit 2; }
  gui; assert_owned || error 'Install before using this command.'
  check_regular "$script"; [[ -x "$script" ]] || error 'Installed monitor script missing.'
  "$script" --test
  ;;
uninstall)
  [[ $# -le 2 && ( $# -eq 1 || "$2" == --purge-report-data ) ]] || { help; exit 2; }
  assert_owned || error 'No directory owned by this utility; no action taken.'
  [[ ! -L "$agents" ]] || error 'Unexpected LaunchAgents symlink.'
  check_regular "$script"; check_regular "$plist"
  check_regular "$target/samples.tsv"; check_regular "$target/monitor.log"
  gui
  if /bin/launchctl print "$service" >/dev/null 2>&1; then /bin/launchctl bootout "$service"; fi
  if /bin/launchctl print "$service" >/dev/null 2>&1; then error 'Monitor is still registered; files kept.'; fi
  /bin/rm -f -- "$plist" "$script"
  if [[ "${2:-}" == --purge-report-data ]]; then
    /bin/rm -f -- "$target/samples.tsv" "$target/monitor.log" "$own"
    /bin/rmdir -- "$target" 2>/dev/null || info 'Directory retained because other or temporary files remain; no recursive deletion.'
  else
    info 'Monitor uninstalled. Its own small report files are retained.'
  fi
  ;;
-h|--help) help ;;
*) help; exit 2 ;;
esac
