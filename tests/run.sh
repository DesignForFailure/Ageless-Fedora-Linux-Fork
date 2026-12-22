#!/bin/bash
# SPDX-FileCopyrightText: 2026 DesignForFailure
# SPDX-License-Identifier: Unlicense
#
# Sandbox tests for become-ageless.sh. They run the script against a scratch
# directory (AGELESS_ETC), never against the real /etc, and need neither root
# nor a terminal. Usage: bash tests/run.sh
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../become-ageless.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0
check() {  # check "description" command...
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then
        PASS=$((PASS + 1)); echo "ok   - $desc"
    else
        FAIL=$((FAIL + 1)); echo "FAIL - $desc"
    fi
}

# Build a fake /etc that looks like Fedora: symlinked identity files.
make_etc() {
    local d="$1"
    rm -rf "$d"; mkdir -p "$d" "$d/../usr-lib"
    printf 'NAME="Fedora Linux"\nID=fedora\nVERSION_ID=45\n' > "$d/../usr-lib/os-release"
    printf 'Fedora release 45 (Test)\n' > "$d/fedora-release"
    ln -s ../usr-lib/os-release "$d/os-release"
    ln -s fedora-release "$d/system-release"
    ln -s fedora-release "$d/redhat-release"
}
run() {  # run ETC args... ; consent answers come from stdin
    local etc="$1"; shift
    AGELESS_ETC="$etc" bash "$SCRIPT" "$@"
}
yes2() { printf 'y\n'; }

E="$WORK/case/etc"

# 1. Convert replaces links with Ageless regular files.
make_etc "$E"
yes2 | run "$E" >"$WORK/out1" 2>&1
check "convert exits 0" test -f "$E/ageless/ab1043-compliance.txt"
check "os-release is now Ageless" grep -q '^ID=ageless' "$E/os-release"
check "os-release is a regular file after conversion" test ! -L "$E/os-release"
check "standard mode installs the stub API" test -x "$E/ageless/age-verification-api.sh"
check "link target recorded for os-release" test "$(cat "$E/os-release.pre-ageless.link")" = "../usr-lib/os-release"

# 2. Revert restores links, content and removes created files.
check "before revert: os-release is a regular Ageless file" grep -q '^ID=ageless' "$E/os-release"
check "before revert: a checksum was recorded for os-release" test -s "$E/os-release.pre-ageless.sum"
run "$E" --revert >"$WORK/out2" 2>&1
check "revert: os-release symlink restored" test -L "$E/os-release"
check "revert: os-release link target identical" test "$(readlink "$E/os-release")" = "../usr-lib/os-release"
check "revert: system-release symlink restored" test "$(readlink "$E/system-release")" = "fedora-release"
check "revert: redhat-release symlink restored" test "$(readlink "$E/redhat-release")" = "fedora-release"
check "revert: fedora-release content restored" grep -q 'Fedora release 45' "$E/fedora-release"
check "revert: /etc/ageless removed" test ! -e "$E/ageless"
check "revert: no backups left" test -z "$(compgen -G "$E/*pre-ageless*")"
check "revert: os-release reads Fedora again" grep -q '^ID=fedora' "$E/os-release"

# 3. Revert without a backup refuses and changes nothing.
run "$E" --revert >"$WORK/out3" 2>&1; rc=$?
check "revert without backup exits non-zero" test "$rc" -ne 0
check "revert without backup leaves link in place" test -L "$E/os-release"

# 4. Flagrant mode installs REFUSAL and no stub.
make_etc "$E"
yes2 | run "$E" --flagrant >"$WORK/out4" 2>&1
check "flagrant installs REFUSAL" test -f "$E/ageless/REFUSAL"
check "flagrant installs no stub API" test ! -e "$E/ageless/age-verification-api.sh"
run "$E" --revert >/dev/null 2>&1
check "flagrant revert removes /etc/ageless" test ! -e "$E/ageless"

# 5. Stale backup from an earlier OS is set aside, not reused.
make_etc "$E"
yes2 | run "$E" >/dev/null 2>&1
run "$E" --revert >/dev/null 2>&1
printf 'NAME="Fedora Linux"\nID=fedora\nVERSION_ID=99\n' > "$E/../usr-lib/os-release"
printf 'NAME="Old Thing"\nID=fedora\nVERSION_ID=1\n' > "$E/os-release.pre-ageless"
yes2 | run "$E" >"$WORK/out5" 2>&1
check "stale backup rotated aside" ls "$E"/os-release.pre-ageless.stale-* 
check "new backup records the current system" grep -q 'VERSION_ID=99' "$E/os-release.pre-ageless"
check "Based on line uses the current system" grep -q 'AGELESS_BASE_VERSION="99"' "$E/os-release"

# 6. Re-running on an already converted system keeps the original backup.
yes2 | run "$E" >/dev/null 2>&1
check "re-run keeps original backup" grep -q 'VERSION_ID=99' "$E/os-release.pre-ageless"

# 7. Dry run changes nothing.
make_etc "$E"
run "$E" --dry-run >"$WORK/out7" 2>&1; rc=$?
check "dry-run exits 0" test "$rc" -eq 0
check "dry-run leaves os-release a symlink" test -L "$E/os-release"
check "dry-run creates nothing" test ! -e "$E/ageless"
check "dry-run lists a file" grep -q 'would\|back up' "$WORK/out7"

# 8. Image-based systems are refused unless --force.
make_etc "$E"; touch "$WORK/ostree-marker"
AGELESS_OSTREE_MARKER="$WORK/ostree-marker" yes2 | AGELESS_OSTREE_MARKER="$WORK/ostree-marker" AGELESS_ETC="$E" bash "$SCRIPT" >"$WORK/out8" 2>&1; rc=${PIPESTATUS[1]}
check "ostree refused" test "$rc" -ne 0
check "ostree refusal changes nothing" test -L "$E/os-release"
yes2 | AGELESS_OSTREE_MARKER="$WORK/ostree-marker" AGELESS_ETC="$E" bash "$SCRIPT" --force >"$WORK/out8b" 2>&1
check "ostree with --force converts" grep -q '^ID=ageless' "$E/os-release"

# 9. Unknown options are rejected.
run "$E" --flgrant >/dev/null 2>&1; rc=$?
check "unknown option rejected" test "$rc" -eq 1

# 10. Declining the consent prompt changes nothing.
make_etc "$E"
printf 'n\n' | run "$E" >/dev/null 2>&1
check "declined consent leaves system untouched" test -L "$E/os-release"

# 11. A failure part-way prints the recovery hint and exits non-zero.
make_etc "$E"
: > "$E/ageless"      # a file where the script needs a directory
yes2 | run "$E" >"$WORK/out11" 2>&1; rc=$?
check "mid-run failure exits non-zero" test "$rc" -ne 0
check "mid-run failure prints recovery hint" grep -q -- '--revert' "$WORK/out11"
rm -f "$E/ageless"
check "before revert: the failed run did change os-release" grep -q '^ID=ageless' "$E/os-release"
run "$E" --revert >/dev/null 2>&1
check "revert recovers from the failed run" test -L "$E/os-release"

# 12. A file changed after the conversion (an upgrade) is not overwritten by --revert.
make_etc "$E"
printf 'DISTRIB_ID=Test\nDISTRIB_RELEASE=1.0\n' > "$E/lsb-release"
yes2 | run "$E" >/dev/null 2>&1
check "upgrade case: lsb-release was converted" grep -q '^DISTRIB_ID=Ageless' "$E/lsb-release"
printf 'DISTRIB_ID=Test\nDISTRIB_RELEASE=2.0\n' > "$E/lsb-release"   # simulated upgrade
run "$E" --revert --dry-run >"$WORK/out12d" 2>&1
check "revert dry-run says it would keep lsb-release" grep -q 'keep .*lsb-release' "$WORK/out12d"
check "revert dry-run leaves the backup in place" test -e "$E/lsb-release.pre-ageless"
run "$E" --revert >"$WORK/out12" 2>&1; rc=$?
check "upgrade case: revert exits 0" test "$rc" -eq 0
check "upgrade case: newer lsb-release is kept" grep -q 'DISTRIB_RELEASE=2.0' "$E/lsb-release"
check "upgrade case: old content is not restored" test -z "$(grep 'DISTRIB_RELEASE=1.0' "$E/lsb-release")"
check "upgrade case: backup saved beside it" test -s "$(compgen -G "$E/lsb-release.pre-ageless.stale-*" | head -1)"
check "upgrade case: user is told what was kept" grep -q 'Kept .*lsb-release' "$WORK/out12"
check "upgrade case: other files are still restored" test -L "$E/os-release"
check "upgrade case: /etc/ageless removed" test ! -e "$E/ageless"

# 13. Revert restores a file that is the same as the conversion left it, and
#     a symlink that points where the original did.
make_etc "$E"
yes2 | run "$E" >/dev/null 2>&1
rm -f "$E/os-release"; ln -s ../usr-lib/os-release "$E/os-release"   # package re-created the link
run "$E" --revert >"$WORK/out13" 2>&1
check "relinked os-release: revert restores the link" test "$(readlink "$E/os-release")" = "../usr-lib/os-release"
check "relinked os-release: no stale files" test -z "$(compgen -G "$E/*stale*")"

# 14. The test hook is refused for the real system, however it is reached.
refused() {  # refused DESC TARGET: rc 1, says test-only, ran no prompt or write
    AGELESS_ETC="$2" bash "$SCRIPT" >"$WORK/out14" 2>&1 </dev/null; local rc=$?
    check "AGELESS_ETC $1 refused" test "$rc" -eq 1
    check "AGELESS_ETC $1: refusal says why" grep -q 'test-only' "$WORK/out14"
    check "AGELESS_ETC $1: no consent prompt reached" test -z "$(grep -i 'consent\|\[y/N\]' "$WORK/out14")"
}
refused "/etc" /etc
refused "/etc/" /etc/
refused "/" /
refused "/usr/lib" /usr/lib
refused "/usr" /usr
refused "/var" /var
refused "/proc/self/root/usr/lib" /proc/self/root/usr/lib
ln -sfn /etc "$WORK/to-etc";       refused "symlink to /etc" "$WORK/to-etc"
ln -sfn /usr/lib "$WORK/to-usrlib"; refused "symlink to /usr/lib" "$WORK/to-usrlib"
refused "missing directory" "$WORK/does-not-exist"
mkdir -p "$WORK/hl"; ln -sfn /usr/lib/os-release "$WORK/hl/os-release"
refused "directory holding a link to the real os-release" "$WORK/hl"
rm -rf "$WORK/hl"; mkdir -p "$WORK/hl"; ln /usr/lib/os-release "$WORK/hl/os-release" 2>/dev/null \
    && [[ "$WORK/hl/os-release" -ef /usr/lib/os-release ]] \
    && refused "directory holding a hard link to the real os-release" "$WORK/hl"
# A directory the caller owns that is outside /tmp, /var/tmp and the account
# database's home directory. It is made under /dev/shm so the result does not
# depend on where this checkout is; skipped if there is no usable /dev/shm.
OUTSIDE="$(mktemp -d -p /dev/shm 2>/dev/null || true)"
if [[ -n "$OUTSIDE" && -d "$OUTSIDE" ]]; then
    mkdir -p "$OUTSIDE/etc"
    OUT_P="$(cd -P "$OUTSIDE" && pwd -P)"
    HOME_DB="$(getent passwd "$(id -ru)" | cut -d: -f6)"
    case "$OUT_P/" in
        /tmp/*|/var/tmp/*) echo "skip - no directory outside /tmp, /var/tmp" ;;
        *) if [[ -n "$HOME_DB" && "$OUT_P/" == "$HOME_DB"/* ]]; then
               echo "skip - /dev/shm is inside the home directory"
           else
               refused "directory outside /tmp, /var/tmp and home" "$OUTSIDE/etc"
               AGELESS_ETC="$OUTSIDE/etc" HOME="$OUTSIDE" bash "$SCRIPT" >"$WORK/out14" 2>&1 </dev/null; rc=$?
               check "HOME set by the caller does not widen the allowed places" test "$rc" -eq 1
               check "HOME set by the caller: refusal is the location rule" grep -q 'not inside /tmp' "$WORK/out14"
           fi ;;
    esac
    rm -rf "$OUTSIDE"
else
    echo "skip - no /dev/shm"
fi
# Directory and ancestor checks. Every refusal happens before any write.
mkdir -p "$WORK/perm"
make_etc "$WORK/perm/g"; chmod 775 "$WORK/perm/g"
refused "directory writable by group" "$WORK/perm/g"
check "group-writable directory: nothing written" test -L "$WORK/perm/g/os-release"
make_etc "$WORK/perm/o"; chmod 757 "$WORK/perm/o"
refused "directory writable by others" "$WORK/perm/o"
make_etc "$WORK/perm/t"; chmod 1777 "$WORK/perm/t"
refused "directory 1777 (sticky but others can write)" "$WORK/perm/t"
mkdir -p "$WORK/perm/open"; chmod 777 "$WORK/perm/open"; make_etc "$WORK/perm/open/etc"
refused "directory below a parent others can write (no sticky bit)" "$WORK/perm/open/etc"
mkdir -p "$WORK/perm/stk"; chmod 1777 "$WORK/perm/stk"; make_etc "$WORK/perm/stk/etc"
yes2 | AGELESS_ETC="$WORK/perm/stk/etc" bash "$SCRIPT" >/dev/null 2>&1
check "directory below a sticky parent is accepted" grep -q '^ID=ageless' "$WORK/perm/stk/etc/os-release"
make_etc "$WORK/perm/ag"; mkdir -m 777 "$WORK/perm/ag/ageless"
refused "existing ageless/ writable by others" "$WORK/perm/ag"
check "writable ageless/: nothing written" test -L "$WORK/perm/ag/os-release"
make_etc "$WORK/perm/al"; ln -s "$WORK/victim" "$WORK/perm/al/ageless"
refused "ageless/ a symbolic link" "$WORK/perm/al"
check "ageless/ link: nothing written" test -L "$WORK/perm/al/os-release"
if [[ $EUID -eq 0 ]]; then
    make_etc "$WORK/perm/own"; chmod 755 "$WORK/perm/own"; chown 65534 "$WORK/perm/own"
    refused "directory owned by someone else" "$WORK/perm/own"
    make_etc "$WORK/perm/owa"; mkdir -m 755 "$WORK/perm/owa/ageless"; chown 65534 "$WORK/perm/owa/ageless"
    refused "existing ageless/ owned by someone else" "$WORK/perm/owa"
fi
# With the ostree marker present, a real-location target must still be refused.
AGELESS_OSTREE_MARKER="$WORK/ostree-marker" AGELESS_ETC=/usr/lib bash "$SCRIPT" >"$WORK/out14" 2>&1 </dev/null; rc=$?
check "AGELESS_ETC=/usr/lib with the ostree marker present is refused" test "$rc" -eq 1
check "real /usr/lib/os-release is untouched" test -z "$(compgen -G '/usr/lib/os-release.pre-ageless*')"

# 16. A symlink swapped while the script runs cannot redirect a write into
#     another directory. A swapper flips LINK between the scratch directory and
#     a canary directory; the canary must stay empty in every run.
RACE="$WORK/race"; mkdir -p "$RACE/canary" "$RACE/sb"
swapper() {
    while [[ -e "$RACE/go" ]]; do
        ln -sfn "$RACE/canary" "$RACE/tmp-link" && mv -T "$RACE/tmp-link" "$RACE/link"
        ln -sfn "$RACE/sb" "$RACE/tmp-link" && mv -T "$RACE/tmp-link" "$RACE/link"
    done
}
touch "$RACE/go"; ln -sfn "$RACE/sb" "$RACE/link"
swapper & SW=$!
LEAKS=0; RUNS=${RACE_RUNS:-200}
for ((i = 0; i < RUNS; i++)); do
    make_etc "$RACE/sb"
    yes2 | AGELESS_ETC="$RACE/link" bash "$SCRIPT" >/dev/null 2>&1
    AGELESS_ETC="$RACE/link" bash "$SCRIPT" --revert >/dev/null 2>&1
    [[ -z "$(ls -A "$RACE/canary")" ]] || { LEAKS=$((LEAKS + 1)); rm -rf "$RACE/canary"/*; }
done
rm -f "$RACE/go"; wait "$SW" 2>/dev/null
check "swapped symlink: no write outside the scratch directory in $RUNS runs" test "$LEAKS" -eq 0

# 17. A symlink planted where the script creates a file is not followed.
make_etc "$E"; mkdir -p "$WORK/victim"
ln -s "$WORK/victim/target" "$E/os-release.pre-ageless.link"
ln -s "$WORK/victim/target2" "$E/lsb-release.pre-ageless"; printf 'x\n' > "$E/lsb-release"
yes2 | run "$E" >/dev/null 2>&1
check "planted symlink: nothing written through it" test -z "$(ls -A "$WORK/victim")"

# 18. New files get their final mode without a chmod through an existing name.
make_etc "$E"; chmod 600 "$E/fedora-release"
yes2 | run "$E" >/dev/null 2>&1
check "ageless/ created with mode 755" test "$(stat -c %a "$E/ageless")" = 755
check "ageless/ owned by the caller" test "$(stat -c %u "$E/ageless")" = "$EUID"
check "backup copies the original's mode (600)" test "$(stat -c %a "$E/fedora-release.pre-ageless")" = 600
check "stub API is mode 755" test "$(stat -c %a "$E/ageless/age-verification-api.sh")" = 755
check "no temporary files left after a clean run" test -z "$(compgen -G "$E/*.tmp.*"; compgen -G "$E/ageless/*.tmp.*"; compgen -G "$E/*.sum.*")"
run "$E" --revert >/dev/null 2>&1

# 19. Revert checks what it restored (Ubuntu: base-files reinstall, convert
#     again, revert). It must not say "restored" while lsb-release is Ageless.
make_etc "$E"
printf 'DISTRIB_ID=Ubuntu\nDISTRIB_RELEASE=24.04\n' > "$E/lsb-release"
yes2 | run "$E" >/dev/null 2>&1
rm -f "$E/os-release"; ln -s ../usr-lib/os-release "$E/os-release"   # reinstall resets os-release only
yes2 | run "$E" >/dev/null 2>&1
run "$E" --revert >"$WORK/out19" 2>&1; rc=$?
check "incomplete revert exits non-zero" test "$rc" -ne 0
check "incomplete revert does not claim success" test -z "$(grep 'Original OS identity restored' "$WORK/out19")"
check "incomplete revert names the file" grep -q "$E/lsb-release" "$WORK/out19"
check "incomplete revert names the .stale backup" grep -q 'lsb-release.pre-ageless.stale-' "$WORK/out19"
check "the .stale backup holds the original" grep -q 'DISTRIB_ID=Ubuntu' "$(compgen -G "$E/lsb-release.pre-ageless.stale-*" | head -1)"

# 15. Real mode (no sandbox) still refuses without root.
if [[ $EUID -ne 0 ]]; then
    bash "$SCRIPT" </dev/null >"$WORK/out12" 2>&1; rc=$?
    check "non-root real run refused" test "$rc" -eq 1
fi

echo ""
echo "passed: $PASS  failed: $FAIL"
[[ $FAIL -eq 0 ]]
