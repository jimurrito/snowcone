#!/usr/bin/env nix-shell
#!nix-shell -i bash -I nixpkgs=flake:nixpkgs -p qemu_kvm
# shellcheck shell=bash
#
# Boot the snowcone live CD in a UEFI QEMU VM with two blank disks, to test the installer.
#
#   scripts/test-installer-vm.sh            build a fresh ISO and boot it (keeps existing disks)
#   scripts/test-installer-vm.sh --wipe     same, but start from blank disks
#   scripts/test-installer-vm.sh --no-iso   boot the installed system from the disks only
#   scripts/test-installer-vm.sh --no-build reuse the last ISO instead of rebuilding
#   scripts/test-installer-vm.sh -- ARGS... pass extra arguments to qemu (e.g. -- -serial stdio)
#
# Disks (virtio, with serials so /dev/disk/by-id/ exists, like real hardware):
#   /dev/vda  system disk  (serial sc-system)
#   /dev/vdb  data disk 1  (serial sc-data1)
#   /dev/vdc  data disk 2  (serial sc-data2) ... one per VM_DATA_DISKS
#
# Environment overrides:
#   VM_DIR=<repo>/.vm   VM_MEM=4G   VM_CPUS=4   VM_SYS_SIZE=32G   VM_DATA_SIZE=32G
#   VM_DATA_DISKS=1     number of data disks (1-8); e.g. 2 for a mirror, 3+ for raidz1, 4+ for raidz2
#   VM_DISPLAY=         qemu -display backend (e.g. gtk, sdl, none); default: qemu's choice
#   VM_SSH_PORT=2222    host port forwarded to the guest's ssh (port 22)
#   VM_FWD=...          more forwards on 127.0.0.1, space-separated [udp:]HOST:GUEST (tcp unless udp:).
#                       Default: every snowcone service port (see DEFAULT_FWD below); guest ports
#                       under 1024 go to a high host port (80 -> 8880, 443 -> 8443, 53 -> 5300,
#                       445 -> 4445). A host port that's already taken is skipped with a warning.
#                       e.g. VM_FWD="8080:8080 8880:80"   VM_FWD="" forwards ssh only
#
# The installer only autostarts on tty1, so it runs in the VM window, not on a serial console.
#
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
VM_DIR=${VM_DIR:-$REPO/.vm}
VM_MEM=${VM_MEM:-4G}
VM_CPUS=${VM_CPUS:-4}
VM_SYS_SIZE=${VM_SYS_SIZE:-32G}
VM_DATA_SIZE=${VM_DATA_SIZE:-32G}
VM_DATA_DISKS=${VM_DATA_DISKS:-1}
VM_SSH_PORT=${VM_SSH_PORT:-2222}
DEFAULT_FWD=(
  8080:8080                 # qBittorrent WebUI
  8989:8989 7878:7878       # Sonarr, Radarr
  8686:8686 9696:9696       # Lidarr, Prowlarr
  5055:5055 8191:8191       # Seerr, FlareSolverr
  32400:32400 8181:8181     # Plex, Tautulli
  8096:8096                 # Jellyfin
  3000:3000                 # AdGuard Home web UI (apps.adguard.webPort)
  5300:53 udp:5300:53       # AdGuard Home DNS
  8880:80 8443:443          # nginx
  4445:445 5357:5357        # SMB, wsdd (Windows discovery itself is broadcast, so it can't cross NAT)
  2049:2049                 # NFSv4
)
VM_FWD=${VM_FWD-${DEFAULT_FWD[*]}}

WIPE=0 BUILD=1 USE_ISO=1
EXTRA=()
usage() { sed -n '4,30p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }
while (($#)); do
  case $1 in
    --wipe) WIPE=1 ;;
    --no-build) BUILD=0 ;;
    --no-iso) USE_ISO=0 BUILD=0 ;;
    -h | --help) usage; exit 0 ;;
    --) shift; EXTRA=("$@"); break ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

say() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

mkdir -p "$VM_DIR"
SYS_IMG=$VM_DIR/system.qcow2
[[ $VM_DATA_DISKS =~ ^[1-8]$ ]] || die "VM_DATA_DISKS must be 1-8 (got '$VM_DATA_DISKS')"
DATA_IMGS=()
for ((i = 1; i <= VM_DATA_DISKS; i++)); do DATA_IMGS+=("$VM_DIR/data$i.qcow2"); done
VARS=$VM_DIR/efi-vars.fd # per-VM UEFI variables, so boot entries survive reboots
ISO_LINK=$VM_DIR/iso

# ── ISO ─────────────────────────────────────────────────────────────────────
if ((BUILD)); then
  say "Building the live CD ISO (first build takes a while)"
  # Flakes only see git-tracked files; untracked installer files would be silently missing
  if untracked=$(git -C "$REPO" ls-files --others --exclude-standard -- installer components builders flake.nix) && [[ -n $untracked ]]; then
    die "untracked files won't be in the ISO - 'git add' them first:"$'\n'"$untracked"
  fi
  nix build --no-write-lock-file --out-link "$ISO_LINK" \
    "$REPO#nixosConfigurations.livecd.config.system.build.isoImage"
fi

ISO=""
if ((USE_ISO)); then
  [[ -e $ISO_LINK ]] || die "no ISO built yet - run without --no-build"
  ISO=$(find -L "$ISO_LINK/iso" -maxdepth 1 -name '*.iso' | head -n1)
  [[ -n $ISO ]] || die "no .iso found under $ISO_LINK/iso"
  say "ISO: $ISO"
fi

# ── disks + firmware ────────────────────────────────────────────────────────
if ((WIPE)); then
  say "Wiping VM disks and UEFI variables"
  rm -f "$SYS_IMG" "$VM_DIR"/data*.qcow2 "$VARS"
fi
[[ -e $SYS_IMG ]] || { say "Creating system disk ($VM_SYS_SIZE)"; qemu-img create -q -f qcow2 "$SYS_IMG" "$VM_SYS_SIZE"; }
for img in "${DATA_IMGS[@]}"; do
  [[ -e $img ]] || { say "Creating $(basename "$img") ($VM_DATA_SIZE)"; qemu-img create -q -f qcow2 "$img" "$VM_DATA_SIZE"; }
done
if ((!USE_ISO)) && [[ ! -s $VARS ]]; then
  die "no installed system to boot yet - run with the ISO first"
fi

# Port forwards: ssh plus VM_FWD (with QEMU user networking, the host reaches nothing else)
nic="user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:$VM_SSH_PORT-:22"
fwd_note=""
for f in $VM_FWD; do
  [[ $f =~ ^((tcp|udp):)?([0-9]+):([0-9]+)$ ]] || die "VM_FWD entries must be [udp:]HOST:GUEST ports (got '$f')"
  proto=${BASH_REMATCH[2]:-tcp} host=${BASH_REMATCH[3]} guest=${BASH_REMATCH[4]}
  # QEMU won't start if a host port is taken; skip it instead (tcp only: a udp port can't be probed this way)
  if [[ $proto == tcp ]] && (exec 3<>"/dev/tcp/127.0.0.1/$host") 2>/dev/null; then
    echo "warning: localhost:$host is in use, not forwarding it to guest port $guest" >&2
    continue
  fi
  nic+=",hostfwd=$proto:127.0.0.1:$host-:$guest"
  fwd_note+=" $host->$guest"
  [[ $proto == udp ]] && fwd_note+="/udp"
done

# UEFI firmware ships with qemu (edk2); the snowcone installer refuses legacy BIOS
QEMU_SHARE=$(dirname "$(readlink -f "$(command -v qemu-system-x86_64)")")/../share/qemu
FW_CODE=$QEMU_SHARE/edk2-x86_64-code.fd
FW_VARS=$QEMU_SHARE/edk2-i386-vars.fd
[[ -r $FW_CODE && -r $FW_VARS ]] || die "edk2 UEFI firmware not found in $QEMU_SHARE"
if [[ ! -s $VARS ]]; then
  cp "$FW_VARS" "$VARS"
  chmod u+w "$VARS"
fi

# ── run ─────────────────────────────────────────────────────────────────────
accel=(-machine q35)
if [[ -r /dev/kvm && -w /dev/kvm ]]; then
  accel+=(-accel kvm -cpu host)
else
  echo "warning: /dev/kvm not usable - falling back to (very slow) software emulation" >&2
  accel+=(-accel tcg -cpu max)
fi

args=(
  "${accel[@]}"
  -m "$VM_MEM" -smp "$VM_CPUS"
  -drive "if=pflash,format=raw,readonly=on,file=$FW_CODE"
  -drive "if=pflash,format=raw,file=$VARS"
  -drive "file=$SYS_IMG,if=none,id=sys,format=qcow2" -device "virtio-blk-pci,drive=sys,serial=sc-system"
  -nic "$nic"
  -vga std
  -name snowcone-installer-test
)
# Data disks: /dev/vdb, /dev/vdc, ... with serials sc-data1, sc-data2, ...
letters=(b c d e f g h i)
for i in "${!DATA_IMGS[@]}"; do
  n=$((i + 1))
  args+=(-drive "file=${DATA_IMGS[$i]},if=none,id=data$n,format=qcow2" -device "virtio-blk-pci,drive=data$n,serial=sc-data$n")
done
# The CD boots first; once installed, systemd-boot puts itself first in the UEFI boot order
[[ -n $ISO ]] && args+=(-drive "file=$ISO,media=cdrom,readonly=on" -boot order=dc)
[[ -n ${VM_DISPLAY:-} ]] && args+=(-display "$VM_DISPLAY")

say "Starting VM (${VM_MEM} RAM, ${VM_CPUS} CPUs, ssh on localhost:$VM_SSH_PORT)"
data_devs=""
for ((i = 0; i < VM_DATA_DISKS; i++)); do data_devs+="/dev/vd${letters[$i]} "; done
say "System disk: /dev/vda ($VM_SYS_SIZE)   Data disks: ${data_devs% } ($VM_DATA_SIZE each)"
[[ -n $fwd_note ]] && say "Forwards (localhost:HOST->GUEST):$fwd_note"
((USE_ISO)) && say "Tip: 'snowcone-install --dry-run' on another tty (Alt+F2 in the VM) walks through without writing"
((USE_ISO)) && say "SSH: ssh -p $VM_SSH_PORT root@localhost   (password: snowcone)"
exec qemu-system-x86_64 "${args[@]}" "${EXTRA[@]}"
