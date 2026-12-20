# shellcheck shell=bash
#
# snowcone-install — interactive TTY installer for snowcone machines.
# Packaged by installer/package.nix (writeShellApplication adds errexit/nounset/pipefail).
#
# Flow:
#   1. network check        4. map the config's filesystems onto disks
#   2. repo#host (+ verify) 5. options (auto reboot)
#   3. review host config   6. summary + typed confirmation
#                           7. partition, format, mount, nixos-install
#
# Disk layout is driven by the host config itself: whatever `fileSystems` /
# `swapDevices` it declares by label is what gets created, so the installed
# machine always matches its repo (and keeps matching after auto-upgrades).
#
usage() {
  cat <<'EOF'
Usage: snowcone-install [--dry-run] [REPO#HOST]

  REPO#HOST   flake holding the machine config, e.g.
              github:you/snowcone-fleet#living-room
              https://github.com/you/snowcone-fleet#living-room
  --dry-run   go through every step, but only print what would be written to disk

Log: /tmp/snowcone-install.log
EOF
}

SC_LOG=${SC_LOG:-/tmp/snowcone-install.log}
export SC_LOG
MNT=/mnt
DRY_RUN=0
DISKS_TOUCHED=0
TOTAL_STEPS=7
NIXF=(--extra-experimental-features "nix-command flakes")

C_ICE='#bfe0f7'
C_BLUE='#7ebae4'
C_CONE='#f2c27b'
C_OK='#57e389'
C_WARN='#f6d32d'
C_ERR='#ff6b6b'
C_DIM='#9a9996'

# ── plumbing ────────────────────────────────────────────────────────────────

log() { printf '[%(%F %T)T] %s\n' -1 "$*" >>"$SC_LOG"; }

term_width() {
  local cols
  cols=$(stty size 2>/dev/null | awk '{print $2}')
  echo "${cols:-80}"
}

box_width() {
  local w
  w=$(($(term_width) - 4))
  ((w > 96)) && w=96
  echo "$w"
}

info() { gum style --foreground "$C_BLUE" "$*"; }
ok() { gum style --foreground "$C_OK" "[ ok ] $*"; }
warn() { gum style --foreground "$C_WARN" --width "$(box_width)" "[ !! ] $*"; }
err() { gum style --foreground "$C_ERR" --width "$(box_width)" "[FAIL] $*"; }
dim() { gum style --foreground "$C_DIM" --width "$(box_width)" "$*"; }

panel() { # panel COLOR TEXT...
  local color=$1
  shift
  gum style --border normal --border-foreground "$color" --padding "0 1" --width "$(box_width)" "$@"
}

log_tail() {
  panel "$C_DIM" "$(tail -n "${1:-15}" "$SC_LOG" 2>/dev/null | cut -c1-"$(($(box_width) - 4))")"
}

ask_quit() {
  local msg="Quit the installer? Nothing has been written to disk."
  ((DISKS_TOUCHED)) && msg="Quit the installer? Disks have ALREADY been modified - the machine will not boot until an install completes."
  if gum confirm --default=false "$msg"; then
    kill -USR1 $$ # we're usually in a $(...) subshell; $$ is the main script
    exit 1
  fi
}

pick() { # pick HEADER OPTION... -> chosen option on stdout (Esc asks to quit)
  local header=$1 choice
  shift
  while ! choice=$(gum choose --header "$header" "$@"); do ask_quit; done
  printf '%s\n' "$choice"
}

prompt() { # prompt HEADER PLACEHOLDER [DEFAULT] [--password]
  local v
  local -a extra=()
  [[ ${4:-} == --password ]] && extra=(--password)
  while ! v=$(gum input --header "$1" --placeholder "$2" --value "${3:-}" --width "$(box_width)" "${extra[@]}"); do
    ask_quit
  done
  printf '%s\n' "$v"
}

capture() { # capture OUTFILE TITLE CMD... : spinner; stdout -> OUTFILE, stderr -> log
  local out=$1 title=$2
  shift 2
  log "\$ $*"
  # shellcheck disable=SC2016 # expanded by the inner bash
  gum spin --spinner dot --title "$title" -- bash -c 'o=$1; shift; "$@" >"$o" 2>>"$SC_LOG"' _ "$out" "$@"
}

die() {
  echo
  err "$*"
  echo
  dim "Last lines of $SC_LOG:"
  log_tail 20
  if ((DISKS_TOUCHED)); then
    warn "Disks were modified before this failure. Re-run snowcone-install to start over."
  fi
  exit 1
}

# step TITLE CMD... : a destructive/system-changing command, spinner + log, dies on failure
step() {
  local title=$1
  shift
  log "+ $*"
  if ((DRY_RUN)); then
    dim "  [dry-run] $*"
    return 0
  fi
  # shellcheck disable=SC2016 # expanded by the inner bash
  if gum spin --spinner dot --title "$title..." -- bash -c '"$@" >>"$SC_LOG" 2>&1' _ "$@"; then
    ok "$title"
  else
    die "$title failed."
  fi
}

# quiet best-effort command (unmounts etc.)
try() {
  log "+ $* (best effort)"
  ((DRY_RUN)) && return 0
  "$@" >>"$SC_LOG" 2>&1 || true
}

# ── look ────────────────────────────────────────────────────────────────────

logo() {
  local scoop cone
  scoop=$(gum style --foreground "$C_ICE" --bold \
    "      .-'''''''-.      " \
    "    .'  *   *    '.    " \
    "   /  *    *   *   \\   " \
    "  :   *  *    *  *  :  " \
    "  (_________________)  ")
  cone=$(gum style --foreground "$C_CONE" \
    "   \\ x x x x x x x /   " \
    "    \\ x x x x x x /    " \
    "     \\ x x x x x /     " \
    "      \\ x x x x /      " \
    "       \\ x x x /       " \
    "        \\ x x /        " \
    "         \\ x /         " \
    "          \\./          ")
  gum join --vertical "$scoop" "$cone"
}

mini_logo() {
  gum join --vertical \
    "$(gum style --foreground "$C_ICE" --bold " .--. " "(____)")" \
    "$(gum style --foreground "$C_CONE" " \\xx/ " "  \\/  ")"
}

# banner N TITLE
banner() {
  clear
  local title
  title=$(gum join --vertical \
    "$(gum style --bold --foreground "$C_ICE" "snowcone installer")" \
    "$(gum style --foreground "$C_CONE" "Step $1 of $TOTAL_STEPS - $2")" \
    "$( ((DRY_RUN)) && gum style --foreground "$C_WARN" "DRY RUN - nothing will be written" || echo "")")
  gum join --horizontal --align center "$(mini_logo)" "  " "$title"
  echo
}

welcome() {
  clear
  local text
  text=$(gum join --vertical \
    "$(gum style --bold --foreground "$C_ICE" "s n o w c o n e")" \
    "$(gum style --foreground "$C_BLUE" "NixOS media servers for the whole family")" \
    "" \
    "$(gum style --foreground "$C_DIM" --width 44 \
      "This installer sets up this machine from a snowcone config in a git repo:" \
      "" \
      "  1. connect to the internet" \
      "  2. pick the repo#host to install" \
      "  3. review that host's settings" \
      "  4. choose which disks to use" \
      "  5. confirm, then install" \
      "" \
      "Nothing is written to disk until you confirm on the summary screen." \
      "Esc on any menu offers to quit.")")
  gum join --horizontal --align center "$(logo)" "    " "$text"
  echo
  ((DRY_RUN)) && warn "DRY RUN: disks will not be touched." && echo
  gum confirm --affirmative "Start" --negative "Quit" "Ready?" || exit 1
}

# ── 1. preflight + network ──────────────────────────────────────────────────

preflight() {
  if [[ ! -d /sys/firmware/efi ]]; then
    banner 1 "Checks"
    err "This machine booted the installer in legacy BIOS mode."
    dim "snowcone uses systemd-boot, which needs UEFI. Enable UEFI boot in the firmware" \
      "settings (and disable CSM/legacy), then boot the installer again."
    if ((DRY_RUN)); then warn "Continuing anyway (dry run)."; else exit 1; fi
  fi
  command -v nixos-install >/dev/null || ((DRY_RUN)) || die "nixos-install not found - are you running this from the snowcone live CD?"
}

step_network() {
  while ! gum spin --spinner dot --title "Checking internet connection..." -- \
    curl -fsS --max-time 8 -o /dev/null https://cache.nixos.org/nix-cache-info; do
    banner 1 "Network"
    warn "No internet connection. The installer needs it to fetch your config and packages."
    echo
    case $(pick "What now?" "Set up network (wifi / static IP)" "Retry" "Open a shell (type 'exit' to come back)" "Quit") in
      Set*) nmtui || true ;;
      Open*) SNOWCONE_NO_AUTOSTART=1 bash -i || true ;;
      Quit) exit 1 ;;
    esac
  done
}

# ── 2. repo#host ────────────────────────────────────────────────────────────

FLAKE="" HOST="" LOCKED="" REV=""

# Turn whatever the user typed into FLAKE (flake ref) + HOST (attr name)
normalize_ref() {
  local in=$1 base attr=""
  in=${in//[[:space:]]/}
  if [[ $in == *'#'* ]]; then
    base=${in%%#*}
    attr=${in#*#}
  else
    base=$in
  fi
  attr=${attr#nixosConfigurations.}
  attr=${attr//\"/}
  case $base in
    http://github.com/* | https://github.com/* | github.com/*)
      local p owner rest repo
      p=${base#*github.com/}
      p=${p%/}
      owner=${p%%/*}
      rest=${p#*/}
      repo=${rest%%/*}
      repo=${repo%.git}
      base="github:$owner/$repo"
      [[ $rest == */tree/* ]] && base+="/${rest#*/tree/}"
      ;;
    http://* | https://*)
      case $base in
        *.tar | *.tar.* | *.tgz | *.zip) ;;
        *) base="git+$base" ;;
      esac
      ;;
  esac
  FLAKE=$base
  HOST=$attr
}

repo_error_menu() { # returns 0 to retry
  echo
  dim "Details:"
  log_tail 8
  case $(pick "What now?" "Try again" "Add a GitHub access token (private repo)" "Quit") in
    Add*)
      local token
      token=$(prompt "GitHub token (read access to the repo). Used for this install only, never saved." "github_pat_..." "" --password)
      if [[ -n $token ]]; then
        export NIX_CONFIG="access-tokens = github.com=$token"
        log "GitHub access token set for this session"
      fi
      ;;
    Quit) exit 1 ;;
  esac
}

step_repo() {
  local raw=${1:-} tmp hosts_json count
  tmp=$(mktemp -d)
  while true; do
    banner 2 "Machine config"
    info "Where does this machine's config live? Use REPO#HOST, for example:"
    dim "  github:you/snowcone-fleet#living-room" \
      "  https://github.com/you/snowcone-fleet#living-room" \
      "  git+https://git.example.com/you/fleet.git#living-room"
    echo
    raw=$(prompt "Repository#host" "github:you/snowcone-fleet#living-room" "$raw")
    [[ -z $raw ]] && continue
    normalize_ref "$raw"

    if ! capture "$tmp/meta.json" "Fetching $FLAKE..." nix "${NIXF[@]}" flake metadata --json "$FLAKE"; then
      err "Couldn't fetch '$FLAKE'. Check the URL, and that the repo is reachable (private repos need a token)."
      repo_error_menu
      continue
    fi
    # Pin everything from here on to this exact revision
    LOCKED=$(jq -r '.url // .resolvedUrl' "$tmp/meta.json")
    REV=$(jq -r '.locked.rev // .revision // .locked.narHash // "unknown"' "$tmp/meta.json")
    ok "Fetched $FLAKE (rev ${REV:0:12})"

    if ! capture "$tmp/hosts.json" "Listing hosts..." \
      nix "${NIXF[@]}" eval --json "$LOCKED#nixosConfigurations" --apply builtins.attrNames; then
      err "'$FLAKE' doesn't look like a flake with nixosConfigurations."
      repo_error_menu
      continue
    fi
    hosts_json=$(<"$tmp/hosts.json")
    count=$(jq 'length' <<<"$hosts_json")
    if ((count == 0)); then
      err "'$FLAKE' has no nixosConfigurations."
      repo_error_menu
      continue
    fi

    if [[ -n $HOST ]] && ! jq -e --arg h "$HOST" 'index($h) != null' <<<"$hosts_json" >/dev/null; then
      warn "Host '$HOST' isn't defined in this repo."
      HOST=""
    fi
    if [[ -z $HOST ]]; then
      if ((count == 1)); then
        HOST=$(jq -r '.[0]' <<<"$hosts_json")
      else
        local -a hosts
        mapfile -t hosts < <(jq -r '.[]' <<<"$hosts_json")
        HOST=$(pick "Which host is this machine?" "${hosts[@]}")
      fi
    fi
    ok "Host: $HOST"
    break
  done
  rm -rf "$tmp"
}

# ── 3. review ───────────────────────────────────────────────────────────────

# Pulls everything the installer needs out of the host config in one eval.
# `settings` is snowcone's validated settings (mkSnowcone passes them as a specialArg);
# it is null for non-snowcone configs, which still install fine.
INFO_EXPR=$(
  cat <<'EOF'
c:
let
  cfg = c.config;
  s = c._module.specialArgs.settings or null;
  loader =
    if cfg.boot.loader.systemd-boot.enable then "systemd-boot"
    else if cfg.boot.loader.grub.enable then "grub"
    else "other";
in {
  system = c.pkgs.stdenv.hostPlatform.system;
  hostName = cfg.networking.hostName;
  timeZone = cfg.time.timeZone;
  stateVersion = cfg.system.stateVersion;
  inherit loader;
  users = builtins.filter (n: cfg.users.users.${n}.isNormalUser) (builtins.attrNames cfg.users.users);
  autoUpgrade = {
    inherit (cfg.system.autoUpgrade) enable allowReboot;
    flake = cfg.system.autoUpgrade.flake;
  };
  fileSystems = map (fs: {
    inherit (fs) mountPoint fsType device label;
    options = fs.options or [ ];
  }) (builtins.attrValues cfg.fileSystems);
  swapDevices = map (sw: {
    inherit (sw) device;
    size = sw.size or null;
  }) cfg.swapDevices;
  settings =
    if s == null then null
    else s // {
      system = removeAttrs s.system [ "userPwd" ];
      defaultPwd = (s.system.userPwd or "") == "snowcone";
    };
}
EOF
)

INFO=""

kv() { printf '%-13s %s\n' "$1" "$2"; }

render_review() {
  local s
  s=$(jq -c '.settings' <<<"$INFO")
  {
    kv "Config" "$FLAKE#$HOST"
    kv "Revision" "${REV:0:12}"
    kv "Platform" "$(jq -r .system <<<"$INFO")"
    kv "Hostname" "$(jq -r .hostName <<<"$INFO")"
    kv "Users" "$(jq -r '.users | join(", ")' <<<"$INFO")"
    kv "Time zone" "$(jq -r '.timeZone // "UTC (unset)"' <<<"$INFO")"
    if [[ $s != null ]]; then
      kv "GPU" "$(jq -r .system.gpu <<<"$s")"
      kv "Media server" "$(jq -r .apps.mediaApp <<<"$s")"
      kv "Media dir" "$(jq -r .system.mediaDir <<<"$s")"
      kv "Download dir" "$(jq -r .system.downloadDir <<<"$s")"
      kv "Extra apps" "$(jq -r '[.apps | to_entries[] | select(.value | type == "object" and .enable == true) | .key] | if length == 0 then "none" else join(", ") end' <<<"$s")"
    fi
    kv "Auto-upgrade" "$(jq -r '.autoUpgrade | if .enable then "daily from \(.flake)" + (if .allowReboot then ", reboots 01:00-05:00" else ", no auto reboot" end) else "off" end' <<<"$INFO")"
    kv "Bootloader" "$(jq -r .loader <<<"$INFO")"
    kv "NixOS" "$(jq -r .stateVersion <<<"$INFO")"
    echo
    echo "Filesystems declared by this config:"
    jq -r '.fileSystems | sort_by(.mountPoint)[] | "  \(.mountPoint)  \(.fsType)  \(.device // "-")"' <<<"$INFO"
    jq -r '.swapDevices[] | "  swap  \(.device)\(if .size then " (\(.size) MiB file)" else "" end)"' <<<"$INFO"
  }
}

review_warnings() {
  local s want have
  s=$(jq -c '.settings' <<<"$INFO")
  if [[ $s == null ]]; then
    warn "This isn't a snowcone (mkSnowcone) config. It can still be installed; only generic details are shown."
  elif jq -e '.defaultPwd' <<<"$s" >/dev/null; then
    warn "The user password is still the default 'snowcone'. Change it with 'passwd' after first boot."
  fi
  want=$(jq -r '.autoUpgrade | select(.enable) | .flake' <<<"$INFO")
  have="$FLAKE#$HOST"
  if [[ -n $want && ${want/github:\//github:} != "$have" ]]; then
    warn "Auto-upgrade pulls from '$want', not '$have'. Make sure that's intended."
  fi
}

step_review() { # returns 1 to go back to repo selection
  local tmp arch drv
  tmp=$(mktemp -d)
  banner 3 "Review"
  if ! capture "$tmp/info.json" "Reading $HOST's configuration..." \
    nix "${NIXF[@]}" eval --json "$LOCKED#nixosConfigurations.\"$HOST\"" --apply "$INFO_EXPR"; then
    err "Couldn't evaluate host '$HOST'."
    log_tail 12
    rm -rf "$tmp"
    [[ $(pick "What now?" "Choose a different repo/host" "Quit") == Quit ]] && exit 1
    return 1
  fi
  INFO=$(<"$tmp/info.json")

  arch="$(uname -m)-linux"
  banner 3 "Review"
  panel "$C_BLUE" "$(render_review)"
  review_warnings
  if [[ $(jq -r .system <<<"$INFO") != "$arch" ]]; then
    err "This config is built for $(jq -r .system <<<"$INFO") but this machine is $arch."
    rm -rf "$tmp"
    [[ $(pick "What now?" "Choose a different repo/host" "Quit") == Quit ]] && exit 1
    return 1
  fi
  echo
  case $(pick "Install this configuration on this machine?" "Yes, continue" "Choose a different repo/host" "Quit") in
    Choose*)
      rm -rf "$tmp"
      return 1
      ;;
    Quit) exit 1 ;;
  esac

  # Evaluate the whole system now, so config errors show up before any disk is touched
  if ! capture "$tmp/drv" "Evaluating the full system (can take a minute)..." \
    nix "${NIXF[@]}" eval --raw "$LOCKED#nixosConfigurations.\"$HOST\".config.system.build.toplevel.drvPath"; then
    err "The config failed to evaluate. Fix it in the repo, push, and try again."
    log_tail 15
    rm -rf "$tmp"
    [[ $(pick "What now?" "Try again" "Quit") == Quit ]] && exit 1
    return 1
  fi
  drv=$(<"$tmp/drv")
  log "toplevel: $drv"
  ok "Configuration evaluates cleanly"
  rm -rf "$tmp"
}

# ── 4. disks ────────────────────────────────────────────────────────────────

# Plan, filled in by step_disks
SYS_DISK="" SWAP_GIB=0
ROOT_DEV="" ROOT_LABEL="" ROOT_FS=""
BOOT_DEV="" BOOT_LABEL="" BOOT_MP=""
SWAP_LABEL=""
DATA_GROUPS=() # json per extra device declared by the config
DATA_PLAN=()   # "format:/dev/sdX" | "existing" | "skip", parallel to DATA_GROUPS
LIVE_DISK=""

by_label() { # /dev/disk/by-label/foo -> foo
  [[ $1 == /dev/disk/by-label/* ]] || return 1
  printf '%s\n' "${1#/dev/disk/by-label/}"
}

supported_fs() { [[ $1 =~ ^(btrfs|ext4|xfs|vfat)$ ]]; }

parent_disk() { # /dev/sda2 -> /dev/sda ; /dev/sda -> /dev/sda
  local dev pk
  dev=$(readlink -f "$1")
  pk=$(lsblk -npdo PKNAME "$dev" 2>/dev/null | head -n1)
  printf '%s\n' "${pk:-$dev}"
}

part() { # part /dev/nvme0n1 1 -> /dev/nvme0n1p1 ; part /dev/sda 1 -> /dev/sda1
  if [[ $1 =~ [0-9]$ ]]; then printf '%sp%s\n' "$1" "$2"; else printf '%s%s\n' "$1" "$2"; fi
}

find_live_disk() {
  local src
  src=$(findmnt -nvo SOURCE /iso 2>/dev/null || true)
  [[ -n $src ]] && LIVE_DISK=$(parent_disk "$src")
  log "live media: ${LIVE_DISK:-unknown}"
}

# One line per usable disk: "/dev/sda  476.9G  Samsung SSD 860  sata"
disk_lines() {
  lsblk -J -b -d -p -o NAME,SIZE,MODEL,TYPE,TRAN,RO | jq -r --arg live "$LIVE_DISK" '
    def h: if . >= 1099511627776 then "\(. / 1099511627776 * 10 | floor / 10)T"
           else "\(. / 1073741824 * 10 | floor / 10)G" end;
    .blockdevices[]
    | select(.type == "disk" and (.ro == false or .ro == "0") and .size > 0)
    | select(.name != $live and (.name | test("^/dev/(zram|ram|loop)") | not))
    | "\(.name)  \(.size | h)  \(.model // "" | gsub("^\\s+|\\s+$"; ""))  \(.tran // "")"'
}

disk_bytes() { lsblk -bdno SIZE "$1"; }

disk_in_use() { # disks already given a job (system disk or a data format target)
  local d=$1 p
  [[ $d == "$SYS_DISK" ]] && return 0
  for p in "${DATA_PLAN[@]}"; do [[ $p == "format:$d" ]] && return 0; done
  return 1
}

describe_disk_contents() {
  lsblk -no NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS "$1" 2>/dev/null || echo "(unreadable)"
}

layout_unsupported() {
  err "$1"
  dim "The installer creates partitions by label, so the installed system can find them." \
    "Use labels in the host's hardware config - e.g. snowcone.nixosModules.hardware-x86_64" \
    "(labels: nixos, boot, swap) - rather than UUIDs from 'nixos-generate-config'."
  echo
  [[ $(pick "What now?" "Choose a different repo/host" "Quit") == Quit ]] && exit 1
  return 1
}

# Work out what the config expects. Returns 1 to go back to repo selection.
read_layout() {
  local root boot swap
  root=$(jq -c '.fileSystems[] | select(.mountPoint == "/")' <<<"$INFO")
  [[ -z $root ]] && { layout_unsupported "The config has no '/' filesystem."; return 1; }
  ROOT_DEV=$(jq -r .device <<<"$root")
  ROOT_FS=$(jq -r .fsType <<<"$root")
  ROOT_LABEL=$(by_label "$ROOT_DEV") || { layout_unsupported "'/' is on $ROOT_DEV, not a /dev/disk/by-label/ device."; return 1; }
  supported_fs "$ROOT_FS" || { layout_unsupported "'/' uses $ROOT_FS; the installer can create btrfs, ext4 or xfs."; return 1; }

  boot=$(jq -c '[.fileSystems[] | select(.mountPoint == "/boot" or .mountPoint == "/boot/efi")][0] // empty' <<<"$INFO")
  [[ -z $boot ]] && { layout_unsupported "The config has no /boot (EFI system partition) filesystem."; return 1; }
  BOOT_DEV=$(jq -r .device <<<"$boot")
  BOOT_MP=$(jq -r .mountPoint <<<"$boot")
  BOOT_LABEL=$(by_label "$BOOT_DEV") || { layout_unsupported "$BOOT_MP is on $BOOT_DEV, not a /dev/disk/by-label/ device."; return 1; }
  [[ $(jq -r .fsType <<<"$boot") == vfat ]] || { layout_unsupported "$BOOT_MP must be vfat for UEFI."; return 1; }

  SWAP_LABEL=""
  swap=$(jq -r '[.swapDevices[] | select(.size == null) | .device | select(startswith("/dev/disk/by-label/"))][0] // empty' <<<"$INFO")
  [[ -n $swap ]] && SWAP_LABEL=$(by_label "$swap")

  DATA_GROUPS=()
  DATA_PLAN=()
  mapfile -t DATA_GROUPS < <(jq -c --arg r "$ROOT_DEV" --arg b "$BOOT_DEV" '
    [.fileSystems[] | select(.device != $r and .device != $b and ((.device // "") | startswith("/dev/")))]
    | group_by(.device)[]
    | { device: .[0].device, fsType: .[0].fsType, mounts: map(.mountPoint),
        nofail: all(.[]; (.options | index("nofail")) != null) }' <<<"$INFO")
}

subvols_for() { # subvols_for DEVICE -> "mountpoint<TAB>subvol" lines ("-" when none)
  jq -r --arg d "$1" '
    .fileSystems[] | select(.device == $d)
    | [ .mountPoint,
        (((.options // []) | map(select(startswith("subvol="))) | .[0]) // null
          | if . then ltrimstr("subvol=") | ltrimstr("/") else "-" end) ]
    | @tsv' <<<"$INFO"
}

pick_system_disk() {
  local -a lines
  local choice mem_gib min_bytes size
  mapfile -t lines < <(disk_lines)
  ((${#lines[@]})) || die "No usable disks found (the install media itself is excluded)."
  banner 4 "Disks"
  info "System disk: gets $BOOT_MP, ${SWAP_LABEL:+swap, }and / (the OS). It will be ERASED."
  [[ -n $LIVE_DISK ]] && dim "The install media ($LIVE_DISK) is hidden from this list."
  echo
  choice=$(pick "Which disk should hold the system?" "${lines[@]}")
  SYS_DISK=${choice%% *}

  SWAP_GIB=0
  if [[ -n $SWAP_LABEL ]]; then
    mem_gib=$(awk '/MemTotal/ {print int(($2 + 1048575) / 1048576)}' /proc/meminfo)
    while true; do
      SWAP_GIB=$(prompt "Swap size in GiB (config expects swap labelled '$SWAP_LABEL'; RAM is ${mem_gib}G)" "$((mem_gib + 1))" "$((mem_gib + 1))")
      [[ $SWAP_GIB =~ ^[0-9]+$ ]] && ((SWAP_GIB >= 1)) && break
      warn "Enter a whole number of GiB, at least 1."
    done
  fi

  # 1G ESP + swap + 20G for the OS at minimum
  min_bytes=$(((1 + SWAP_GIB + 20) * 1073741824))
  size=$(disk_bytes "$SYS_DISK")
  if ((size < min_bytes)); then
    warn "$SYS_DISK is smaller than $((min_bytes / 1073741824))G (1G boot + ${SWAP_GIB}G swap + 20G system)."
    [[ $(pick "What now?" "Pick another disk / swap size" "Use it anyway") == Pick* ]] && pick_system_disk
  fi
  return 0
}

plan_data_disks() {
  local i g dev fs mounts nofail lbl choice existing l
  local -a opts lines
  for i in "${!DATA_GROUPS[@]}"; do
    g=${DATA_GROUPS[$i]}
    dev=$(jq -r .device <<<"$g")
    fs=$(jq -r .fsType <<<"$g")
    mounts=$(jq -r '.mounts | join(", ")' <<<"$g")
    nofail=$(jq -r .nofail <<<"$g")
    lbl=$(by_label "$dev" || true)

    banner 4 "Disks"
    info "Data disk $((i + 1)) of ${#DATA_GROUPS[@]}: the config mounts $mounts from $dev ($fs)."
    echo
    opts=()
    if [[ -e $dev ]]; then
      existing=$(readlink -f "$dev")
      if [[ $(parent_disk "$existing") == "$SYS_DISK" ]]; then
        warn "It currently lives on $existing - on the system disk you're about to erase."
      else
        dim "Already present on this machine:"
        dim "$(describe_disk_contents "$existing")"
        opts+=("Use existing $existing (keep its data)")
      fi
    fi
    if [[ -n $lbl ]] && supported_fs "$fs"; then
      mapfile -t lines < <(disk_lines)
      for l in "${lines[@]}"; do
        disk_in_use "${l%% *}" || opts+=("Erase & format: $l")
      done
    elif [[ -z $lbl ]]; then
      dim "It isn't declared by label, so the installer can't create it - only reuse it."
    else
      dim "The installer can't create $fs filesystems yet."
    fi
    opts+=("Skip - set it up later")
    [[ $nofail != true ]] && warn "Without 'nofail' in its options, boot stops in emergency mode if this disk is missing."
    echo

    choice=$(pick "What should provide $mounts?" "${opts[@]}")
    case $choice in
      Use*) DATA_PLAN[i]=existing ;;
      Erase*)
        choice=${choice#Erase & format: }
        DATA_PLAN[i]="format:${choice%% *}"
        ;;
      *) DATA_PLAN[i]=skip ;;
    esac
  done
}

step_disks() { # returns 1 to go back to repo selection
  find_live_disk
  read_layout || return 1
  pick_system_disk
  plan_data_disks
  if jq -e '.fileSystems | any(.fsType == "zfs")' <<<"$INFO" >/dev/null; then
    warn "This config uses ZFS. Creating ZFS pools isn't supported by the installer yet - create them by hand before booting."
    gum confirm "Continue?" || return 1
  fi
}

# ── 5. options ──────────────────────────────────────────────────────────────

AUTO_REBOOT=0

step_options() {
  banner 5 "Options"
  if gum confirm --default=false "Reboot automatically when the install finishes?"; then
    AUTO_REBOOT=1
  else
    AUTO_REBOOT=0
  fi
}

# ── 6. summary ──────────────────────────────────────────────────────────────

wipe_list() { # every disk that will be erased
  local p
  echo "$SYS_DISK"
  for p in "${DATA_PLAN[@]}"; do [[ $p == format:* ]] && echo "${p#format:}"; done
  return 0
}

labels_to_create() {
  local i lbl
  echo "$ROOT_LABEL"
  echo "$BOOT_LABEL"
  [[ -n $SWAP_LABEL ]] && echo "$SWAP_LABEL"
  for i in "${!DATA_GROUPS[@]}"; do
    if [[ ${DATA_PLAN[$i]} == format:* ]]; then
      lbl=$(by_label "$(jq -r .device <<<"${DATA_GROUPS[$i]}")")
      echo "$lbl"
    fi
  done
  return 0
}

# Labels we create that also exist on disks we are NOT wiping -> ambiguous mounts on boot
duplicate_label_warnings() {
  local lbl dev wipes
  wipes=$(wipe_list)
  while read -r lbl; do
    while read -r dev; do
      [[ -z $dev ]] && continue
      grep -qxF "$(parent_disk "$dev")" <<<"$wipes" && continue
      warn "Label '$lbl' already exists on $dev, which isn't being erased. Two disks with the same label means the wrong one may be mounted. Wipe or relabel it first."
    done < <(blkid -c /dev/null -o device -t LABEL="$lbl" 2>/dev/null || true)
  done < <(labels_to_create)
}

render_summary() {
  local i g dev mounts d
  {
    kv "Config" "$FLAKE#$HOST @ ${REV:0:12}"
    kv "Hostname" "$(jq -r .hostName <<<"$INFO")"
    echo
    echo "SYSTEM DISK - $SYS_DISK - WILL BE ERASED"
    printf "  1  %-9s %-6s label %-8s -> %s\n" "1 GiB" vfat "'$BOOT_LABEL'" "$BOOT_MP"
    [[ -n $SWAP_LABEL ]] && printf "  2  %-9s %-6s label %-8s\n" "$SWAP_GIB GiB" swap "'$SWAP_LABEL'"
    printf "  3  %-9s %-6s label %-8s -> /\n" "the rest" "$ROOT_FS" "'$ROOT_LABEL'"
    while IFS=$'\t' read -r mp sv; do
      [[ $sv != - ]] && echo "       subvolume '$sv' -> $mp"
    done < <(subvols_for "$ROOT_DEV")
    for i in "${!DATA_GROUPS[@]}"; do
      g=${DATA_GROUPS[$i]}
      dev=$(jq -r .device <<<"$g")
      mounts=$(jq -r '.mounts | join(", ")' <<<"$g")
      echo
      case ${DATA_PLAN[$i]} in
        format:*)
          d=${DATA_PLAN[$i]#format:}
          echo "DATA DISK - $d - WILL BE ERASED"
          echo "  $(jq -r .fsType <<<"$g") label '$(by_label "$dev")' -> $mounts"
          ;;
        existing) echo "DATA - keep existing $(readlink -f "$dev") -> $mounts" ;;
        skip) echo "DATA - $mounts: skipped ($dev must be set up later)" ;;
      esac
    done
    if ((${#DATA_GROUPS[@]} == 0)); then
      echo
      echo "No data disks are declared by this config;"
      echo "media will be stored on the system disk."
    fi
    echo
    kv "Reboot after" "$( ((AUTO_REBOOT)) && echo yes || echo "no - you'll be asked")"
  }
}

step_summary() { # returns 0 = go, 1 = redo disks, 2 = start over
  local d answer
  banner 6 "Summary"
  panel "$C_WARN" "$(render_summary)"
  duplicate_label_warnings
  echo
  info "Current contents of the disks that will be erased:"
  while read -r d; do
    dim "$(describe_disk_contents "$d")"
  done < <(wipe_list)
  echo
  case $(pick "Ready?" "Erase the disks above and install" "Change disk choices" "Start over" "Quit") in
    Change*) return 1 ;;
    Start*) return 2 ;;
    Quit) exit 1 ;;
  esac
  answer=$(prompt "Type ERASE to wipe $(wipe_list | paste -sd' ') and install" "ERASE")
  if [[ $answer != ERASE ]]; then
    warn "Not confirmed - nothing was changed."
    sleep 2
    return 1
  fi
  return 0
}

# ── 7. execute ──────────────────────────────────────────────────────────────

release_disk() { # unmount / swapoff anything on a disk
  local disk=$1 p
  while read -r p; do
    try swapoff "$p"
    try umount -R "$p"
  done < <(lsblk -lnpo NAME "$disk" | tac)
}

wipe_disk() {
  local disk=$1 p
  release_disk "$disk"
  while read -r p; do
    [[ $p == "$disk" ]] && continue
    step "Clearing signatures on $p" wipefs -af "$p"
  done < <(lsblk -lnpo NAME "$disk")
  step "Clearing $disk" wipefs -af "$disk"
  step "Creating new partition table on $disk" sgdisk --zap-all "$disk"
}

settle() { try partprobe "$1"; try udevadm settle; }

make_fs() { # make_fs FSTYPE LABEL DEVICE
  local fs=$1 label=$2 dev=$3
  case $fs in
    btrfs) step "Creating btrfs '$label' on $dev" mkfs.btrfs -f -L "$label" "$dev" ;;
    ext4) step "Creating ext4 '$label' on $dev" mkfs.ext4 -F -L "$label" "$dev" ;;
    xfs) step "Creating xfs '$label' on $dev" mkfs.xfs -f -L "$label" "$dev" ;;
    vfat) step "Creating vfat '$label' on $dev" mkfs.fat -F 32 -n "$label" "$dev" ;;
    *) die "Don't know how to create a '$fs' filesystem." ;;
  esac
}

make_subvols() { # make_subvols DEVICE CONFIG_DEVICE (btrfs only)
  local dev=$1 cfgdev=$2 tmp=/run/snowcone-btrfs mp sv
  local -a svs=()
  while IFS=$'\t' read -r mp sv; do [[ $sv != - ]] && svs+=("$sv"); done < <(subvols_for "$cfgdev")
  ((${#svs[@]})) || return 0
  step "Preparing $tmp" mkdir -p "$tmp"
  step "Mounting $dev" mount "$dev" "$tmp"
  for sv in "${svs[@]}"; do
    step "Creating subvolume '$sv'" btrfs subvolume create "$tmp/$sv"
  done
  step "Unmounting $dev" umount "$tmp"
}

mount_plan() { # "mountpoint<TAB>device<TAB>subvol" for everything to mount, sorted parents first
  local i
  {
    subvols_for "$ROOT_DEV" | awk -F'\t' -v d="$ROOT_DEV" '{print $1 "\t" d "\t" $2}'
    printf '%s\t%s\t-\n' "$BOOT_MP" "$BOOT_DEV"
    for i in "${!DATA_GROUPS[@]}"; do
      [[ ${DATA_PLAN[$i]} == skip ]] && continue
      subvols_for "$(jq -r .device <<<"${DATA_GROUPS[$i]}")" |
        awk -F'\t' -v d="$(jq -r .device <<<"${DATA_GROUPS[$i]}")" '{print $1 "\t" d "\t" $2}'
    done
  } | sort -t$'\t' -k1,1
}

step_execute() {
  local i g dev disk mp sv
  banner 7 "Installing"
  DISKS_TOUCHED=1
  ((DRY_RUN)) && DISKS_TOUCHED=0

  if mountpoint -q "$MNT"; then try umount -R "$MNT"; fi

  # System disk: ESP + swap + root
  info "Preparing system disk $SYS_DISK"
  wipe_disk "$SYS_DISK"
  local -a sg=(sgdisk -n1:0:+1G -t1:ef00 -c1:"$BOOT_LABEL")
  [[ -n $SWAP_LABEL ]] && sg+=(-n2:0:+"$SWAP_GIB"G -t2:8200 -c2:"$SWAP_LABEL")
  sg+=(-n3:0:0 -t3:8300 -c3:"$ROOT_LABEL" "$SYS_DISK")
  step "Partitioning $SYS_DISK" "${sg[@]}"
  settle "$SYS_DISK"
  make_fs vfat "$BOOT_LABEL" "$(part "$SYS_DISK" 1)"
  [[ -n $SWAP_LABEL ]] && step "Creating swap '$SWAP_LABEL'" mkswap -L "$SWAP_LABEL" "$(part "$SYS_DISK" 2)"
  make_fs "$ROOT_FS" "$ROOT_LABEL" "$(part "$SYS_DISK" 3)"
  [[ $ROOT_FS == btrfs ]] && make_subvols "$(part "$SYS_DISK" 3)" "$ROOT_DEV"

  # Data disks: one partition spanning the disk
  for i in "${!DATA_GROUPS[@]}"; do
    [[ ${DATA_PLAN[$i]} == format:* ]] || continue
    g=${DATA_GROUPS[$i]}
    dev=$(jq -r .device <<<"$g")
    disk=${DATA_PLAN[$i]#format:}
    echo
    info "Preparing data disk $disk"
    wipe_disk "$disk"
    step "Partitioning $disk" sgdisk -n1:0:0 -t1:8300 -c1:"$(by_label "$dev")" "$disk"
    settle "$disk"
    make_fs "$(jq -r .fsType <<<"$g")" "$(by_label "$dev")" "$(part "$disk" 1)"
    [[ $(jq -r .fsType <<<"$g") == btrfs ]] && make_subvols "$(part "$disk" 1)" "$dev"
  done
  try udevadm settle

  # Mount by the same device paths the config uses - proves the labels line up
  echo
  info "Mounting under $MNT"
  while IFS=$'\t' read -r mp dev sv; do
    step "Creating $MNT$mp" mkdir -p "$MNT$mp"
    if [[ $sv != - ]]; then
      step "Mounting $dev ($sv) at $mp" mount -o "subvol=$sv" "$dev" "$MNT$mp"
    else
      step "Mounting $dev at $mp" mount "$dev" "$MNT$mp"
    fi
  done < <(mount_plan)
  [[ -n $SWAP_LABEL ]] && try swapon "/dev/disk/by-label/$SWAP_LABEL"

  run_install
}

run_install() {
  local rc
  while true; do
    echo
    info "Running nixos-install for $HOST. This downloads and builds the whole system and can take a while."
    dim "Output is also saved to $SC_LOG"
    echo
    if ((DRY_RUN)); then
      dim "[dry-run] nixos-install --root $MNT --flake $LOCKED#$HOST --no-root-passwd --no-channel-copy"
      return 0
    fi
    log "+ nixos-install --root $MNT --flake $LOCKED#$HOST --no-root-passwd --no-channel-copy"
    set +e
    nixos-install --root "$MNT" --flake "$LOCKED#$HOST" --no-root-passwd --no-channel-copy 2>&1 | tee -a "$SC_LOG"
    rc=${PIPESTATUS[0]}
    set -e
    ((rc == 0)) && return 0

    echo
    err "nixos-install failed (exit $rc)."
    case $(pick "What now?" "Retry the install (disks are already set up)" "Open a shell (type 'exit' to come back)" "Quit") in
      Retry*) ;;
      Open*) SNOWCONE_NO_AUTOSTART=1 bash -i || true ;;
      Quit) exit 1 ;;
    esac
  done
}

finish() {
  local user i
  user=$(jq -r '.users[0] // "root"' <<<"$INFO")
  if ((!DRY_RUN)); then
    mkdir -p "$MNT/var/log"
    cp "$SC_LOG" "$MNT/var/log/snowcone-install.log" 2>/dev/null || true
  fi
  echo
  panel "$C_OK" \
    "$(gum style --bold "$HOST is installed.")" \
    "" \
    "Log in as '$user' with the password from the config, then change it with 'passwd'." \
    "Remove the install media before the machine restarts." \
    "Install log: /var/log/snowcone-install.log"

  if ((DRY_RUN)); then
    warn "Dry run finished - no disks were touched."
    return 0
  fi

  if ((AUTO_REBOOT)); then
    for ((i = 10; i > 0; i--)); do
      printf '\rRebooting in %2ds - press any key to cancel ' "$i"
      if read -rsn1 -t1; then
        echo
        AUTO_REBOOT=0
        break
      fi
    done
    echo
  fi
  if ((!AUTO_REBOOT)); then
    case $(pick "What now?" "Reboot" "Power off" "Exit to shell") in
      Exit*) return 0 ;;
      Power*) try umount -R "$MNT"; try swapoff -a; poweroff ;;
    esac
  fi
  try umount -R "$MNT"
  try swapoff -a
  reboot
}

# ── main ────────────────────────────────────────────────────────────────────

main() {
  local initial="" orig_args=("$@")
  while (($#)); do
    case $1 in
      --dry-run) DRY_RUN=1 ;;
      -h | --help) usage; exit 0 ;;
      -*) usage; exit 2 ;;
      *) initial=$1 ;;
    esac
    shift
  done

  if ((EUID != 0)); then
    exec sudo --preserve-env=SC_LOG,NIX_CONFIG -- "$0" "${orig_args[@]}"
  fi
  # Menus run inside $(...); quitting from one signals the main shell
  trap 'echo; exit 1' USR1

  : >"$SC_LOG"
  log "snowcone-install started (dry-run=$DRY_RUN)"

  welcome
  preflight
  step_network

  local rc
  while true; do
    step_repo "$initial"
    initial="$FLAKE${HOST:+#$HOST}"
    step_review || continue
    step_disks || continue
    step_options
    while true; do
      rc=0
      step_summary || rc=$?
      ((rc == 1)) && { step_disks || { rc=2; break; }; continue; }
      break
    done
    ((rc == 2)) && continue
    break
  done

  step_execute
  finish
}

main "$@"
