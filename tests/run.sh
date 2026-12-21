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
run "$E" --revert >"$WORK/out2" 2>&1
check "revert: os-release symlink restored" test -L "$E/os-release"
check "revert: os-release link target identical" test "$(readlink "$E/os-release")" = "../usr-lib/os-release"
check "revert: system-release symlink restored" test "$(readlink "$E/system-release")" = "fedora-release"
check "revert: redhat-release symlink restored" test "$(readlink "$E/redhat-release")" = "fedora-release"
check "revert: fedora-release content restored" grep -q 'Fedora release 45' "$E/fedora-release"
check "revert: /etc/ageless removed" test ! -e "$E/ageless"
check "revert: no backups left" test -z "$(ls "$E" | grep pre-ageless)"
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
run "$E" --revert >/dev/null 2>&1
check "revert recovers from the failed run" test -L "$E/os-release"

# 12. Real mode (no sandbox) still refuses without root.
if [[ $EUID -ne 0 ]]; then
    bash "$SCRIPT" </dev/null >"$WORK/out12" 2>&1; rc=$?
    check "non-root real run refused" test "$rc" -eq 1
fi

echo ""
echo "passed: $PASS  failed: $FAIL"
[[ $FAIL -eq 0 ]]
