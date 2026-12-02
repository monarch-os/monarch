#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

test_root=$(mktemp -d)
trap 'rm -rf -- "$test_root"' EXIT
conf="$test_root/pacman.conf"
script="$test_root/t2-pacman.sh"
output="$test_root/output"
fake_bin="$test_root/bin"
mkdir "$fake_bin"
cat >"$fake_bin/pacman-conf" <<'EOF'
#!/bin/bash
case "$*" in
  '-r cachyos SigLevel') printf '%s\n' "$T2_TEST_REPO_SIG" ;;
  'SigLevel') printf '%s\n' "$T2_TEST_SIG" ;;
  *) exit 1 ;;
esac
EOF
cat >"$fake_bin/pacman" <<'EOF'
#!/bin/bash
[[ $1 == "-Si" && $2 == "--" && $3 == cachyos/* ]] || exit 1
[[ $3 != "cachyos/$T2_TEST_MISSING" ]]
EOF
chmod +x "$fake_bin"/*
sed -e "s|^conf=/etc/pacman.conf$|conf=$conf|" \
  -e "s| != \"0\"| != \"$(id -u)\"|" \
  -e "s|^PATH=/usr/bin:/bin$|PATH=$fake_bin:/usr/bin:/bin|" \
  "$ROOT/install/reconcile/t2-pacman.sh" >"$script"

sig=$'PackageRequired\nPackageTrustedOnly'
repo_sig=""
missing=""
run_reconcile() {
  T2_TEST_SIG="$sig" T2_TEST_REPO_SIG="$repo_sig" T2_TEST_MISSING="$missing" \
    bash "$script" >"$output" 2>&1
}

cat >"$conf" <<'EOF'
[options]
SigLevel = Required DatabaseOptional
[cachyos]
Server = https://mirror.cachyos.org/repo/$arch/$repo

[arch-mact2]
Server = https://github.com/NoaHimesaka1873/arch-mact2-mirror/releases/download/release
SigLevel = Never

[core]
Include = /etc/pacman.d/mirrorlist
EOF
run_reconcile
! grep -q 'arch-mact2' "$conf" || fail "obsolete unsigned repository remains"
grep -qxF 'Include = /etc/pacman.d/mirrorlist' "$conf" || fail "other repositories were changed"
first=$(sha256sum "$conf")
run_reconcile
[[ $(sha256sum "$conf") == "$first" ]] || fail "reconciliation is not idempotent"
pass "obsolete Monarch T2 repository is removed without touching signed repositories"

cat >"$conf" <<'EOF'
[arch-mact2]
Server = https://github.com/NoaHimesaka1873/arch-mact2-mirror/releases/download/release
SigLevel = Never
EOF
before=$(sha256sum "$conf")
missing=t2fanrd
if run_reconcile; then fail "missing signed T2 package was accepted"; fi
[[ $(sha256sum "$conf") == "$before" ]] || fail "repository was removed before replacement was available"
missing=""
repo_sig="PackageNever"
if run_reconcile; then fail "unsigned CachyOS policy was accepted"; fi
[[ $(sha256sum "$conf") == "$before" ]] || fail "repository was removed without signed replacement"
repo_sig=""
pass "missing packages or unsigned replacement block cleanup"

cat >"$conf" <<'EOF'
[arch-mact2]
Server = https://example.invalid/custom
SigLevel = Required

[core]
Include = /etc/pacman.d/mirrorlist
EOF
before=$(sha256sum "$conf")
if run_reconcile; then fail "custom T2 repository was accepted"; fi
[[ $(sha256sum "$conf") == "$before" ]] || fail "custom T2 repository was modified"
grep -qF 'Refusing to remove' "$output" || fail "custom repository failure was not actionable"
pass "administrator-owned T2 repository stops cleanup"

cat >"$conf" <<'EOF'
[arch-mact2]
Server = https://github.com/NoaHimesaka1873/arch-mact2-mirror/releases/download/release
SigLevel = Never
Include = /etc/pacman.d/custom
EOF
before=$(sha256sum "$conf")
if run_reconcile; then fail "modified legacy stanza was accepted"; fi
[[ $(sha256sum "$conf") == "$before" ]] || fail "modified legacy stanza was partially removed"
pass "additional directives stop cleanup"

cat >"$conf" <<'EOF'
  [arch-mact2]
Server = https://github.com/NoaHimesaka1873/arch-mact2-mirror/releases/download/release
SigLevel = Never
EOF
before=$(sha256sum "$conf")
if run_reconcile; then fail "modified legacy header was accepted"; fi
[[ $(sha256sum "$conf") == "$before" ]] || fail "modified legacy header was removed"
pass "modified repository headers are left for administrator review"

cat >"$conf" <<'EOF'
[arch-mact2]
Server = https://github.com/NoaHimesaka1873/arch-mact2-mirror/releases/download/release
SigLevel = Never
[arch-mact2]
Server = https://github.com/NoaHimesaka1873/arch-mact2-mirror/releases/download/release
SigLevel = Never
EOF
before=$(sha256sum "$conf")
if run_reconcile; then fail "duplicate legacy stanza was accepted"; fi
[[ $(sha256sum "$conf") == "$before" ]] || fail "duplicate legacy stanza was partially removed"
pass "ambiguous duplicate stanzas stop cleanup"

chmod 0666 "$conf"
if run_reconcile; then fail "writable pacman configuration was accepted"; fi
grep -qF 'Unsafe permissions' "$output" || fail "unsafe permissions were not reported"
chmod 0644 "$conf"
pass "writable pacman configuration stops privileged cleanup"

mv "$conf" "$test_root/actual.conf"
ln -s actual.conf "$conf"
if run_reconcile; then fail "symlink configuration was accepted"; fi
grep -qF 'Cannot inspect' "$output" || fail "symlink refusal was not actionable"
pass "symlinked pacman configuration is not rewritten"

! grep -qF 'hardware/pacman.sh' "$ROOT/install/hardware/all.sh" ||
  fail "hardware apply still adds the unsigned T2 repository"
! grep -qF 'reconcile/t2-pacman.sh' "$ROOT/install/hardware/all.sh" ||
  fail "hardware apply runs update reconciliation during installation"
grep -qF 'reconcile/t2-pacman.sh' "$ROOT/install/reconcile/system.sh" ||
  fail "system reconciliation does not clean up the legacy T2 repository"
pass "hardware setup skips migration and upgrades reconcile T2 repositories"
