# shellcheck shell=bash
#
# snowcone-install — interactive TTY installer for snowcone machines.
# Packaged by installer/package.nix (writeShellApplication adds errexit/nounset/pipefail).
#
# Flow:
#   1. network check        4. map the config's filesystems onto disks
#   2. repo#host (+ verify) 5. options (auto reboot, agenix key + repo re-check)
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
  local hint
  hint=$(ssh_hint)
  [[ -n $hint ]] && gum style --foreground "$C_DIM" "$hint" && echo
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

# ── SSH hint (live CD) ──────────────────────────────────────────────────────

host_ips() {
  ip -o addr show scope global 2>/dev/null | awk '{ split($4, a, "/"); print a[1] }'
}

# "ssh root@<ip>" lines for the welcome screen. The live CD module sets root's password and
# passes it in as SNOWCONE_LIVE_ROOT_PASSWORD; empty outside the live CD, so nothing is shown.
ssh_hint() {
  local ip pw=${SNOWCONE_LIVE_ROOT_PASSWORD:-}
  local -a addrs=()
  [[ -n $pw && -z ${SSH_CONNECTION:-} ]] || return 0
  while read -r ip; do
    [[ -z $ip ]] && continue
    [[ $ip == *:* ]] && ip="[$ip]" # IPv6
    addrs+=("ssh root@$ip")
  done < <(host_ips)
  ((${#addrs[@]})) || addrs=("ssh root@<this machine's IP>  (no network yet)")
  printf '%s\n' "Prefer another computer? Over SSH:" "${addrs[@]/#/  }" "  password: $pw  then run: snowcone-install"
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
  # drivers available before the root fs is mounted
  initrdModules = cfg.boot.initrd.availableKernelModules ++ cfg.boot.initrd.kernelModules;
  users = builtins.filter (n: cfg.users.users.${n}.isNormalUser) (builtins.attrNames cfg.users.users);
  # agenix: where the machine looks for its decryption key, and what it has to decrypt
  age = {
    identityPaths = map toString (cfg.age.identityPaths or [ ]);
    secrets = builtins.attrNames (cfg.age.secrets or { });
  };
  autoUpgrade = {
    inherit (cfg.system.autoUpgrade) enable allowReboot;
    flake = cfg.system.autoUpgrade.flake;
  };
  fileSystems = map (fs: {
    inherit (fs) mountPoint fsType device label;
    options = fs.options or [ ];
  }) (builtins.attrValues cfg.fileSystems);
  zfs = {
    enabled = cfg.boot.zfs.enabled or false;
    hostId = cfg.networking.hostId;
  };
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
      kv "Media" "$(jq -r '.system.storage.media | "\(.path)  (\(if .device then "\(.device.fsType) \(.device.source)" else "folder, no own disk" end))"' <<<"$s")"
      kv "Downloads" "$(jq -r '.system.storage.downloads | "\(.path)  (\(if .device then "\(.device.fsType) \(.device.source)" else "folder, no own disk" end))"' <<<"$s")"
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

# System disk plan, filled in by step_disks
SYS_DISK="" SWAP_GIB=0
ROOT_DEV="" ROOT_LABEL="" ROOT_FS=""
BOOT_DEV="" BOOT_LABEL="" BOOT_MP=""
SWAP_LABEL=""
LIVE_DISK=""

# Data storage the config already declares (json per device / zfs pool), from read_layout
DATA_GROUPS=()

# Planned data storage (parallel arrays), built in plan_storage.
#   kind:  existing | keep | btrfs | xfs | ext4 | btrfs-raid1 | zfs-mirror | zfs-raidz1 | zfs-raidz2
#   disks: whole disks this item owns (erased, except for keep/existing where they're just reserved)
#   name:  filesystem label or zfs pool name
#   mount: mount point(s)
#   cfg:   index into DATA_GROUPS it satisfies, or -1 for new storage (-> config snippet)
#   role:  new storage only - media | downloads (-> settings.nix) | other (-> hardware.nix); "config" otherwise
#   dev:   keep/existing: the device that is kept
IT_KIND=() IT_DISKS=() IT_NAME=() IT_MOUNT=() IT_CFG=() IT_DEV=() IT_FS=() IT_ROLE=()
HOSTID=$(od -An -N4 -tx1 /dev/urandom | tr -d " \n") # networking.hostId for new zfs pools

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

human() { # bytes -> 3.6T / 931.5G
  awk -v b="$1" 'BEGIN { if (b >= 1099511627776) printf "%.1fT\n", b / 1099511627776; else printf "%.1fG\n", b / 1073741824 }'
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

disk_in_use() { # system disk, or owned/reserved by a planned storage item
  local d=$1 x
  [[ $d == "$SYS_DISK" ]] && return 0
  for x in "${IT_DISKS[@]}"; do [[ " $x " == *" $d "* ]] && return 0; done
  return 1
}

free_disk_lines() {
  local l
  while read -r l; do
    [[ -n $l ]] && ! disk_in_use "${l%% *}" && printf '%s\n' "$l"
  done < <(disk_lines)
  return 0
}

describe_disk_contents() {
  lsblk -no NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS "$1" 2>/dev/null || echo "(unreadable)"
}

# Stable path for zfs vdevs: prefer model/serial ids, then wwn, then the raw node
disk_by_id() {
  local d=$1 l fallback=""
  for l in /dev/disk/by-id/*; do
    [[ -e $l && $l != *-part* && $(readlink -f "$l") == "$d" ]] || continue
    case ${l##*/} in
      wwn-* | nvme-eui.* | nvme-nvme.*) [[ -z $fallback ]] && fallback=$l ;;
      *) printf '%s\n' "$l"; return 0 ;;
    esac
  done
  printf '%s\n' "${fallback:-$d}"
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

  # Everything else the config mounts from a local disk or a zfs pool
  DATA_GROUPS=()
  mapfile -t DATA_GROUPS < <(jq -c --arg r "$ROOT_DEV" --arg b "$BOOT_DEV" '
    def nofail: all(.[]; (.options | index("nofail")) != null);
    ( [.fileSystems[] | select(.device != $r and .device != $b and ((.device // "") | startswith("/dev/")))]
      | group_by(.device)[]
      | { device: .[0].device, fsType: .[0].fsType, mounts: map(.mountPoint), nofail: nofail,
          name: (.[0].device | if startswith("/dev/disk/by-label/") then ltrimstr("/dev/disk/by-label/") else null end) } ),
    ( [.fileSystems[] | select(.fsType == "zfs")]
      | group_by(.device | split("/")[0])[]
      | { device: (.[0].device | split("/")[0]), fsType: "zfs", mounts: map(.mountPoint), nofail: nofail,
          name: (.[0].device | split("/")[0]),
          datasets: map({ ds: .device, mp: .mountPoint }) } )' <<<"$INFO")
  IT_KIND=() IT_DISKS=() IT_NAME=() IT_MOUNT=() IT_CFG=() IT_DEV=() IT_FS=() IT_ROLE=()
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
  banner 4 "System disk"
  info "System disk: gets $BOOT_MP, ${SWAP_LABEL:+swap, }and / (the OS). It will be ERASED."
  dim "Data disks for media come next."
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

# ── 4b. data storage ────────────────────────────────────────────────────────

kind_desc() {
  case $1 in
    btrfs) echo "btrfs, single disk" ;;
    xfs) echo "xfs, single disk" ;;
    ext4) echo "ext4, single disk" ;;
    btrfs-raid1) echo "btrfs raid1 mirror" ;;
    zfs-mirror) echo "ZFS mirror" ;;
    zfs-raidz1) echo "ZFS raidz1" ;;
    zfs-raidz2) echo "ZFS raidz2" ;;
    keep) echo "kept as-is" ;;
    existing) echo "existing, kept as-is" ;;
  esac
}

kind_menu() { # menu entry "Label|kind" for gum --label-delimiter
  case $1 in
    btrfs) echo "Single disk - btrfs     checksums & snapshots; good for media|btrfs" ;;
    xfs) echo "Single disk - xfs       no copy-on-write; good for a download/torrent cache|xfs" ;;
    ext4) echo "Single disk - ext4|ext4" ;;
    btrfs-raid1) echo "Mirror - btrfs raid1    2+ disks, survives 1 disk failing|btrfs-raid1" ;;
    zfs-mirror) echo "Mirror - ZFS mirror     2+ disks, every disk is a full copy|zfs-mirror" ;;
    zfs-raidz1) echo "Parity - ZFS raidz1     3+ disks, survives 1 disk failing|zfs-raidz1" ;;
    zfs-raidz2) echo "Parity - ZFS raidz2     4+ disks, survives 2 disks failing|zfs-raidz2" ;;
    keep) echo "Keep a disk as-is       no changes; reuse its data (also NTFS / exFAT)|keep" ;;
    existing) echo "Use what's already there (keep its data)|existing" ;;
  esac
}

kind_min_disks() {
  case $1 in
    btrfs | xfs | ext4) echo 1 ;;
    btrfs-raid1 | zfs-mirror) echo 2 ;;
    zfs-raidz1) echo 3 ;;
    zfs-raidz2) echo 4 ;;
    *) echo 0 ;;
  esac
}

kind_fs() { # filesystem type a kind produces
  case $1 in
    btrfs | btrfs-raid1) echo btrfs ;;
    zfs-*) echo zfs ;;
    *) echo "$1" ;;
  esac
}

usable_bytes() { # usable_bytes KIND DISK... (rough)
  local kind=$1 d s min=0 max=0 total=0 n=0
  shift
  for d in "$@"; do
    s=$(disk_bytes "$d")
    total=$((total + s))
    n=$((n + 1))
    ((min == 0 || s < min)) && min=$s
    ((s > max)) && max=$s
  done
  case $kind in
    btrfs-raid1) # every chunk on two different disks
      local half=$((total / 2)) rest=$((total - max))
      if ((rest < half)); then echo "$rest"; else echo "$half"; fi
      ;;
    zfs-mirror) echo "$min" ;;
    zfs-raidz1) echo $(((n - 1) * min)) ;;
    zfs-raidz2) echo $(((n - 2) * min)) ;;
    *) echo "$total" ;;
  esac
}

group_desc() { # human description of DATA_GROUPS[i]
  local g=${DATA_GROUPS[$1]}
  jq -r --arg q "'" '"\(.mounts | join(", "))  (\(.fsType) \(if .name then "\($q)\(.name)\($q)" else .device end))"' <<<"$g"
}

group_planned() { # is DATA_GROUPS[i] covered by a planned item?
  local c
  for c in "${IT_CFG[@]}"; do [[ $c == "$1" ]] && return 0; done
  return 1
}

item_desc() {
  local i=$1 disks="" d tag=""
  for d in ${IT_DISKS[$i]}; do disks+="${d#/dev/} "; done
  ((IT_CFG[i] < 0)) && tag="[${IT_ROLE[$i]}] "
  case ${IT_KIND[$i]} in
    keep | existing) printf '%s%s (%s, %s) -> %s' "$tag" "${IT_DEV[$i]}" "${IT_FS[$i]}" "$(kind_desc "${IT_KIND[$i]}")" "${IT_MOUNT[$i]:-its own mountpoints}" ;;
    *) printf "%s%s '%s' on %s-> %s" "$tag" "$(kind_desc "${IT_KIND[$i]}")" "${IT_NAME[$i]}" "$disks" "${IT_MOUNT[$i]}" ;;
  esac
}

add_item() { # add_item KIND DISKS NAME MOUNT CFG DEV FS ROLE
  IT_KIND+=("$1") IT_DISKS+=("$2") IT_NAME+=("$3") IT_MOUNT+=("$4") IT_CFG+=("$5") IT_DEV+=("$6") IT_FS+=("$7") IT_ROLE+=("${8:-config}")
  log "planned: $(item_desc $((${#IT_KIND[@]} - 1)))"
}

remove_item() {
  local -a opts=()
  local i choice
  for i in "${!IT_KIND[@]}"; do opts+=("$((i + 1)). $(item_desc "$i")|$i"); done
  choice=$(gum choose --header "Remove which?" --label-delimiter "|" "${opts[@]}") || return 0
  [[ -z $choice ]] && return 0
  unset 'IT_KIND[choice]' 'IT_DISKS[choice]' 'IT_NAME[choice]' 'IT_MOUNT[choice]' 'IT_CFG[choice]' 'IT_DEV[choice]' 'IT_FS[choice]' 'IT_ROLE[choice]'
  IT_KIND=("${IT_KIND[@]}") IT_DISKS=("${IT_DISKS[@]}") IT_NAME=("${IT_NAME[@]}") IT_MOUNT=("${IT_MOUNT[@]}")
  IT_CFG=("${IT_CFG[@]}") IT_DEV=("${IT_DEV[@]}") IT_FS=("${IT_FS[@]}") IT_ROLE=("${IT_ROLE[@]}")
}

used_names() {
  printf '%s\n' "$ROOT_LABEL" "$BOOT_LABEL" "$SWAP_LABEL" "${IT_NAME[@]}"
}

used_mounts() {
  jq -r '.fileSystems[].mountPoint' <<<"$INFO"
  local i
  for i in "${!IT_KIND[@]}"; do
    ((IT_CFG[i] < 0)) && [[ -n ${IT_MOUNT[$i]} ]] && printf '%s\n' "${IT_MOUNT[$i]}"
  done
  return 0
}

prompt_name() { # prompt_name KIND DEFAULT -> a valid, unused label / pool name
  local kind=$1 def=$2 v max=255 what="Label"
  case $kind in
    xfs) max=12 ;;
    ext4) max=16 ;;
    zfs-*) what="Pool name" ;;
  esac
  while true; do
    v=$(prompt "$what for this storage (max $max chars; letters, digits, - and _)" "$def" "$def")
    if [[ $kind == zfs-* ]]; then
      [[ $v =~ ^[A-Za-z][A-Za-z0-9_.-]*$ && ! $v =~ ^(mirror|raidz|draid|spare|log|cache|special) ]] ||
        { warn >&2 "Pool names start with a letter, use letters, digits, - _ . and can't be a vdev keyword."; continue; }
    else
      [[ $v =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] || { warn >&2 "Use letters, digits, - and _ only."; continue; }
    fi
    ((${#v} <= max)) || { warn >&2 "$what is too long for $(kind_fs "$kind") (max $max)."; continue; }
    if used_names | grep -qxF "$v"; then warn >&2 "'$v' is already used."; continue; fi
    printf '%s\n' "$v"
    return 0
  done
}

# The host's storage paths from settings (snowcone defaults for non-snowcone configs)
media_path() { jq -r '.settings.system.storage.media.path // "/nas"' <<<"$INFO"; }
downloads_path() { jq -r '.settings.system.storage.downloads.path // "/nas/downloads"' <<<"$INFO"; }

suggest_mount() { # suggest_mount ROLE NAME -> first free sensible mount point
  local role=$1 name=${2:-data} c
  local -a candidates
  case $role in
    media) candidates=("$(media_path)" /nas "/mnt/$name") ;;
    downloads) candidates=("$(downloads_path)" /cache "/mnt/$name") ;;
    *) candidates=("/mnt/$name") ;;
  esac
  for c in "${candidates[@]}"; do
    [[ -n $c && $c != null && $c != / ]] || continue
    used_mounts | grep -qxF "$c" || { echo "$c"; return 0; }
  done
  echo "/mnt/$name-$RANDOM" # everything above taken; still a valid, unique default
}

prompt_mount() { # prompt_mount DEFAULT -> valid, unused mount point
  local v header
  header="Mount point  e.g. media: $(media_path)   downloads: $(downloads_path) or /cache   other: /mnt/backup"
  while true; do
    v=$(prompt "$header" "$1" "$1")
    v=${v%/}
    [[ $v =~ ^/[A-Za-z0-9._/-]+$ ]] || { warn >&2 "Use an absolute path like /nas (no spaces)."; continue; }
    if [[ $v =~ ^/(boot|nix|etc|usr|proc|sys|dev|run|bin|sbin|lib|lib64|var|tmp|root)(/|$) && ! $v =~ ^/var/lib/. ]]; then
      warn >&2 "$v is part of the OS; pick something like /nas or /mnt/cache."
      continue
    fi
    if used_mounts | grep -qxF "$v"; then warn >&2 "$v is already used."; continue; fi
    printf '%s\n' "$v"
    return 0
  done
}

pick_disks() { # pick_disks HEADER MIN [single] -> chosen disk paths, one per line; 1 if not enough
  local header=$1 min=$2 single=${3:-} sel n
  local -a lines
  mapfile -t lines < <(free_disk_lines)
  if ((${#lines[@]} < min)); then
    warn >&2 "Needs at least $min free disk(s); ${#lines[@]} left."
    sleep 2
    return 1
  fi
  if [[ $single == single ]]; then
    sel=$(gum choose --header "$header" "${lines[@]}") || return 1
    printf '%s\n' "${sel%% *}"
    return 0
  fi
  while true; do
    sel=$(gum choose --no-limit --header "$header  (space/x = select, enter = done)" \
      --cursor-prefix ">[ ] " --unselected-prefix " [ ] " --selected-prefix " [x] " "${lines[@]}") || return 1
    n=$(grep -c . <<<"$sel" || true)
    if ((n >= min)); then
      awk '{print $1}' <<<"$sel"
      return 0
    fi
    warn >&2 "Select at least $min disk(s) - you selected $n."
  done
}

confirm_disk_wipe_preview() { # show what's on disks about to be planned for erasing
  local d
  for d in "$@"; do dim "$(describe_disk_contents "$d")"; done
}

size_mismatch_warning() {
  local d s min=0 max=0
  for d in "$@"; do
    s=$(disk_bytes "$d")
    ((min == 0 || s < min)) && min=$s
    ((s > max)) && max=$s
  done
  if ((max > min + min / 20)); then
    warn "Disk sizes differ ($(human "$min") to $(human "$max")); a mirror/raidz only uses $(human "$min") of each disk."
  fi
  return 0
}

# Existing filesystems on non-system disks (one per filesystem, members of a pool/raid deduped)
keep_candidates() { # keep_candidates [ROLE] -> adoptable filesystems on non-system disks, one per line
  local role=${1:-other} types='btrfs|xfs|ext4|ntfs|exfat|vfat|zfs_member'
  # settings.nix storage slots take the schema's filesystems; zfs pools mount themselves, so "other" only
  [[ $role == media || $role == downloads ]] && types='btrfs|xfs|ext4|ntfs|exfat'
  lsblk -J -b -p -o NAME,TYPE,FSTYPE,LABEL,UUID,SIZE,PKNAME | jq -r --arg sys "$SYS_DISK" --arg live "$LIVE_DISK" --arg types "^($types)$" '
    def h: if . >= 1099511627776 then "\(. / 1099511627776 * 10 | floor / 10)T"
           else "\(. / 1073741824 * 10 | floor / 10)G" end;
    [.blockdevices[] | ., (.children // [])[] ]
    | map(select(.fstype != null and (.fstype | test($types)) and .uuid != null))
    | map(select((.pkname // .name) != $sys and (.pkname // .name) != $live and .name != $sys))
    | unique_by(.uuid)[]
    | "\(.name)  \(.size | h)  \(.fstype)  \(if .label then "label=\(.label)" else "uuid=\(.uuid)" end)"
      + (if .fstype == "ntfs" or .fstype == "exfat" or .fstype == "vfat" then "  (no Linux permissions)" else "" end)'
}

reserve_disks_for() { # disks holding any member of the filesystem on DEV (same UUID)
  local uuid
  uuid=$(lsblk -no UUID "$1" 2>/dev/null | head -n1)
  if [[ -n $uuid ]]; then
    lsblk -J -p -o NAME,UUID,PKNAME | jq -r --arg u "$uuid" '
      [.blockdevices[] | ., (.children // [])[]] | map(select(.uuid == $u)) | .[] | (.pkname // .name)' | sort -u | paste -sd' '
  else
    parent_disk "$1"
  fi
}

add_keep() { # add_keep ROLE
  local role=$1 choice dev fs label mount l
  local -a lines=()
  while read -r l; do
    [[ -n $l ]] && ! disk_in_use "$(parent_disk "${l%% *}")" && lines+=("$l")
  done < <(keep_candidates "$role")
  if ((${#lines[@]} == 0)); then
    warn "No usable existing filesystems on the remaining disks."
    [[ $role != other ]] && dim "($role storage can be btrfs, xfs, ext4, ntfs or exfat; ZFS pools can be kept as 'Other'.)"
    sleep 3
    return 1
  fi
  choice=$(gum choose --header "Which filesystem should be kept as-is?" "${lines[@]}") || return 1
  dev=${choice%% *}
  fs=$(lsblk -no FSTYPE "$dev" | head -n1)
  label=$(lsblk -no LABEL "$dev" | head -n1)
  if [[ $fs == zfs_member ]]; then # label is the pool name; ZFS mounts it itself
    add_item keep "$(reserve_disks_for "$dev")" "$label" "" -1 "$dev" zfs other
    return 0
  fi
  # Only reference it by label when the label is path-safe and unique; else by UUID
  if [[ ! $label =~ ^[A-Za-z0-9_.-]+$ ]] || (($(blkid -c /dev/null -o device -t LABEL="$label" 2>/dev/null | wc -l) > 1)); then
    label=""
  fi

  banner 4 "Data disks"
  info "Keeping $dev ($fs) as-is"
  dim "$(describe_disk_contents "$dev")"
  echo
  if [[ $fs =~ ^(ntfs|exfat|vfat)$ ]]; then
    warn "$fs can't store Linux owners or permissions. snowcone mounts it as the built-in user and the media group so the media apps can use it."
    warn "It also recovers poorly from crashes or power cuts (Linux has no full repair tool for it). Good for bringing data over; move it to btrfs, xfs or ZFS when you can."
    if [[ $fs == ntfs ]] && command -v ntfsfix >/dev/null && ntfsfix -n "$dev" 2>&1 | grep -qiE 'unclean|hibernat|dirty'; then
      err "This NTFS volume is marked dirty (Windows Fast Startup / hibernation, or an unclean unplug). Linux will refuse to mount it read-write."
      dim "Fix: boot Windows and shut down fully (Shift + Shut down), or run 'ntfsfix $dev' after install."
    fi
    echo
    gum confirm "Keep it anyway?" || return 1
  fi
  mount=$(prompt_mount "$(suggest_mount "$role" "${label:-data}")")
  add_item keep "$(reserve_disks_for "$dev")" "$label" "$mount" -1 "$dev" "$fs" "$role"
}

add_storage() {
  local target=-1 i choice kind min name mount n=0 d sel def role=config
  local -a topts=() kinds=() disks=() menu=() ropts=()

  # What is it for: a filesystem the config declares, or something new?
  for i in "${!DATA_GROUPS[@]}"; do
    group_planned "$i" || topts+=("For the config: $(group_desc "$i")|$i")
  done
  if ((${#topts[@]})); then
    choice=$(gum choose --header "What is this storage for?" --label-delimiter "|" \
      "${topts[@]}" "New storage (not in the config yet - you'll get a snippet to add)|-1") || return 1
    target=$choice
  fi

  local g="" fs="" gname="" dev=""
  if ((target >= 0)); then
    g=${DATA_GROUPS[$target]}
    fs=$(jq -r .fsType <<<"$g")
    gname=$(jq -r '.name // empty' <<<"$g")
    dev=$(jq -r .device <<<"$g")
    if [[ $fs == zfs ]]; then
      if command -v zpool >/dev/null && zpool import 2>/dev/null | grep -qE "^\s*pool: $gname\$"; then kinds+=(existing); fi
      kinds+=(zfs-mirror zfs-raidz1 zfs-raidz2)
    else
      [[ -e $dev ]] && kinds+=(existing)
      if [[ -n $gname ]]; then
        case $fs in
          btrfs) kinds+=(btrfs btrfs-raid1) ;;
          xfs) ((${#gname} <= 12)) && kinds+=(xfs) ;;
          ext4) ((${#gname} <= 16)) && kinds+=(ext4) ;;
        esac
      fi
    fi
    if ((${#kinds[@]} == 0)); then
      warn "The installer can't create this one ($fs on $dev) - it needs a /dev/disk/by-label/ device with btrfs, xfs or ext4, or a zfs pool. Set it up by hand later."
      sleep 3
      return 1
    fi
  else
    # New storage: media / downloads go into settings.nix, anything else into hardware.nix
    role_taken media || ropts+=("Media library     -> settings.nix system.storage.media|media")
    role_taken downloads || ropts+=("Download cache    -> settings.nix system.storage.downloads|downloads")
    ropts+=("Other (backups, extra space) -> hardware.nix fileSystems|other")
    role=$(gum choose --header "What will this storage hold?" --label-delimiter "|" "${ropts[@]}") || return 1
    case $role in
      media) kinds=(btrfs btrfs-raid1 zfs-mirror zfs-raidz1 zfs-raidz2 xfs keep) ;;
      downloads) kinds=(xfs btrfs keep) ;;
      *) kinds=(btrfs xfs btrfs-raid1 zfs-mirror zfs-raidz1 zfs-raidz2 keep) ;;
    esac
  fi

  for kind in "${kinds[@]}"; do menu+=("$(kind_menu "$kind")"); done
  kind=$(gum choose --header "What kind of storage?" --label-delimiter "|" "${menu[@]}") || return 1

  case $kind in
    keep)
      add_keep "$role"
      return
      ;;
    existing)
      local mounts
      mounts=$(jq -r '.mounts | join(", ")' <<<"$g")
      if [[ $fs == zfs ]]; then
        add_item existing "" "$dev" "$mounts" "$target" "pool $dev" zfs
      elif [[ $(parent_disk "$dev") == "$SYS_DISK" ]]; then
        warn "$dev is on the system disk, which gets erased."
        sleep 3
        return 1
      else
        add_item existing "$(reserve_disks_for "$dev")" "" "$mounts" "$target" "$(readlink -f "$dev")" "$fs"
      fi
      return 0
      ;;
  esac

  min=$(kind_min_disks "$kind")
  if ((min == 1)) && [[ $role == other ]]; then
    # Extra single disks: format several in one go, each its own filesystem
    sel=$(pick_disks "Disks to format as $kind (each becomes its own filesystem)" 1) || return 1
    mapfile -t disks <<<"$sel"
    for d in "${disks[@]}"; do
      n=$((n + 1))
      banner 4 "Data disks"
      info "$d  ($(human "$(disk_bytes "$d")")) -> $(kind_desc "$kind")   [$n of ${#disks[@]}]"
      confirm_disk_wipe_preview "$d"
      echo
      def=data
      ((${#disks[@]} > 1)) && def="$def$n"
      name=$(prompt_name "$kind" "$def")
      mount=$(prompt_mount "$(suggest_mount other "$name")")
      add_item "$kind" "$d" "$name" "$mount" -1 "" "$(kind_fs "$kind")" other
    done
    return 0
  fi

  if ((min == 1)); then
    local what="the $role storage"
    ((target >= 0)) && what=$(group_desc "$target")
    sel=$(pick_disks "Disk for $what" 1 single) || return 1
  else
    sel=$(pick_disks "Disks for the $(kind_desc "$kind") (at least $min)" "$min") || return 1
  fi
  mapfile -t disks <<<"$sel"

  banner 4 "Data disks"
  info "$(kind_desc "$kind") on ${disks[*]}: about $(human "$(usable_bytes "$kind" "${disks[@]}")") usable"
  ((min > 1)) && size_mismatch_warning "${disks[@]}"
  confirm_disk_wipe_preview "${disks[@]}"
  echo
  if ((target >= 0)); then
    name=$gname
    mount=$(jq -r '.mounts | join(", ")' <<<"$g")
    gum confirm "Use these disks for $mount? (erased at install)" || return 1
  else
    case $role in
      media) def=media ;;
      downloads) def=cache ;;
      *) def=data ;;
    esac
    [[ $kind == zfs-* ]] && def=tank
    name=$(prompt_name "$kind" "$def")
    mount=$(prompt_mount "$(suggest_mount "$role" "$name")")
  fi
  add_item "$kind" "${disks[*]}" "$name" "$mount" "$target" "" "$(kind_fs "$kind")" "$role"
}

render_storage_status() {
  local i j planned l new=0
  if ((${#DATA_GROUPS[@]})); then
    echo "The config mounts:"
    for i in "${!DATA_GROUPS[@]}"; do
      planned=""
      for j in "${!IT_KIND[@]}"; do ((IT_CFG[j] == i)) && planned=$(item_desc "$j"); done
      echo "  $(group_desc "$i")"
      if [[ -n $planned ]]; then
        echo "     -> $planned"
      elif jq -e .nofail <<<"${DATA_GROUPS[$i]}" >/dev/null; then
        echo "     -> NOT SET UP (has nofail: the system boots without it)"
      else
        echo "     -> NOT SET UP (no nofail: boot stops until it exists!)"
      fi
    done
  else
    echo "The config gives media and downloads no disks of their own:"
    echo "  media $(media_path), downloads $(downloads_path) - folders on the system disk"
  fi
  echo
  for i in "${!IT_KIND[@]}"; do ((IT_CFG[i] < 0)) && new=1; done
  if ((new)); then
    echo "New storage (you'll get settings.nix / hardware.nix lines for these):"
    for i in "${!IT_KIND[@]}"; do ((IT_CFG[i] < 0)) && echo "  $(item_desc "$i")"; done
    echo
  fi
  echo "Free disks:"
  l=$(free_disk_lines)
  if [[ -n $l ]]; then printf "  %s\n" "${l//$'\n'/$'\n  '}"; else echo "  (none)"; fi
}

unsatisfied_ok() { # warn about config storage left unplanned / zfs prerequisites; 0 = carry on
  local i bad=0 msgs=0
  for i in "${!DATA_GROUPS[@]}"; do
    group_planned "$i" && continue
    jq -e .nofail <<<"${DATA_GROUPS[$i]}" >/dev/null || bad=1
  done
  if ((bad)); then
    warn "Some filesystems the config mounts without 'nofail' aren't set up. The installed system will stop in emergency mode at boot until they exist."
    msgs=1
  fi
  if zfs_needed_for_config && ! jq -e '.zfs.enabled and .zfs.hostId != null' <<<"$INFO" >/dev/null; then
    warn "The config mounts ZFS datasets but doesn't enable ZFS (boot.supportedFilesystems) and/or set networking.hostId. Add both to the config or the pool won't import."
    msgs=1
  fi
  ((msgs)) || return 0
  gum confirm --default=false "Continue anyway?"
}

plan_storage() {
  local -a opts
  while true; do
    banner 4 "Data disks"
    panel "$C_BLUE" "$(render_storage_status)"
    echo
    opts=()
    [[ -n $(free_disk_lines) || -n $(keep_candidates) ]] && opts+=("Add storage")
    ((${#IT_KIND[@]})) && opts+=("Remove planned storage")
    opts+=("Done")
    case $(pick "Data disks" "${opts[@]}") in
      Add*) add_storage || true ;;
      Remove*) remove_item ;;
      Done) unsatisfied_ok && return 0 ;;
    esac
  done
}

zfs_needed_for_config() { # 0 if a planned item creates/uses zfs for the config itself
  local i
  for i in "${!IT_KIND[@]}"; do ((IT_CFG[i] >= 0)) && [[ ${IT_FS[$i]} == zfs ]] && return 0; done
  return 1
}

step_disks() { # returns 1 to go back to repo selection
  find_live_disk
  read_layout || return 1
  pick_system_disk
  plan_storage
}

# Nix for storage the config doesn't know about yet - goes into the host's hardware.nix
role_taken() { # role_taken media|downloads : the config already gives it a disk, or one is planned
  local i
  jq -e --arg r "$1" '.settings.system.storage[$r].device != null' <<<"$INFO" >/dev/null 2>&1 && return 0
  for i in "${!IT_ROLE[@]}"; do [[ ${IT_ROLE[$i]} == "$1" ]] && return 0; done
  return 1
}

item_source() { # what the config should mount for planned item I
  local i=$1
  if [[ ${IT_FS[$i]} == zfs ]]; then
    echo "${IT_NAME[$i]}"
  elif [[ -n ${IT_NAME[$i]} ]]; then
    echo "/dev/disk/by-label/${IT_NAME[$i]}"
  else
    echo "/dev/disk/by-uuid/$(lsblk -no UUID "${IT_DEV[$i]}" 2>/dev/null | head -n1)"
  fi
}

new_zfs_planned() {
  local i
  for i in "${!IT_KIND[@]}"; do ((IT_CFG[i] < 0)) && [[ ${IT_FS[$i]} == zfs ]] && return 0; done
  return 1
}

# settings.nix lines for new media/download storage (and hostId for any new zfs)
settings_snippet() {
  local i r roles=() need_hostid=0
  for i in "${!IT_KIND[@]}"; do
    ((IT_CFG[i] < 0)) && [[ ${IT_ROLE[$i]} == media || ${IT_ROLE[$i]} == downloads ]] && roles+=("$i")
  done
  new_zfs_planned && jq -e '.zfs.hostId == null' <<<"$INFO" >/dev/null && need_hostid=1
  ((${#roles[@]} || need_hostid)) || return 0
  echo "# settings.nix - add inside \`system = { ... };\`"
  echo "# (snowcone-install, $HOST, $(date +%F))"
  ((need_hostid)) && echo "hostId = \"$HOSTID\"; # required by ZFS; keep it once pools are imported"
  if ((${#roles[@]})); then
    echo "storage = {"
    for i in "${roles[@]}"; do
      r=${IT_ROLE[$i]}
      echo "  $r = {"
      echo "    path = \"${IT_MOUNT[$i]}\";"
      echo "    device = { fsType = \"${IT_FS[$i]}\"; source = \"$(item_source "$i")\"; };"
      echo "  };"
    done
    echo "};"
  fi
  return 0
}

# hardware.nix module for new "other" storage, which has no settings.nix slot
hardware_snippet() {
  local i fs opts pools=() others=()
  for i in "${!IT_KIND[@]}"; do ((IT_CFG[i] < 0)) && [[ ${IT_ROLE[$i]} == other ]] && others+=("$i"); done
  ((${#others[@]})) || return 0
  echo "# hardware.nix - add to the host's hardware module"
  echo "{"
  for i in "${others[@]}"; do
    if [[ ${IT_FS[$i]} == zfs ]]; then
      pools+=("${IT_NAME[$i]}")
      continue
    fi
    fs=${IT_FS[$i]}
    case $fs in
      btrfs | xfs | ext4) opts='"nofail" "noatime"' ;;
      *) opts='"nofail" "uid=1000" "gid=100" "dmask=022" "fmask=133"' ;; # no Linux owners: give it to the built-in user
    esac
    [[ $fs == ntfs ]] && fs=ntfs3
    echo "  # $(item_desc "$i")"
    echo "  fileSystems.\"${IT_MOUNT[$i]}\" = {"
    echo "    device = \"$(item_source "$i")\";"
    echo "    fsType = \"$fs\";"
    echo "    options = [ $opts ];"
    echo "  };"
  done
  if ((${#pools[@]})); then
    echo "  # ZFS pools mount themselves at their own mountpoint (hostId comes from settings.nix)"
    echo "  boot.supportedFilesystems = [ \"zfs\" ];"
    echo "  boot.zfs.extraPools = [ $(printf '"%s" ' "${pools[@]}")];"
  fi
  echo "}"
}

storage_snippet() { # both snippets, for display
  local s h
  s=$(settings_snippet)
  h=$(hardware_snippet)
  [[ -n $s ]] && printf '%s\n' "$s"
  [[ -n $s && -n $h ]] && echo
  [[ -n $h ]] && printf '%s\n' "$h"
  return 0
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
  step_key
}

# ── 5b. agenix key ──────────────────────────────────────────────────────────
#
# agenix decrypts secrets at activation with a private key that has to already be on the
# machine, and a fresh install has none. So: make a key pair here, show the public key,
# let the user add it to their secrets and re-key/push, then re-fetch the repo and prove
# the new key decrypts every secret before any disk is touched.

# tmpfs: survives an installer restart (so a key already added to the repo isn't lost),
# gone on reboot. The private key never leaves the machine.
KEY_DIR=/run/snowcone-key
KEY=$KEY_DIR/id_ed25519
KEY_USE=0

age_identity() { jq -r '.age.identityPaths[0] // empty' <<<"$INFO"; }
age_secret_count() { jq -r '.age.secrets | length' <<<"$INFO"; }
key_owner() { if [[ $1 =~ ^/home/([^/]+)/ ]]; then echo "${BASH_REMATCH[1]}"; fi; } # /home/u/... -> u
key_fp() { ssh-keygen -lf "$KEY.pub" | awk '{print $2}'; }

make_key() {
  local id=$1 owner
  owner=$(key_owner "$id")
  install -d -m 700 "$KEY_DIR"
  rm -f "$KEY" "$KEY.pub"
  # No passphrase: agenix has to read it unattended at boot
  ssh-keygen -q -t ed25519 -N "" -C "${owner:-root}@$(jq -r .hostName <<<"$INFO")" -f "$KEY"
  log "agenix key created: $(key_fp) $(<"$KEY.pub")"
}

show_pubkey() {
  local pub
  pub=$(<"$KEY.pub")
  banner 5 "agenix key"
  info "Public key for $HOST. Add it to the recipients of this host's secrets in your" \
    "repo (secrets.nix), re-key them (agenix -r), and push:"
  echo
  printf '%s\n' "$pub" # unboxed, so it copies cleanly from an SSH session
  echo
  if [[ -z ${SSH_CONNECTION:-} ]]; then
    dim "On the console? Scan it with a phone, or SSH in and run: cat $KEY.pub"
    qrencode -t ANSIUTF8 -m 1 "$pub" 2>>"$SC_LOG" || true
  fi
  dim "Fingerprint: $(key_fp)"
  echo
}

step_key() {
  local id n owner choice
  KEY_USE=0
  RECHECK_LAYOUT_CHANGED=0
  id=$(age_identity)
  [[ -n $id ]] || return 0 # config doesn't use agenix
  n=$(age_secret_count)
  owner=$(key_owner "$id")
  echo
  if ((n > 0)); then
    info "This config has $n agenix secret(s): $(jq -r '.age.secrets | join(", ")' <<<"$INFO")"
  else
    info "This config uses agenix but has no secrets yet."
  fi
  dim "They're decrypted at boot with the private key at $id, which a new machine doesn't have."

  if [[ -f $KEY && -f $KEY.pub ]]; then
    choice=$(pick "A key from an earlier run is still here ($(key_fp)). Use it?" \
      "Use that key" "Create a new key" "No key, I'll put one there myself")
  elif ((n > 0)); then
    choice=$(pick "Create an SSH key pair${owner:+ for $owner} so this machine can decrypt them?" \
      "Create a new key" "No key, I'll put one there myself")
  else
    choice=$(pick "Create an SSH key pair${owner:+ for $owner} now, for secrets you add later?" \
      "No key, I'll put one there myself" "Create a new key")
  fi
  case $choice in
    No*)
      ((n > 0)) && warn "Without $id the secrets won't decrypt and the services using them won't start."
      return 0
      ;;
    Create*) make_key "$id" ;;
  esac
  KEY_USE=1
  step_recheck
}

# The parts of INFO the disk plan was built from
layout_of() { jq -cS '{fileSystems, swapDevices, zfs}' <<<"$1"; }

# Re-fetch the repo (the user just pushed the re-keyed secrets), re-evaluate the system and
# test-decrypt every secret with the new key. Loops until the user is happy.
# Sets RECHECK_LAYOUT_CHANGED=1 when the new revision changes the disk layout.
RECHECK_LAYOUT_CHANGED=0

step_recheck() {
  local tmp old_rev=$REV new_info name file failed total choice
  RECHECK_LAYOUT_CHANGED=0
  tmp=$(mktemp -d)
  show_pubkey
  pick "Press enter once you've pushed the re-keyed secrets" "Check the repo" >/dev/null

  while true; do
    banner 5 "Check the repo"
    failed=0
    if ! capture "$tmp/meta.json" "Fetching $FLAKE again..." \
      nix "${NIXF[@]}" flake metadata --refresh --json "$FLAKE"; then
      err "Couldn't fetch '$FLAKE'."
      log_tail 6
      failed=1
    else
      LOCKED=$(jq -r '.url // .resolvedUrl' "$tmp/meta.json")
      REV=$(jq -r '.locked.rev // .revision // .locked.narHash // "unknown"' "$tmp/meta.json")
      if [[ $REV == "$old_rev" ]]; then
        warn "No new commits yet (still rev ${REV:0:12})."
      else
        ok "New revision ${REV:0:12}"
      fi

      if ! capture "$tmp/info.json" "Reading $HOST's configuration..." \
        nix "${NIXF[@]}" eval --json "$LOCKED#nixosConfigurations.\"$HOST\"" --apply "$INFO_EXPR"; then
        err "Couldn't evaluate host '$HOST' at this revision."
        log_tail 8
        failed=1
      else
        new_info=$(<"$tmp/info.json")
        if [[ $(layout_of "$new_info") != $(layout_of "$INFO") ]]; then
          RECHECK_LAYOUT_CHANGED=1
        fi
        INFO=$new_info
      fi
    fi

    if ((!failed)) && ! capture "$tmp/drv" "Evaluating the full system..." \
      nix "${NIXF[@]}" eval --raw "$LOCKED#nixosConfigurations.\"$HOST\".config.system.build.toplevel.drvPath"; then
      err "The config failed to evaluate."
      log_tail 12
      failed=1
    elif ((!failed)); then
      ok "Configuration evaluates cleanly"
    fi

    # The real test: can the new key open what the machine will need at boot?
    # shellcheck disable=SC2016 # ${v.file} is Nix, not shell
    if ((!failed)) && ! capture "$tmp/secrets.json" "Locating secrets..." \
      nix "${NIXF[@]}" eval --json "$LOCKED#nixosConfigurations.\"$HOST\".config.age.secrets" \
      --apply 's: builtins.mapAttrs (n: v: "${v.file}") s'; then
      err "Couldn't read the config's age.secrets."
      log_tail 6
      failed=1
    elif ((!failed)); then
      total=0
      while IFS=$'\t' read -r name file; do
        total=$((total + 1))
        if age -d -i "$KEY" -o /dev/null "$file" 2>>"$SC_LOG"; then
          ok "Decrypts: $name"
        else
          err "Can't decrypt with the new key: $name"
          failed=1
        fi
      done < <(jq -r 'to_entries[] | "\(.key)\t\(.value)"' "$tmp/secrets.json")
      ((total == 0)) && dim "No secrets to test yet."
    fi

    echo
    if ((RECHECK_LAYOUT_CHANGED)); then
      warn "This revision changes the disks the config expects. You'll pick disks again next."
    fi
    if ((failed)); then
      choice=$(pick "Not ready yet." "Check again" "Show the public key again" \
        "Continue anyway (failed secrets won't work)" "Quit")
    else
      choice=$(pick "All good." "Continue" "Check again" "Show the public key again" "Quit")
    fi
    case $choice in
      Continue*) break ;;
      Show*)
        show_pubkey
        pick "Press enter to check again" "Check the repo" >/dev/null
        ;;
      Quit) exit 1 ;;
    esac
  done
  rm -rf "$tmp"
}

# Put the key where the config looks for it, before nixos-install activates the system
install_key() {
  local id dir
  ((KEY_USE)) || return 0
  id=$(age_identity)
  dir=$(dirname "$id")
  echo
  info "Installing the agenix key at $id"
  step "Creating $dir" install -d -m 700 "$MNT$dir"
  step "Copying the private key" install -m 600 "$KEY" "$MNT$id"
  step "Copying the public key" install -m 644 "$KEY.pub" "$MNT$id.pub"
}

# After nixos-install the user exists; hand them their home and key
own_key() {
  local id owner ids
  ((KEY_USE)) || return 0
  id=$(age_identity)
  owner=$(key_owner "$id")
  [[ -n $owner ]] || return 0 # e.g. /etc/ssh/...: stays root's
  ((DRY_RUN)) && { dim "  [dry-run] chown -R $owner /home/$owner"; return 0; }
  ids=$(awk -F: -v u="$owner" '$1 == u { print $3 ":" $4 }' "$MNT/etc/passwd")
  if [[ -z $ids ]]; then
    warn "User '$owner' isn't in the new system's /etc/passwd; $id is still owned by root."
    return 0
  fi
  step "Giving $owner their home folder and key" chown -R "$ids" "$MNT/home/$owner"
}

# ── 6. summary ──────────────────────────────────────────────────────────────

wipe_list() { # every disk that will be erased
  local i d
  echo "$SYS_DISK"
  for i in "${!IT_KIND[@]}"; do
    [[ ${IT_KIND[$i]} == keep || ${IT_KIND[$i]} == existing ]] && continue
    for d in ${IT_DISKS[$i]}; do echo "$d"; done
  done
  return 0
}

labels_to_create() {
  local i
  echo "$ROOT_LABEL"
  echo "$BOOT_LABEL"
  [[ -n $SWAP_LABEL ]] && echo "$SWAP_LABEL"
  for i in "${!IT_KIND[@]}"; do
    case ${IT_KIND[$i]} in btrfs | xfs | ext4 | btrfs-raid1) echo "${IT_NAME[$i]}" ;; esac
  done
  return 0
}

# The installed system must reach its root disk from the initrd. The live CD carries every
# driver, so a config missing e.g. virtio_blk installs fine and then hangs on first boot.
initrd_driver_warning() {
  local need=""
  case ${SYS_DISK#/dev/} in
    vd*) need=virtio_blk ;;
    nvme*) need=nvme ;;
    sd*)
      case $(lsblk -dno TRAN "$SYS_DISK" 2>/dev/null) in
        sata) need=ahci ;;
        usb) need=usb_storage ;;
      esac
      ;;
  esac
  [[ -n $need ]] || return 0
  jq -e --arg m "$need" '.initrdModules | index($m) != null' <<<"$INFO" >/dev/null && return 0
  warn "The system disk ($SYS_DISK) needs the '$need' driver to boot, but $HOST's config doesn't include it in boot.initrd.availableKernelModules. The installed system will likely stop in emergency mode waiting for its root disk. Add \"$need\" to the host's hardware config (or update snowcone) before installing."
}


# Labels/pools we create that also exist on disks we are NOT wiping -> ambiguous on boot
duplicate_label_warnings() {
  local lbl dev wipes i
  wipes=$(wipe_list)
  while read -r lbl; do
    while read -r dev; do
      [[ -z $dev ]] && continue
      grep -qxF "$(parent_disk "$dev")" <<<"$wipes" && continue
      warn "Label '$lbl' already exists on $dev, which isn't being erased. Two disks with the same label means the wrong one may be mounted. Wipe or relabel it first."
    done < <(blkid -c /dev/null -o device -t LABEL="$lbl" 2>/dev/null || true)
  done < <(labels_to_create)
  command -v zpool >/dev/null || return 0
  for i in "${!IT_KIND[@]}"; do
    [[ ${IT_KIND[$i]} == zfs-* ]] || continue
    if zpool import 2>/dev/null | grep -qE "^\s*pool: ${IT_NAME[$i]}\$"; then
      warn "A ZFS pool named '${IT_NAME[$i]}' already exists on this machine's disks. If those disks aren't the ones being erased, pick another pool name."
    fi
  done
}

render_summary() {
  local i d mp sv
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

    for i in "${!IT_KIND[@]}"; do
      echo
      case ${IT_KIND[$i]} in
        keep | existing)
          echo "DATA - keep ${IT_DEV[$i]} as-is -> ${IT_MOUNT[$i]:-its own mountpoints}"
          ;;
        *)
          echo "DATA - $(kind_desc "${IT_KIND[$i]}") '${IT_NAME[$i]}' -> ${IT_MOUNT[$i]}"
          # shellcheck disable=SC2086 # word-split the disk list on purpose
          echo "  about $(human "$(usable_bytes "${IT_KIND[$i]}" ${IT_DISKS[$i]})") usable; WILL ERASE:"
          for d in ${IT_DISKS[$i]}; do echo "    $d  $(human "$(disk_bytes "$d")")  $(lsblk -dno MODEL "$d" 2>/dev/null)"; done
          ;;
      esac
      if ((IT_CFG[i] < 0)); then
        case ${IT_ROLE[$i]} in
          other) echo "  (new - add the hardware.nix snippet to the config)" ;;
          *) echo "  (new - add the settings.nix lines: system.storage.${IT_ROLE[$i]})" ;;
        esac
      fi
    done
    for i in "${!DATA_GROUPS[@]}"; do
      group_planned "$i" || { echo; echo "DATA - $(group_desc "$i"): NOT set up"; }
    done
    if ((${#DATA_GROUPS[@]} == 0 && ${#IT_KIND[@]} == 0)); then
      echo
      echo "No data disks; media will be stored on the system disk."
    fi
    echo
    ((KEY_USE)) && kv "agenix key" "$(key_fp) -> $(age_identity)"
    kv "Reboot after" "$( ((AUTO_REBOOT)) && echo yes || echo "no - you'll be asked")"
  }
}

step_summary() { # returns 0 = go, 1 = change data disks, 2 = start over, 3 = change all disks
  local d answer snippet
  banner 6 "Summary"
  panel "$C_WARN" "$(render_summary)"
  duplicate_label_warnings
  initrd_driver_warning
  snippet=$(storage_snippet)
  if [[ -n $snippet ]]; then
    echo
    info "Config for the new storage (also saved under /etc/snowcone/ on the new system):"
    panel "$C_DIM" "$snippet"
  fi
  echo
  info "Current contents of the disks that will be erased:"
  while read -r d; do
    dim "$(describe_disk_contents "$d")"
  done < <(wipe_list)
  echo
  case $(pick "Ready?" "Erase the disks above and install" "Change data disks" "Change system disk (resets data disks)" "Start over" "Quit") in
    "Change data disks") return 1 ;;
    Change*) return 3 ;;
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

single_partition() { # single_partition DISK NAME -> one partition spanning the disk
  wipe_disk "$1"
  step "Partitioning $1" sgdisk -n1:0:0 -t1:8300 -c1:"$2" "$1"
  settle "$1"
}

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

create_item() { # create_item INDEX
  local i=$1 kind=${IT_KIND[$1]} name=${IT_NAME[$1]} cfg=${IT_CFG[$1]} d ds
  local -a disks parts=() ids=() mopt=()
  read -ra disks <<<"${IT_DISKS[$i]}"
  [[ $kind == keep || $kind == existing ]] && return 0
  echo
  info "Creating $(kind_desc "$kind") '$name' on ${disks[*]}"
  case $kind in
    btrfs | xfs | ext4)
      single_partition "${disks[0]}" "$name"
      make_fs "$kind" "$name" "$(part "${disks[0]}" 1)"
      ((cfg >= 0)) && [[ $kind == btrfs ]] && make_subvols "$(part "${disks[0]}" 1)" "$(jq -r .device <<<"${DATA_GROUPS[$cfg]}")"
      ;;
    btrfs-raid1)
      for d in "${disks[@]}"; do
        single_partition "$d" "$name"
        parts+=("$(part "$d" 1)")
      done
      step "Creating btrfs raid1 '$name'" mkfs.btrfs -f -L "$name" -d raid1 -m raid1 "${parts[@]}"
      try btrfs device scan
      ((cfg >= 0)) && make_subvols "${parts[0]}" "$(jq -r .device <<<"${DATA_GROUPS[$cfg]}")"
      ;;
    zfs-*)
      for d in "${disks[@]}"; do
        wipe_disk "$d"
        ids+=("$(disk_by_id "$d")")
      done
      try udevadm settle
      # Config-managed datasets get legacy mounts (the config mounts them via fileSystems);
      # new pools mount themselves at the chosen mountpoint.
      # config datasets: legacy mounts made below; new media/downloads pools: mounted by the storage
      # component via fileSystems (legacy); "other" pools mount themselves at the chosen path
      if ((cfg >= 0)); then
        mopt=(-O mountpoint=none)
      elif [[ ${IT_ROLE[$i]} == other ]]; then
        mopt=(-m "${IT_MOUNT[$i]}")
      else
        mopt=(-m legacy)
      fi
      step "Creating ZFS pool '$name' (${kind#zfs-})" zpool create -f -R /run/snowcone-zfs \
        -o ashift=12 -O compression=lz4 -O atime=off -O xattr=sa -O acltype=posixacl \
        "${mopt[@]}" "$name" "${kind#zfs-}" "${ids[@]}"
      if ((cfg >= 0)); then
        while read -r ds; do
          if [[ $ds == "$name" ]]; then
            step "Setting $ds to legacy mount" zfs set mountpoint=legacy "$ds"
          else
            step "Creating dataset $ds" zfs create -p -o mountpoint=legacy "$ds"
          fi
        done < <(jq -r '.datasets[].ds' <<<"${DATA_GROUPS[$cfg]}")
      fi
      # Exported pools import cleanly on the installed system (different hostid)
      step "Exporting pool '$name'" zpool export "$name"
      ;;
  esac
  return 0
}

mount_plan() { # "mountpoint<TAB>device<TAB>subvol" for the OS filesystems, sorted parents first
  {
    subvols_for "$ROOT_DEV" | awk -F'\t' -v d="$ROOT_DEV" '{print $1 "\t" d "\t" $2}'
    printf '%s\t%s\t-\n' "$BOOT_MP" "$BOOT_DEV"
  } | sort -t$'\t' -k1,1
}

step_execute() {
  local i dev mp sv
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

  # Data storage
  for i in "${!IT_KIND[@]}"; do create_item "$i"; done
  try udevadm settle

  # Mount by the same device paths the config uses - proves the labels line up.
  # Data storage isn't needed for the install, so it stays unmounted.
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

  install_key
  run_install
  own_key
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
  local user i snippet s_snip h_snip dir=/etc/snowcone root=$MNT
  local -a saved=()
  user=$(jq -r '.users[0] // "root"' <<<"$INFO")
  snippet=$(storage_snippet)
  s_snip=$(settings_snippet)
  h_snip=$(hardware_snippet)
  if ((DRY_RUN)); then
    root="" dir=/tmp/snowcone-dry-run
  else
    mkdir -p "$MNT/var/log"
    cp "$SC_LOG" "$MNT/var/log/snowcone-install.log" 2>/dev/null || true
  fi
  if [[ -n $s_snip || -n $h_snip ]]; then
    mkdir -p "$root$dir"
    [[ -n $s_snip ]] && printf '%s\n' "$s_snip" >"$root$dir/settings-storage.nix" && saved+=("$dir/settings-storage.nix")
    [[ -n $h_snip ]] && printf '%s\n' "$h_snip" >"$root$dir/hardware-storage.nix" && saved+=("$dir/hardware-storage.nix")
  fi
  # Where this machine's config lives; nixos-refresh / nixos-stage build from it
  # unless the config sets system.autoUpgrade.repo
  mkdir -p "$root$dir"
  printf '# Flake this machine is built from (used by nixos-refresh / nixos-stage)\n%s\n' \
    "$FLAKE#$HOST" >"$root$dir/flake"
  echo
  if [[ -n $snippet ]]; then
    panel "$C_WARN" \
      "$(gum style --bold "Add your new storage to the config")" \
      "" \
      "The data disks you created aren't in $FLAKE#$HOST yet, so they won't" \
      "be mounted until you add these lines to the host's config and push:" \
      "" \
      "$snippet" \
      "" \
      "Saved on the new system as: ${saved[*]}"
  fi
  panel "$C_OK" \
    "$(gum style --bold "$HOST is installed.")" \
    "" \
    "Log in as '$user' with the password from the config, then change it with 'passwd'." \
    "$( ((KEY_USE)) && echo "agenix key: $(age_identity) (back it up, or re-key if the machine is rebuilt)")" \
    "Remove the install media before the machine restarts." \
    "Install log: /var/log/snowcone-install.log"

  if ((DRY_RUN)); then
    warn "Dry run finished - no disks were touched."
    return 0
  fi

  if ((AUTO_REBOOT)); then
    local wait=10
    [[ -n $snippet ]] && wait=60 # time to read the snippet
    for ((i = wait; i > 0; i--)); do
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

  welcome

  # One installer at a time: the console and an SSH session would otherwise fight over the
  # same disks. Taken after "Start", so an idle welcome screen doesn't block the other one.
  exec 9>/run/snowcone-install.lock
  if ! flock -n 9; then
    err "snowcone-install is already running (on the console or over SSH). Finish or quit that one first."
    exit 1
  fi

  : >"$SC_LOG"
  log "snowcone-install started (dry-run=$DRY_RUN)"

  preflight
  step_network

  local rc
  while true; do
    step_repo "$initial"
    initial="$FLAKE${HOST:+#$HOST}"
    step_review || continue
    step_disks || continue
    step_options
    # The re-checked revision expects different disks: plan them again
    if ((RECHECK_LAYOUT_CHANGED)); then step_disks || continue; fi
    while true; do
      rc=0
      step_summary || rc=$?
      ((rc == 1)) && { plan_storage; continue; }
      ((rc == 3)) && { step_disks || { rc=2; break; }; continue; }
      break
    done
    ((rc == 2)) && continue
    break
  done

  step_execute
  finish
}

main "$@"
