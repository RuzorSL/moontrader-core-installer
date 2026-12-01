#!/usr/bin/env bash
# Uninstall helper for moontrader-core-installer.

set -Eeuo pipefail

SERVICE_NAME="${SERVICE_NAME:-moontrader-core}"
TMUX_SESSION="${TMUX_SESSION:-mt}"
RUN_USER="${RUN_USER:-}"
INSTALL_DIR="${MOONTRADER_DIR:-}"
RUN_HOME=""
PURGE_FILES=0
REFERENCE_ARCHIVE=""
PURGE_TMP=""
PURGE_UNIT_STATE=""

log() {
  printf '\n[%s] %s\n' "$(date +'%H:%M:%S')" "$*"
}

die() {
  printf '\nError: %s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<'USAGE'
MoonTrader Core uninstall helper.

Normal usage:
  bash uninstall.sh

Options:
  --dir /path/to/directory      Install directory. Default: user's home directory
  --user ubuntu                 User that runs MTCore. Default: current user
  --session mt                  tmux session name. Default: mt
  --service moontrader-core     systemd service name. Default: moontrader-core
  --purge-files                 Remove matching release files from a dedicated install directory
  --archive /path/to/release    Use a trusted local release archive for purge (default: MoonTrader CDN)
  -h, --help                    Show this help
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dir)
      [[ $# -ge 2 ]] || die "Missing path after --dir."
      INSTALL_DIR="$2"
      shift 2
      ;;
    --user)
      [[ $# -ge 2 ]] || die "Missing user after --user."
      RUN_USER="$2"
      shift 2
      ;;
    --session)
      [[ $# -ge 2 ]] || die "Missing tmux session name after --session."
      TMUX_SESSION="$2"
      shift 2
      ;;
    --service)
      [[ $# -ge 2 ]] || die "Missing systemd service name after --service."
      SERVICE_NAME="$2"
      shift 2
      ;;
    --purge-files)
      PURGE_FILES=1
      shift
      ;;
    --archive)
      [[ $# -ge 2 && -n "$2" ]] || die "Missing archive after --archive."
      REFERENCE_ARCHIVE="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "Unknown option: $1"
      ;;
  esac
done

as_root() {
  if [[ $EUID -eq 0 ]]; then
    "$@"
  else
    sudo "$@"
  fi
}

as_run_user() {
  local current_uid target_uid
  current_uid="$(id -u)"
  target_uid="$(id -u "$RUN_USER")"

  if [[ "$current_uid" == "$target_uid" ]]; then
    "$@"
  elif [[ $EUID -eq 0 && -x /usr/sbin/runuser ]]; then
    runuser -u "$RUN_USER" -- "$@"
  else
    sudo -H -u "$RUN_USER" "$@"
  fi
}

resolve_user_and_paths() {
  if [[ -z "$RUN_USER" ]]; then
    if [[ -n "${SUDO_USER:-}" && "${SUDO_USER:-}" != "root" ]]; then
      RUN_USER="$SUDO_USER"
    else
      RUN_USER="$(id -un)"
    fi
  fi

  id "$RUN_USER" >/dev/null 2>&1 || die "User '$RUN_USER' was not found."

  RUN_HOME="$(getent passwd "$RUN_USER" | cut -d: -f6)"
  [[ -n "$RUN_HOME" ]] || die "Could not detect home directory for user '$RUN_USER'."

  if [[ -z "$INSTALL_DIR" ]]; then
    INSTALL_DIR="$RUN_HOME"
  fi

  [[ "$INSTALL_DIR" == /* ]] || die "Install path must be absolute: $INSTALL_DIR"
  [[ "$TMUX_SESSION" =~ ^[A-Za-z0-9_.-]+$ ]] || die "Invalid tmux session name."
  [[ "$SERVICE_NAME" =~ ^[A-Za-z0-9_.@-]+$ ]] || die "Invalid service name."
}

# Keep the shell in the validated directory through teardown. The file worker
# opens entries relative to that directory, even if its pathname is replaced.
enter_purge_directory() {
  local canonical lexical homes home_path runtime_home unit_dir
  [[ "$INSTALL_DIR" != *[[:cntrl:]]* ]] || die "Control character in purge path."
  [[ "/${INSTALL_DIR#/}/" != */../* ]] || die "Parent traversal in purge path."
  canonical="$(realpath -e -- "$INSTALL_DIR")" || die "Purge directory must exist."
  lexical="$(realpath -es -- "$INSTALL_DIR")" || die "Invalid purge path."
  [[ "$canonical" == "$lexical" && -d "$canonical" ]] || die "Purge path must be a directory without symlinks."
  [[ "$canonical" == /*/* ]] || die "Refusing a top-level directory."
  case "$canonical/" in
    /bin/*|/boot/*|/dev/*|/etc/*|/lib/*|/lib32/*|/lib64/*|/libx32/*|/proc/*|/run/*|/sbin/*|/sys/*|/tmp/*|/usr/*|/var/*|/snap/*|*/.*/*)
      die "Protected purge path: $canonical" ;;
  esac
  runtime_home="$(realpath -e -- "$RUN_HOME")" || die "Cannot resolve runtime user's home."
  homes="$(getent passwd | cut -d: -f6)" || die "Cannot enumerate home directories."
  # NSS enumeration can omit individually resolvable accounts.
  while IFS= read -r home_path; do
    [[ "$home_path" == /* ]] || continue
    home_path="$(realpath -m -- "$home_path")" || die "Invalid account home."
    [[ "$home_path/" != "$canonical/"* ]] || die "Refusing a home directory or its ancestor."
    if [[ "$home_path" != / && "$home_path" != "$runtime_home" && "$canonical/" == "$home_path/"* ]]; then
      die "Refusing a directory inside another account's home."
    fi
  done <<< "$runtime_home
$homes"

  PURGE_UNIT_STATE="$(systemctl show --property=LoadState --value "${SERVICE_NAME}.service")" || {
    [[ "$PURGE_UNIT_STATE" == not-found ]] || die "Cannot inspect service state."
  }
  if [[ "$PURGE_UNIT_STATE" != not-found ]]; then
    unit_dir="$(systemctl show --property=WorkingDirectory --value "${SERVICE_NAME}.service")" || die "Cannot inspect service directory."
    [[ -n "$unit_dir" ]] || die "Service has no WorkingDirectory."
    [[ "$(realpath -e -- "$unit_dir")" == "$canonical" ]] || die "Directory differs from the service WorkingDirectory."
  fi
  cd -P -- "$canonical" || die "Cannot enter purge directory."
  [[ "$(pwd -P)" == "$canonical" && -f MTCore && -x MTCore && ! -L MTCore ]] || die "Expected an executable MTCore in the purge directory."
  if mountpoint -q -- .; then die "Refusing a mount point."; fi
  INSTALL_DIR="$canonical"
}

# The archive is only read. A legacy installation needs no installer marker.
purge_worker() {
  local -a interpreter=(python3 -I)
  if [[ "$1" == apply ]]; then interpreter=(as_run_user python3 -I); fi
  "${interpreter[@]}" -c '
import errno
import hashlib
import json
import os
from pathlib import PurePosixPath
import stat
import sys
import tarfile

mode, argument = sys.argv[1:]
directory = os.O_DIRECTORY | os.O_NOFOLLOW | os.O_RDONLY

def digest(stream):
    result = hashlib.sha256()
    for block in iter(lambda: stream.read(1024 * 1024), b""):
        result.update(block)
    return result.hexdigest()

def mount_id(fd):
    with open(f"/proc/self/fdinfo/{fd}", encoding="ascii") as info:
        return next(line for line in info if line.startswith("mnt_id:"))

def matches(fd, name, entry):
    kind, value = entry
    before = os.stat(name, dir_fd=fd, follow_symlinks=False)
    if kind == "link":
        return stat.S_ISLNK(before.st_mode) and os.readlink(name, dir_fd=fd) == value
    if kind != "file" or not stat.S_ISREG(before.st_mode):
        return False
    flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
    with os.fdopen(os.open(name, flags, dir_fd=fd), "rb") as stream:
        original = os.fstat(stream.fileno())
        if not os.path.samestat(before, original) or mount_id(stream.fileno()) != base_mount:
            return False
        if digest(stream) != value:
            return False
        current = os.stat(name, dir_fd=fd, follow_symlinks=False)
        return os.path.samestat(original, current) and original.st_ctime_ns == current.st_ctime_ns

def remove_member(path, entry):
    fd = os.dup(base)
    try:
        for part in path.parts[:-1]:
            child = os.open(part, directory, dir_fd=fd)
            os.close(fd)
            fd = child
            if mount_id(fd) != base_mount:
                return
        if entry[0] == "dir":
            os.rmdir(path.name, dir_fd=fd)  # Only succeeds for an empty directory.
        elif matches(fd, path.name, entry):
            os.unlink(path.name, dir_fd=fd)
    except OSError as exc:
        if exc.errno not in (errno.ENOENT, errno.ENOTDIR, errno.ELOOP, errno.EBUSY,
                             errno.ENOTEMPTY, errno.EEXIST):
            raise
    finally:
        os.close(fd)

base = os.open(".", directory)
base_mount = mount_id(base)
identity = [os.fstat(base).st_dev, os.fstat(base).st_ino]
if mode == "prepare":
    entries = {}
    with tarfile.open(argument, "r|xz") as archive:
        for member in archive:
            path = PurePosixPath(member.name)
            if path.is_absolute() or ".." in path.parts:
                sys.exit("Unsafe member path in release archive.")
            if not path.parts:
                continue
            if member.isfile():
                with archive.extractfile(member) as stream:
                    entry = ["file", digest(stream)]
            elif member.issym():
                entry = ["link", member.linkname]
            elif member.isdir():
                entry = ["dir", None]
            else:
                continue
            entries[str(path)] = entry
else:
    expected, entries = json.load(sys.stdin)
    if (identity != expected or os.path.realpath(argument) != argument
            or not os.path.samestat(os.fstat(base), os.stat(argument, follow_symlinks=False))):
        sys.exit("Install directory changed during service teardown.")

if entries.get("MTCore", [None])[0] != "file" or not matches(base, "MTCore", entries["MTCore"]):
    sys.exit("MTCore differs from the reference release. Supply its matching archive with --archive.")
# The native launcher can stay identical across releases of the managed core.
if ("MTCore.dll" in entries and os.path.lexists("MTCore.dll")
        and not matches(base, "MTCore.dll", entries["MTCore.dll"])):
    sys.exit("MTCore.dll differs from the reference release. Supply its matching archive with --archive.")
if mode == "prepare":
    json.dump([identity, entries], sys.stdout)
else:
    # Keep the executable until last so an interrupted purge can be retried.
    for name in sorted(entries, key=lambda key: (key == "MTCore", -len(PurePosixPath(key).parts))):
        remove_member(PurePosixPath(name), entries[name])
    parent = os.open("..", directory)
    if os.listdir(base):
        print("Kept remaining files in", argument)
    else:
        leaf = os.path.basename(argument)
        if os.path.samestat(os.fstat(base), os.stat(leaf, dir_fd=parent, follow_symlinks=False)):
            try:
                os.rmdir(leaf, dir_fd=parent)
            except PermissionError:
                print("Kept empty install directory", argument)
' "$@"
}

cleanup_reference() {
  if [[ -n "$PURGE_TMP" ]]; then
    rm -f -- "$PURGE_TMP/release.tar.xz" "$PURGE_TMP/inventory.json"
    rmdir -- "$PURGE_TMP"
  fi
}

main() {
  local files_result

  command -v systemctl >/dev/null 2>&1 || die "systemctl is required."
  if [[ $EUID -ne 0 ]]; then
    command -v sudo >/dev/null 2>&1 || die "sudo is required unless the script is run as root."
  fi

  resolve_user_and_paths

  if [[ "$PURGE_FILES" == "1" ]]; then
    if [[ -n "$REFERENCE_ARCHIVE" ]]; then
      REFERENCE_ARCHIVE="$(realpath -e -- "$REFERENCE_ARCHIVE")" || die "Reference archive not found."
      [[ -f "$REFERENCE_ARCHIVE" ]] || die "Expected a regular release archive."
    fi
    enter_purge_directory
    PURGE_TMP="$(mktemp -d /tmp/moontrader-purge.XXXXXXXX)"
    trap cleanup_reference EXIT
    if [[ -z "$REFERENCE_ARCHIVE" ]]; then
      REFERENCE_ARCHIVE="$PURGE_TMP/release.tar.xz"
      wget -O "$REFERENCE_ARCHIVE" https://cdn3.moontrader.com/beta/linux-x86_64/MoonTrader-linux-x86_64.tar.xz
    fi
    purge_worker prepare "$REFERENCE_ARCHIVE" > "$PURGE_TMP/inventory.json"
  elif [[ -n "$REFERENCE_ARCHIVE" ]]; then
    die "--archive requires --purge-files."
  fi

  log "Stopping ${SERVICE_NAME}.service if it exists."
  if [[ "$PURGE_UNIT_STATE" != not-found ]] && { [[ "$PURGE_FILES" == 1 ]] || systemctl list-unit-files "${SERVICE_NAME}.service" >/dev/null 2>&1; }; then
    as_root systemctl stop "${SERVICE_NAME}.service" || {
      [[ "$PURGE_FILES" != 1 ]] || die "Service stop failed. Aborting purge."
    }
    as_root systemctl disable "${SERVICE_NAME}.service" || true
  fi

  log "Stopping tmux session '${TMUX_SESSION}' if it exists."
  if command -v tmux >/dev/null 2>&1 && as_run_user tmux has-session -t "$TMUX_SESSION" 2>/dev/null; then
    as_run_user tmux send-keys -t "$TMUX_SESSION" C-c || true
    sleep 2
    as_run_user tmux kill-session -t "$TMUX_SESSION" || true
    if [[ "$PURGE_FILES" == 1 ]] && as_run_user tmux has-session -t "$TMUX_SESSION" 2>/dev/null; then
      die "tmux session is still running. Aborting purge."
    fi
  fi

  if [[ "$PURGE_FILES" == "1" ]]; then
    log "Removing matching MoonTrader release files in $INSTALL_DIR"
    purge_worker apply "$INSTALL_DIR" < "$PURGE_TMP/inventory.json"
    files_result="matching release files removed"
  else
    log "MoonTrader directory was kept: $INSTALL_DIR"
    files_result="kept"
  fi

  log "Removing systemd unit file."
  as_root rm -f "/etc/systemd/system/${SERVICE_NAME}.service"
  as_root systemctl daemon-reload

  cat <<DONE

Done.

Autostart service removed: ${SERVICE_NAME}.service
tmux session stopped:      ${TMUX_SESSION}
MoonTrader files:          ${files_result} in ${INSTALL_DIR}

DONE
}

main "$@"

