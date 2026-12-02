set -euo pipefail
PATH=/usr/bin:/bin

conf=/etc/pacman.conf
if [[ ! -f $conf || -L $conf || $(stat -c %u -- "$conf") != "0" ]]; then
  echo "Cannot inspect the root-owned regular $conf; leaving T2 repository settings unchanged." >&2
  exit 1
fi

mode=$(stat -c %a -- "$conf")
if (( (8#$mode & 0022) != 0 )); then
  echo "Unsafe permissions on $conf; leaving T2 repository settings unchanged." >&2
  exit 1
fi

snapshot=$(mktemp "${conf%/*}/.pacman.conf.t2-original.XXXXXX")
trap 'rm -f -- "$snapshot"' EXIT
replacement=$(mktemp "${conf%/*}/.pacman.conf.t2-updated.XXXXXX")
trap 'rm -f -- "$snapshot" "$replacement"' EXIT
cp -- "$conf" "$snapshot"
cp -p -- "$conf" "$replacement"

if awk '
  function flush( i, owned) {
    if (header != "[arch-mact2]") {
      for (i = 1; i <= count; i++) print section[i]
      return
    }

    owned = count >= 3 &&
      section[1] == "[arch-mact2]" &&
      section[2] == "Server = https://github.com/NoaHimesaka1873/arch-mact2-mirror/releases/download/release" &&
      section[3] == "SigLevel = Never"
    for (i = 4; i <= count; i++) {
      if (section[i] != "") owned = 0
    }
    if (!owned || removed) {
      customized = 1
      for (i = 1; i <= count; i++) print section[i]
    } else {
      removed = 1
    }
  }

  /^[[:space:]]*\[[^]]+\][[:space:]]*$/ {
    flush()
    delete section
    count = 0
    header = $0
    gsub(/^[[:space:]]+|[[:space:]]+$/, "", header)
  }
  { section[++count] = $0 }

  END {
    flush()
    if (customized) exit 2
    if (!removed) exit 3
  }
' "$snapshot" >"$replacement"; then
  if ! signatures=$(pacman-conf -r cachyos SigLevel); then
    echo "Cannot confirm CachyOS package signature policy; leaving the T2 repository unchanged." >&2
    exit 1
  fi
  if [[ -z $signatures ]]; then
    if ! signatures=$(pacman-conf SigLevel); then
      echo "Cannot confirm CachyOS package signature policy; leaving the T2 repository unchanged." >&2
      exit 1
    fi
  fi
  if [[ $signatures != *"PackageRequired"* || $signatures != *"PackageTrustedOnly"* ]]; then
    echo "CachyOS does not require trusted package signatures; leaving the T2 repository unchanged." >&2
    exit 1
  fi
  for package in apple-t2-audio-config t2fanrd tiny-dfr; do
    if ! pacman -Si -- "cachyos/$package" >/dev/null; then
      echo "cachyos/$package is unavailable; leaving the T2 repository unchanged." >&2
      exit 1
    fi
  done
  if ! cmp -s -- "$snapshot" "$conf"; then
    echo "$conf changed while removing the obsolete T2 repository; retry later." >&2
    exit 1
  fi
  mv -fT -- "$replacement" "$conf"
else
  status=$?
  if (( status == 3 )); then
    exit 0
  fi
  echo "Refusing to remove a customized or unreadable [arch-mact2] section from $conf; review it manually." >&2
  exit 1
fi
