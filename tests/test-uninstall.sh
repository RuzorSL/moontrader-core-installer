#!/usr/bin/env bash
set -Eeuo pipefail

script="$(realpath "$(dirname "$0")/../uninstall.sh")"
run_home="$(getent passwd "$(id -un)" | cut -d: -f6)"
work="$(mktemp -d -- "$run_home/mt-purge-test.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
export RUN_USER
RUN_USER="$(id -un)"
export SERVICE_NAME=mt-purge-test SERVICE_LOG="$work/service.log"
export UNIT_DIR="" LOAD_STATE=loaded
mkdir -p "$work/bin" "$work/package/lib" "$work/outside"
export FOREIGN_HOME="$work/foreign"
mkdir -p "$FOREIGN_HOME"
cat > "$work/bin/getent" <<'SH'
#!/bin/sh
/usr/bin/getent "$@" || exit 1
if [ "$*" = passwd ]; then printf 'fixture:x:10001:10001::%s:/bin/sh\n' "$FOREIGN_HOME"; fi
SH
cat > "$work/bin/systemctl" <<'SH'
#!/bin/sh
case "$1:$2" in
  show:--property=LoadState) echo "$LOAD_STATE";;
  show:--property=WorkingDirectory) echo "$UNIT_DIR";;
  list-unit-files:*) exit 0;;
  stop:*) echo "$*" >> "$SERVICE_LOG"
          if [ -n "${SWAP_WITH:-}" ]; then
              mv -- "$UNIT_DIR" "$UNIT_DIR.moved"
              ln -s -- "$SWAP_WITH" "$UNIT_DIR"
          fi;;
  *) echo "$*" >> "$SERVICE_LOG";;
esac
SH
printf '#!/bin/sh\nexit 1\n' > "$work/bin/tmux"
cat > "$work/bin/sudo" <<'SH'
#!/bin/sh
case "$1" in
  systemctl) exec "$@";;
  rm) test "$*" = 'rm -f /etc/systemd/system/mt-purge-test.service';;
  *) exit 1;;
esac
SH
chmod +x "$work/bin/"*
[[ $EUID != 0 ]] || { echo "Run this test as a non-root user." >&2; exit 1; }
export PATH="$work/bin:$PATH"
printf 'fixture core\n' > "$work/package/MTCore"
printf 'fixture assembly\n' > "$work/package/MTCore.dll"
chmod +x "$work/package/MTCore"
printf 'library\n' > "$work/package/lib/library"
printf 'original\n' > "$work/package/config"
ln -s library "$work/package/lib/alias"
tar -cJf "$work/release.tar.xz" -C "$work/package" .
purge() { bash "$script" --purge-files --archive "$work/release.tar.xz" "$@"; }
reject() {
  local reason="$1"
  shift
  : > "$SERVICE_LOG"
  if purge "$@" > "$work/refusal" 2>&1; then echo "Unexpected success: $*" >&2; exit 1; fi
  grep -F -- "$reason" "$work/refusal" || { cat "$work/refusal" >&2; exit 1; }
  [[ ! -s "$SERVICE_LOG" ]]
}

# Each rejected request must leave both the service and the fixture intact.
dedicated="$work/MoonTrader"
cp -a -- "$work/package" "$dedicated"
UNIT_DIR="$dedicated"
ln -s "$work" "$work/outside/ancestor"
ln -s "$dedicated" "$work/linked"
for invalid in / // /etc /tmp; do reject top-level --dir "$invalid"; done
for invalid in /etc/systemd /usr/lib /var/lib; do reject Protected --dir "$invalid"; done
reject 'home directory' --dir "$run_home/."
reject 'home directory'
reject 'home directory' --dir "$FOREIGN_HOME"
reject 'home directory or its ancestor' --dir "$work"
reject traversal --dir "$work/../"
reject 'must exist' --dir "$work/missing"
reject 'must be absolute' --dir relative
reject symlinks --dir "$work/linked/"
reject symlinks --dir "$work/outside/ancestor/MoonTrader"
MOONTRADER_DIR="$work/linked" reject symlinks
[[ -x "$dedicated/MTCore" ]]
cp -a -- "$work/package" "$work/other"
reject WorkingDirectory --dir "$work/other"
UNIT_DIR="$work/other"
printf 'another release\n' > "$work/other/MTCore"
reject 'differs from the reference' --dir "$work/other"
cp -- "$work/package/MTCore" "$work/other/MTCore"
printf 'old assembly\n' > "$work/other/MTCore.dll"
reject 'MTCore.dll differs' --dir "$work/other"
[[ -f "$work/other/lib/library" ]]

# Service-only uninstall remains usable for old installations with no inventory.
bash "$script" --dir "$dedicated"
[[ -x "$dedicated/MTCore" ]]
UNIT_DIR="$dedicated"
if SWAP_WITH="$work/other" purge --dir "$dedicated"; then exit 1; fi
[[ -x "$dedicated.moved/MTCore" && -x "$work/other/MTCore" ]]
unlink "$dedicated"
mv -- "$dedicated.moved" "$dedicated"
purge --dir "$dedicated/./"
[[ ! -e "$dedicated" ]]

# Purging after service removal also works. Changed and foreign entries survive.
LOAD_STATE=not-found
cp -a -- "$work/package" "$dedicated"
printf 'keep log\n' > "$dedicated/trading.log"
printf 'custom\n' > "$dedicated/config"
printf 'keep\n' > "$work/outside/library"
mv -- "$dedicated/lib" "$work/original-lib"
ln -s "$work/outside" "$dedicated/lib"
MOONTRADER_DIR="$dedicated" purge
[[ ! -e "$dedicated/MTCore" && -L "$dedicated/lib" ]]
[[ "$(cat "$dedicated/config")" == custom && "$(cat "$dedicated/trading.log")" == 'keep log' ]]
[[ "$(cat "$work/outside/library")" == keep ]]
echo "Uninstall tests passed."
