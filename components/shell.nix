#
# Login splash screen + manual update commands.
#
#   nixos-refresh   rebuild from the machine's flake and switch to it now
#   nixos-stage     rebuild from the machine's flake, switch on next boot
#   snowcone-splash show the splash (also shown on login unless opted out)
#
{
  config,
  lib,
  pkgs,
  settings,
  ...
}:
let
  # Same flake the auto-upgrader uses (FLAKEREF#host)
  repo = settings.system.autoUpgrade.repo;
  storage = settings.system.storage;
  #
  # `nh os <mode>` against the machine's flake. --refresh so a github: ref is re-fetched
  # instead of reusing nix's cached copy. Extra args go to nh (e.g. `nixos-refresh --ask`).
  mkNhCmd =
    name: mode:
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = [ pkgs.nh ];
      text = ''
        exec nh os ${mode} --refresh ${lib.escapeShellArg repo} "$@"
      '';
    };
  nixos-refresh = mkNhCmd "nixos-refresh" "switch";
  nixos-stage = mkNhCmd "nixos-stage" "boot";
  #
  snowcone-splash = pkgs.writeShellApplication {
    name = "snowcone-splash";
    runtimeInputs = with pkgs; [
      coreutils
      gawk
    ];
    text = ''
      # Paths whose filesystems are shown (deduped, missing ones skipped)
      disk_paths=(/ ${lib.escapeShellArgs [ storage.media.path storage.downloads.path ]})
      repo=${lib.escapeShellArg repo}
      os=${lib.escapeShellArg "NixOS ${config.system.nixos.release}"}

      if [[ -t 1 ]]; then
        R=$'\e[0m' B=$'\e[1m' D=$'\e[2m'
        ICE=$'\e[38;5;153m' CONE=$'\e[38;5;179m'
        GRN=$'\e[32m' YEL=$'\e[33m' RED=$'\e[31m'
      else
        R="" B="" D="" ICE="" CONE="" GRN="" YEL="" RED=""
      fi

      # 10-cell usage bar, colored by load
      bar() {
        local pct=$1 n c
        n=$(( (pct + 5) / 10 )); (( n > 10 )) && n=10
        if (( pct >= 90 )); then c=$RED; elif (( pct >= 70 )); then c=$YEL; else c=$GRN; fi
        printf '%s%s%s%s%s' "$c" "$(printf '%*s' "$n" "" | tr ' ' '#')" "$D" \
          "$(printf '%*s' $((10 - n)) "" | tr ' ' '-')" "$R"
      }
      human() { numfmt --to=iec --suffix=B --format='%.1f' "$1"; }
      # "3d 4h" / "4h 12m" / "12m"
      uptime_str() {
        local s d h m
        read -r s _ </proc/uptime; s=''${s%.*}
        d=$(( s / 86400 )) h=$(( s % 86400 / 3600 )) m=$(( s % 3600 / 60 ))
        if (( d > 0 )); then echo "''${d}d ''${h}h"; elif (( h > 0 )); then echo "''${h}h ''${m}m"; else echo "''${m}m"; fi
      }

      # CPU: two /proc/stat samples
      read -r _ u1 n1 s1 i1 w1 q1 sq1 st1 _ </proc/stat
      sleep 0.25
      read -r _ u2 n2 s2 i2 w2 q2 sq2 st2 _ </proc/stat
      idle=$(( (i2 + w2) - (i1 + w1) ))
      total=$(( (u2+n2+s2+i2+w2+q2+sq2+st2) - (u1+n1+s1+i1+w1+q1+sq1+st1) ))
      cpu=0; (( total > 0 )) && cpu=$(( (100 * (total - idle) + total / 2) / total ))

      # RAM: used = total - available
      read -r mem_total mem_avail < <(awk '
        /^MemTotal:/ {t=$2} /^MemAvailable:/ {a=$2}
        END {print t*1024, a*1024}' /proc/meminfo)
      mem_used=$(( mem_total - mem_avail ))
      mem_pct=$(( 100 * mem_used / mem_total ))

      info=(
        "''${B}''${USER:-$(id -un)}@$(uname -n)''${R}"
        "''${D}$os · up $(uptime_str)''${R}"
        ""
        "$(printf '%-12s' cpu)$(bar "$cpu") $(printf '%3d%%' "$cpu")"
        "$(printf '%-12s' ram)$(bar "$mem_pct") $(printf '%3d%%' "$mem_pct")  $(human "$mem_used") used / $(human "$mem_avail") avail"
      )

      # Disks
      declare -A seen=()
      for p in "''${disk_paths[@]}"; do
        [[ -e $p ]] || continue
        read -r src used avail size target < <(df -B1 --output=source,used,avail,size,target "$p" 2>/dev/null | tail -n1) || continue
        [[ -n ''${src:-} && -z ''${seen[$src]:-} ]] || continue
        seen[$src]=1
        pct=0; (( size > 0 )) && pct=$(( 100 * used / size ))
        info+=("$(printf '%-12s' "disk $target")$(bar "$pct") $(printf '%3d%%' "$pct")  $(human "$used") used / $(human "$avail") avail")
      done

      info+=(
        ""
        "''${B}nixos-refresh''${R}  rebuild and switch now"
        "''${B}nixos-stage''${R}    rebuild, switch on next boot"
        "''${D}from $repo''${R}"
      )

      logo=(
        '    .-~~~~-.    '
        '  /  *  .    \  '
        ' (  .   *  .  ) '
        ' (~~~~~~~~~~~~) '
        '  \/\/\/\/\/\/  '
        '   \/\/\/\/\/   '
        '    \/\/\/\/    '
        '     \/\/\/     '
        '      \/\/      '
        '       \/       '
      )

      echo
      rows=$(( ''${#logo[@]} > ''${#info[@]} ? ''${#logo[@]} : ''${#info[@]} ))
      for (( i = 0; i < rows; i++ )); do
        l=''${logo[i]:-}
        if (( i < 4 )); then c=$ICE; else c=$CONE; fi
        printf ' %s%-16s%s  %s\n' "$c" "$l" "$R" "''${info[i]:-}"
      done
      echo
    '';
  };
in
{
  environment.systemPackages = [
    nixos-refresh
    nixos-stage
    snowcone-splash
  ];
  #
  # Splash on interactive login shells (console, SSH). Skipped inside tmux, whose panes
  # are login shells too, and for users with ~/.hushlogin.
  environment.loginShellInit = lib.mkIf settings.system.splash.enable ''
    if [[ $- == *i* && -t 1 && -z "''${TMUX:-}" && ! -e "$HOME/.hushlogin" ]]; then
      ${lib.getExe snowcone-splash} || true
    fi
  '';
}
