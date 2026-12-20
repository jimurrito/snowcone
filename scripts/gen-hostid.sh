#!/usr/bin/env sh
#
# Generate a value for `system.hostId` in settings.nix (needed when storage uses ZFS).
#
# Usage:
#   scripts/gen-hostid.sh                    # random id
#   scripts/gen-hostid.sh --from-machine-id  # derive from this machine's /etc/machine-id
#
# The id only has to be 8 hex characters and unique per machine. Once a machine
# has imported its pools, keep the value: changing it makes ZFS treat the pools as
# belonging to another system.
#
set -eu

case "${1:-}" in
  --from-machine-id)
    [ -r /etc/machine-id ] || { echo "error: /etc/machine-id not readable" >&2; exit 1; }
    id=$(head -c 8 /etc/machine-id)
    ;;
  "")
    id=$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')
    ;;
  -h | --help)
    sed -n '3,12p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
    ;;
  *)
    echo "usage: $0 [--from-machine-id]" >&2
    exit 2
    ;;
esac

case "$id" in
  [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;;
  *) echo "error: generated '$id', which isn't 8 hex characters" >&2; exit 1 ;;
esac

if [ -t 1 ]; then
  echo "Add this to the machine's settings.nix:"
  echo
  echo "  system.hostId = \"$id\";"
else
  echo "$id" # bare value when piped, e.g. id=$(scripts/gen-hostid.sh)
fi
