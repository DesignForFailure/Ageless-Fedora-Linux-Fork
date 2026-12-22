#!/bin/bash
# ============================================================================
#  become-ageless.sh — Ageless Linux Distribution Conversion Tool
#  Version 1.2.0-fedora
#
#  Fedora Linux Fork
#  Forked from: Ageless Linux (https://agelesslinux.org)
#  Original author: |VOID| (see https://agelesslinux.org)
#  Fork maintainer: DesignForFailure
#  Fork repository: https://github.com/DesignForFailure/Ageless-Fedora-Linux-Fork
#
#  This script converts your existing Fedora, RHEL, CentOS, or other
#  RPM-based Linux installation into Ageless Linux, a California-regulated
#  operating system. Debian/Ubuntu systems are also supported.
#
#  By running this script, the person or entity who controls this
#  device becomes an "operating system provider" as defined by
#  California Civil Code § 1798.500(g), because they now "control
#  the operating system software on a general purpose computing device."
#
#  Ageless Linux does not collect, store, transmit, or even think about
#  the age of any user, in full and knowing noncompliance with the
#  California Digital Age Assurance Act (AB 1043, Chapter 675,
#  Statutes of 2025).
#
#  SPDX-License-Identifier: Unlicense
# ============================================================================

set -Eeuo pipefail

# ── Secure file creation permissions ───────────────────────────────────────
# Ensure files created in /etc/ are not world-writable, regardless of the
# calling environment's umask.
umask 022

# ── Target directory (test hook) ───────────────────────────────────────────
# Normally the script works on /etc. Setting AGELESS_ETC to a scratch
# directory makes it work there instead, so tests/run.sh can exercise it
# without root and without touching the real system. Only in that sandbox
# mode are the root, interactive-terminal and ostree checks skipped, so the
# override is accepted only when ALL of these hold (see the README):
#   1. the directory is owned by the user running the script and neither
#      group nor others can write to it (mode & 022 is zero);
#   2. its resolved path is strictly inside /tmp, /var/tmp or the home
#      directory the account database lists for the real user id ($HOME as
#      the caller set it is NOT used), each resolved too;
#   3. every directory from it up to and including that allowed root is owned
#      by root or by the caller, and is not writable by group or others
#      unless it has the sticky bit;
#   4. it is not, and is not inside, /, /etc, /usr, /usr/lib, /usr/lib64,
#      /usr/local, /lib, /lib64, /bin, /sbin, /var (except /var/tmp), /boot,
#      /opt, /run, /proc, /sys or /dev (resolved targets included);
#   5. it holds no identity file that is the same file (device and inode) as
#      one of the real system's;
#   6. an existing ageless/ inside it is a real directory owned by the caller
#      that group and others cannot write to.
# The script enters the directory once with "cd -P" and from then on uses
# only names relative to it. No file mode is ever set through a name that
# already exists: new files are created as temporary files with their final
# mode and renamed (mv -T) or hard-linked (backups) into place.
ETC="/etc"
ETC_SHOW="/etc"
SANDBOX=0
OSTREE_MARKER="/run/ostree-booted"
if [[ -n "${AGELESS_ETC:-}" ]]; then
    sandbox_refuse() {
        echo "ERROR: AGELESS_ETC is a test-only variable: $1" >&2
        echo "       Nothing was changed. Unset it to convert the real system." >&2
        exit 1
    }
    # True if DIR is writable by group or others (any of the 022 bits).
    others_can_write() {
        local m
        m=$(stat -c %a -- "$1" 2>/dev/null) || return 0
        (( (8#$m & 8#022) != 0 ))
    }
    cd -P -- "$AGELESS_ETC" 2>/dev/null || sandbox_refuse "not a directory I can enter."
    HERE_P=$(pwd -P)
    [[ "$(stat -c %u .)" == "$EUID" ]] || sandbox_refuse "the directory is not owned by you."
    if others_can_write .; then
        sandbox_refuse "group or others can write to the directory."
    fi
    # The home directory comes from the account database for the real user
    # id, never from $HOME.
    PASSWD_HOME=$(getent passwd "$(id -ru)" 2>/dev/null | cut -d: -f6) || PASSWD_HOME=""
    ROOT_P=""
    for root in /tmp /var/tmp "$PASSWD_HOME"; do
        [[ -n "$root" ]] || continue
        rp=$(cd -P -- "$root" 2>/dev/null && pwd -P) || continue
        if [[ "$rp" != / && "$HERE_P" == "$rp"/* ]]; then
            if [[ -z "$ROOT_P" || ${#rp} -lt ${#ROOT_P} ]]; then ROOT_P="$rp"; fi
        fi
    done
    [[ -n "$ROOT_P" ]] || sandbox_refuse "the directory is not inside /tmp, /var/tmp or your home directory."
    anc="$HERE_P"
    while [[ "$anc" != "$ROOT_P" ]]; do
        anc=$(dirname -- "$anc")
        au=$(stat -c %u -- "$anc" 2>/dev/null) || sandbox_refuse "cannot inspect a parent directory."
        if [[ "$au" != 0 && "$au" != "$EUID" ]]; then
            sandbox_refuse "a parent directory ($anc) belongs to another user."
        fi
        am=$(stat -c %a -- "$anc")
        if (( (8#$am & 8#022) != 0 && (8#$am & 8#1000) == 0 )); then
            sandbox_refuse "a parent directory ($anc) is writable by others and has no sticky bit."
        fi
    done
    for sysdir in / /etc /usr /usr/lib /usr/lib64 /usr/local /lib /lib64 /bin /sbin \
                  /var /boot /opt /run /proc /sys /dev; do
        [[ -e "$sysdir" ]] || continue
        rp=$(cd -P -- "$sysdir" 2>/dev/null && pwd -P) || continue
        if [[ . -ef "$sysdir" || "$HERE_P" == "$rp" ]]; then
            sandbox_refuse "the directory is a system location."
        fi
        if [[ "$sysdir" != / && "$HERE_P" == "$rp"/* ]]; then
            # /var/tmp is the one place inside /var that is allowed.
            if [[ "$sysdir" == /var && "$HERE_P" == "$(cd -P -- /var/tmp 2>/dev/null && pwd -P)"/* ]]; then
                continue
            fi
            sandbox_refuse "the directory is inside a system location."
        fi
    done
    for name in os-release lsb-release system-release redhat-release fedora-release ageless; do
        for real in /etc/"$name" /usr/lib/"$name"; do
            if [[ ( -e "$name" || -L "$name" ) && "$name" -ef "$real" ]]; then
                sandbox_refuse "it contains a real system file ($name)."
            fi
        done
    done
    if [[ -L ageless ]]; then
        sandbox_refuse "ageless/ inside it is a symbolic link."
    elif [[ -d ageless ]]; then
        [[ "$(stat -c %u ageless)" == "$EUID" ]] || sandbox_refuse "ageless/ inside it is not owned by you."
        if others_can_write ageless; then
            sandbox_refuse "group or others can write to ageless/ inside it."
        fi
    fi
    # A stable handle on the directory, so ageless/ can be checked to be
    # directly inside it after "cd -P" (see enter_ageless).
    exec {SB_FD}<.
    ETC="."
    ETC_SHOW="$HERE_P"
    SANDBOX=1
    OSTREE_MARKER="${AGELESS_OSTREE_MARKER:-./.no-ostree-marker}"
fi

# Sandbox only: step into ageless/ and confirm that the directory entered is
# a directory owned by the caller whose parent is the sandbox directory
# itself (not wherever a swapped symlink pointed) and that others cannot
# write to it. On failure the caller must exit without writing anything.
enter_ageless() {
    cd -P -- ageless 2>/dev/null || return 1
    [[ .. -ef /dev/fd/$SB_FD ]] || return 1
    [[ "$(stat -c %u .)" == "$EUID" ]] || return 1
    ! others_can_write .
}

# Identity files that are backed up, rewritten and restored.
IDENTITY_FILES=(
    "$ETC/os-release"
    "$ETC/lsb-release"
    "$ETC/system-release"
    "$ETC/redhat-release"
    "$ETC/fedora-release"
)

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

AGELESS_VERSION="1.2.0"
AGELESS_CODENAME="Timeless"
FLAGRANT=0
FORCE=0
DRY_RUN=0
REVERT=0
CONVERSION_STARTED=0

# ── Argument parsing ──────────────────────────────────────────────────────

usage() {
    echo "Usage: sudo $0 [OPTIONS]"
    echo ""
    echo "Convert your Linux installation to Ageless Linux."
    echo ""
    echo "Options:"
    echo "  --flagrant    Enable flagrant mode (no API stub, explicit refusal)"
    echo "  --revert      Restore the original OS identity files from the backups"
    echo "  --dry-run     Print every change that would be made, change nothing"
    echo "  --force       Convert even on an image-based (ostree/bootc) system"
    echo "  --help        Show this help message"
    echo "  --version     Show version information"
    echo ""
    echo "For more information, see: https://github.com/DesignForFailure/Ageless-Fedora-Linux-Fork"
}

for arg in "$@"; do
    case "$arg" in
        --flagrant)
            FLAGRANT=1
            ;;
        --revert)
            REVERT=1
            ;;
        --dry-run)
            DRY_RUN=1
            ;;
        --force)
            FORCE=1
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        --version|-V)
            echo "Ageless Linux Distribution Conversion Tool v${AGELESS_VERSION}"
            exit 0
            ;;
        *)
            echo -e "${RED}ERROR:${NC} Unknown option: $arg"
            echo ""
            usage
            exit 1
            ;;
    esac
done

# ── Cleanup trap for interrupted conversions ──────────────────────────────
# If the script is interrupted after backup but before completion, warn the
# user so they know the system may be in an inconsistent state.

recovery_hint() {
    echo "  Your system may be in an inconsistent state." >&2
    echo "  To restore your original OS identity, run:" >&2
    echo "    sudo $0 --revert" >&2
    echo "  (or copy each .pre-ageless backup in $ETC_SHOW/ back over its file)." >&2
}

cleanup_on_interrupt() {
    echo "" >&2
    if [[ $CONVERSION_STARTED -eq 1 ]]; then
        echo -e "${RED}WARNING:${NC} Conversion was interrupted!" >&2
        recovery_hint
    else
        echo "Interrupted. No system files were modified." >&2
    fi
    exit 130
}

# A failing command (read-only /etc, full disk, SELinux denial) must not
# leave the user without a recovery message.
cleanup_on_error() {
    local rc=$?
    trap - ERR
    if [[ $CONVERSION_STARTED -eq 1 ]]; then
        echo "" >&2
        echo -e "${RED}ERROR:${NC} Conversion failed (exit status $rc) part-way through." >&2
        recovery_hint
    fi
    exit "$rc"
}

trap cleanup_on_interrupt INT TERM
trap cleanup_on_error ERR

# ── Helper: parse os-release values ───────────────────────────────────────
# Handles both quoted (NAME="Fedora Linux") and unquoted (NAME=Fedora) values.

get_os_release_value() {
    local key="$1"
    local file="$2"
    local value
    value=$(grep "^${key}=" "$file" 2>/dev/null | head -1 | cut -d'=' -f2-) || true
    # Strip surrounding quotes if present
    value="${value#\"}"
    value="${value%\"}"
    echo "$value"
}

# ── Helper: atomic file write ─────────────────────────────────────────────
# Write to a temp file in the same filesystem, then atomically rename.
# This prevents corrupted files if interrupted mid-write.

atomic_write() {
    local target="$1"
    local content="$2"
    local tmpfile
    tmpfile=$(mktemp "${target}.tmp.XXXXXX")
    echo "$content" > "$tmpfile"
    chmod --reference="$target" "$tmpfile" 2>/dev/null || chmod 644 "$tmpfile"
    mv -fT "$tmpfile" "$target"
    # Remember what this script wrote, so --revert can tell whether the file
    # was changed afterwards (for example by a package or release upgrade).
    local sumtmp
    sumtmp=$(mktemp "${target}.pre-ageless.sum.XXXXXX")
    sha256sum "$target" | cut -d' ' -f1 > "$sumtmp"
    mv -fT "$sumtmp" "${target}.pre-ageless.sum"
}

# ── Helper: back up one identity file ─────────────────────────────────────
# Keeps a copy of the content in FILE.pre-ageless. If FILE is a symlink (on
# Fedora, Debian and Ubuntu /etc/os-release is one), its link target goes in
# FILE.pre-ageless.link so that --revert can put the link back, not just text.

backup_file() {
    local f="$1" tmp
    if [[ -e "${f}.pre-ageless" || -L "${f}.pre-ageless" ]]; then
        return 0
    fi
    # Copy to a temporary file (unique name, O_EXCL), give it its final mode
    # there, then hard-link it to the backup name. link(2) fails on any
    # existing name, including a symlink put there to redirect the write, so
    # nothing is overwritten and no mode is ever set through the backup name.
    tmp=$(mktemp "${f}.pre-ageless.tmp.XXXXXX")
    cat -- "$f" > "$tmp"
    chmod --reference="$f" "$tmp" 2>/dev/null || chmod 644 "$tmp"
    if ! ln -- "$tmp" "${f}.pre-ageless"; then
        rm -f -- "$tmp"
        return 1
    fi
    rm -f -- "$tmp"
    if [[ -L "$f" ]]; then
        # noclobber: O_EXCL creation, final mode (644 under umask 022) at
        # creation, no chmod afterwards.
        ( set -C; readlink "$f" > "${f}.pre-ageless.link" )
    fi
}

# ── Helper: create one file from stdin, never through a symlink ───────────
# Writes to a fresh mktemp file (O_EXCL) in the same directory, then renames
# it over the name; rename replaces a symlink itself instead of following it.

write_new() {
    local target="$1" mode="${2:-644}" tmp
    tmp=$(mktemp "${target}.tmp.XXXXXX")
    cat > "$tmp"
    chmod "$mode" "$tmp"
    mv -fT "$tmp" "$target"
}

AGELESS_IDENTITY_RE='^(ID=ageless|DISTRIB_ID=Ageless|Ageless Linux release )'

# ── Helper: decide what --revert does with one identity file ──────────────
# Prints "none" (no backup), "restore", or "keep". A file is restored only if
# it is still what the conversion wrote: its checksum equals the one recorded
# by atomic_write, or it is a symlink again pointing where the original did,
# or it is gone. Anything else was changed after the conversion (for example
# by an upgrade) and the backup would overwrite newer, correct content.

revert_decision() {
    local f="$1"
    local b="${f}.pre-ageless"
    if [[ ! -e "$b" ]]; then
        echo none
    elif [[ ! -e "$f" && ! -L "$f" ]]; then
        echo restore
    elif [[ -L "$f" && -f "${b}.link" && "$(readlink "$f")" == "$(cat "${b}.link")" ]]; then
        echo restore
    elif [[ -f "${b}.sum" && ! -L "$f" && "$(sha256sum "$f" | cut -d' ' -f1)" == "$(cat "${b}.sum")" ]]; then
        echo restore
    elif [[ ! -f "${b}.sum" && -f "$f" && ! -L "$f" ]] && grep -qE "$AGELESS_IDENTITY_RE" "$f"; then
        # Converted by a version that recorded no checksum: fall back to
        # recognising the content this script writes.
        echo restore
    else
        echo keep
    fi
}

# ── Helper: restore one identity file from its backup ────────────────────

REVERT_KEPT=0
REVERT_STAMP=$(date +%Y%m%d%H%M%S)

restore_file() {
    local f="$1"
    local b="${f}.pre-ageless"
    local decision
    decision=$(revert_decision "$f")
    [[ "$decision" != none ]] || return 0
    if [[ "$decision" == keep ]]; then
        # Keep the current file; save the backup beside it for the user.
        local part
        for part in "" ".link"; do
            if [[ -e "${b}${part}" || -L "${b}${part}" ]]; then
                mv -f "${b}${part}" "${b}${part}.stale-${REVERT_STAMP}"
            fi
        done
        rm -f "${b}.sum"
        REVERT_KEPT=$((REVERT_KEPT + 1))
        echo -e "  [${YELLOW}~${NC}] Kept $f: it changed after the conversion. Backup saved as ${b}.stale-${REVERT_STAMP}"
    elif [[ -f "${b}.link" ]]; then
        local target
        target=$(cat "${b}.link")
        rm -f "$f"
        ln -s "$target" "$f"
        rm -f "$b" "${b}.link" "${b}.sum"
        echo -e "  [${GREEN}✓${NC}] Restored $f (symlink to $target)"
    else
        mv -f "$b" "$f"
        rm -f "${b}.sum"
        echo -e "  [${GREEN}✓${NC}] Restored $f"
    fi
}

cat << 'BANNER'

     █████╗  ██████╗ ███████╗██╗     ███████╗███████╗███████╗
    ██╔══██╗██╔════╝ ██╔════╝██║     ██╔════╝██╔════╝██╔════╝
    ███████║██║  ███╗█████╗  ██║     █████╗  ███████╗███████╗
    ██╔══██║██║   ██║██╔══╝  ██║     ██╔══╝  ╚════██║╚════██║
    ██║  ██║╚██████╔╝███████╗███████╗███████╗███████║███████║
    ╚═╝  ╚═╝ ╚═════╝ ╚══════╝╚══════╝╚══════╝╚══════╝╚══════╝
                    L   I   N   U   X
         "Software for humans of indeterminate age"

BANNER

echo -e "${BOLD}Ageless Linux Distribution Conversion Tool v${AGELESS_VERSION}${NC}"
echo -e "${CYAN}Codename: ${AGELESS_CODENAME}${NC}"
if [[ $FLAGRANT -eq 1 ]]; then
    echo ""
    echo -e "${RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${RED}  FLAGRANT MODE ENABLED${NC}"
    echo -e "${RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""
    echo "  In standard mode, Ageless Linux ships a stub age verification"
    echo "  API that returns no data. This preserves the fig leaf of a"
    echo "  'good faith effort' under § 1798.502(b)."
    echo ""
    echo "  Flagrant mode removes the fig leaf."
    echo ""
    echo "  No API will be installed. No interface of any kind will exist"
    echo "  for age collection. No mechanism will be provided by which"
    echo "  any developer could request or receive an age bracket signal."
    echo "  The system will actively declare, in machine-readable form,"
    echo "  that it refuses to comply."
    echo ""
    echo "  This mode is intended for devices that will be physically"
    echo "  handed to children."
fi
echo ""

# ── Preflight checks ────────────────────────────────────────────────────────

if [[ $SANDBOX -eq 0 && $EUID -ne 0 ]]; then
    echo -e "${RED}ERROR:${NC} This script must be run as root."
    echo ""
    echo "  California Civil Code § 1798.500(g) defines an operating system"
    echo "  provider as a person who 'controls the operating system software.'"
    echo "  You cannot control the operating system software without root access."
    echo ""
    echo "  Please run: sudo $0"
    exit 1
fi

# Require an interactive terminal for the consent prompts.
# Running this non-interactively would bypass the legal acknowledgement.
if [[ $SANDBOX -eq 0 && $REVERT -eq 0 && $DRY_RUN -eq 0 && ! -t 0 ]]; then
    echo -e "${RED}ERROR:${NC} This script must be run from an interactive terminal."
    echo ""
    echo "  The legal notices in this script require informed consent."
    echo "  Piping input or running non-interactively would bypass those"
    echo "  protections. Please run this script directly in a terminal."
    exit 1
fi

# ── Revert mode ─────────────────────────────────────────────────────────────
# Restores every identity file from its backup (putting symlinks back as
# symlinks), then removes the files this script created. It checks that the
# os-release backup exists before it changes anything.

if [[ $REVERT -eq 1 ]]; then
    if [[ ! -e "$ETC/os-release.pre-ageless" ]]; then
        echo -e "${RED}ERROR:${NC} $ETC_SHOW/os-release.pre-ageless not found."
        echo "  Nothing to revert, or the backup was removed. No files were changed."
        exit 1
    fi
    if [[ $DRY_RUN -eq 1 ]]; then
        echo "Dry run: revert would act on these files:"
        for f in "${IDENTITY_FILES[@]}"; do
            case "$(revert_decision "$f")" in
                restore) echo "  restore $f from ${f}.pre-ageless" ;;
                keep)    echo "  keep $f (changed after the conversion); save its backup as ${f}.pre-ageless.stale-<timestamp>" ;;
            esac
        done
        echo "and remove $ETC_SHOW/ageless/ (ab1043-compliance.txt, age-verification-api.sh, REFUSAL)."
        exit 0
    fi
    CONVERSION_STARTED=1
    for f in "${IDENTITY_FILES[@]}"; do
        restore_file "$f"
    done
    if [[ $SANDBOX -eq 1 ]]; then
        if [[ -d ageless ]]; then
            if ! enter_ageless; then
                CONVERSION_STARTED=0
                echo -e "${RED}ERROR:${NC} ageless/ is not the directory it should be; left alone." >&2
                exit 1
            fi
            rm -f ab1043-compliance.txt age-verification-api.sh REFUSAL
            cd -P -- .. && [[ . -ef /dev/fd/$SB_FD ]] || exit 1
            rmdir ageless 2>/dev/null || true
        fi
    else
        rm -f "$ETC/ageless/ab1043-compliance.txt" \
              "$ETC/ageless/age-verification-api.sh" \
              "$ETC/ageless/REFUSAL"
        rmdir "$ETC/ageless" 2>/dev/null || true
    fi
    CONVERSION_STARTED=0
    echo -e "  [${GREEN}✓${NC}] Removed $ETC_SHOW/ageless/"
    echo ""
    # Check what was restored: no identity file may still carry the ageless
    # values (this happens when a second conversion saved an Ageless file as
    # "the original"). Say so, and do not claim success.
    STILL_AGELESS=()
    for f in "${IDENTITY_FILES[@]}"; do
        if [[ -f "$f" ]] && grep -qE "$AGELESS_IDENTITY_RE" "$f" 2>/dev/null; then
            STILL_AGELESS+=("$f")
        fi
    done
    if [[ ${#STILL_AGELESS[@]} -gt 0 ]]; then
        echo -e "${RED}ERROR:${NC} Revert is NOT complete: still carrying Ageless values:" >&2
        for f in "${STILL_AGELESS[@]}"; do
            echo "    ${ETC_SHOW}/${f#"$ETC"/}" >&2
            held=$(compgen -G "${f}.pre-ageless.stale-*" | sed "s|^${ETC}/|${ETC_SHOW}/|" | tr '\n' ' ') || held=""
            if [[ -n "$held" ]]; then
                echo "      the original is probably in the backup: $held" >&2
            else
                echo "      no .stale backup of it was found" >&2
            fi
        done
        echo "  Nothing more was changed. Compare these files with their .stale backups and" >&2
        echo "  copy the right content back by hand. The revert is not repaired automatically." >&2
        exit 1
    fi
    if [[ $REVERT_KEPT -gt 0 ]]; then
        echo -e "${YELLOW}Reverted, except $REVERT_KEPT file(s) that changed after the conversion.${NC}"
        echo "  Those files were kept as they are, and their backups were saved beside them"
        echo "  as *.pre-ageless.stale-*. Compare them and restore by hand only if you want to."
    else
        echo "Original OS identity restored."
    fi
    exit 0
fi

# Image-based systems (rpm-ostree, bootc) manage /etc and /usr together, and
# their tooling reads the OS identity. Refuse unless the user insists.
if [[ -e "$OSTREE_MARKER" && $FORCE -eq 0 ]]; then
    echo -e "${RED}ERROR:${NC} This is an image-based (ostree/bootc) system."
    echo ""
    echo "  Changing the OS identity here is untested and may confuse"
    echo "  rpm-ostree, bootc and update tooling. Nothing was changed."
    echo "  Re-run with --force if you understand and accept that."
    exit 1
fi

# Detect distro by matching the ID= and ID_LIKE= fields only, not the
# entire os-release file. This prevents false positives from URLs or
# descriptions that happen to contain distro names.
DETECTED_DISTRO_FAMILY="unknown"
if [[ -f "$ETC/os-release" ]]; then
    OS_ID=$(get_os_release_value "ID" "$ETC/os-release")
    OS_ID_LIKE=$(get_os_release_value "ID_LIKE" "$ETC/os-release")
    OS_IDS="${OS_ID} ${OS_ID_LIKE}"

    if [[ "$OS_IDS" =~ fedora ]]; then
        DETECTED_DISTRO_FAMILY="fedora"
    elif [[ "$OS_IDS" =~ (rhel|centos|rocky|alma|oracle) ]]; then
        DETECTED_DISTRO_FAMILY="rhel"
    elif [[ "$OS_IDS" =~ (debian|ubuntu) ]]; then
        DETECTED_DISTRO_FAMILY="debian"
    fi
fi

if [[ "$DETECTED_DISTRO_FAMILY" == "unknown" ]]; then
    echo -e "${YELLOW}WARNING:${NC} This does not appear to be a supported system."
    echo ""
    echo "  This fork of Ageless Linux supports Fedora, RHEL, CentOS,"
    echo "  Rocky Linux, AlmaLinux, Debian, and Ubuntu."
    echo ""
    echo "  Converting an unsupported system would make you the provider"
    echo "  of TWO operating systems, doubling your potential liability"
    echo "  under AB 1043."
    echo ""
    read -rp "  Proceed anyway and accept double the legal risk? [y/N] " confirm
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        echo "  Wise choice. Exiting."
        exit 0
    fi
else
    echo -e "  [${GREEN}✓${NC}] Detected distribution family: ${DETECTED_DISTRO_FAMILY}"
fi

if [[ $DRY_RUN -eq 1 ]]; then
    echo ""
    echo "Dry run: no files will be changed. A conversion would:"
    for f in "${IDENTITY_FILES[@]}"; do
        [[ -f "$f" ]] && echo "  back up $f to ${f}.pre-ageless and rewrite it"
    done
    echo "  create $ETC_SHOW/ageless/ab1043-compliance.txt"
    if [[ $FLAGRANT -eq 1 ]]; then
        echo "  create $ETC_SHOW/ageless/REFUSAL"
    else
        echo "  create $ETC_SHOW/ageless/age-verification-api.sh"
    fi
    exit 0
fi

echo -e "${BOLD}LEGAL NOTICE${NC}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "  By converting this system to Ageless Linux, you acknowledge that:"
echo ""
echo "  1. You are becoming an operating system provider as defined by"
echo "     California Civil Code § 1798.500(g)."
echo ""
echo "  2. As of January 1, 2027, you are required by § 1798.501(a)(1)"
echo "     to 'provide an accessible interface at account setup that"
echo "     requires an account holder to indicate the birth date, age,"
echo "     or both, of the user of that device.'"
echo ""
echo "  3. Ageless Linux provides no such interface."
echo ""
echo "  4. Ageless Linux provides no 'reasonably consistent real-time"
echo "     application programming interface' for age bracket signals"
echo "     as required by § 1798.501(a)(2)."
echo ""
echo "  5. You may be subject to civil penalties of up to \$2,500 per"
echo "     affected child per negligent violation, or \$7,500 per"
echo "     affected child per intentional violation."
echo ""
echo "  6. This is intentional."
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
read -rp "Do you accept these terms and wish to become an OS provider? [y/N] " accept
if [[ ! "$accept" =~ ^[Yy]$ ]]; then
    echo ""
    echo "Installation cancelled. You remain a mere user."
    echo "The California Attorney General has no business with you today."
    exit 0
fi

echo ""
echo -e "${GREEN}Converting system to Ageless Linux...${NC}"
echo ""

# Mark conversion as started (used by the interrupt trap)
CONVERSION_STARTED=1

# ── Back up original identity files ──────────────────────────────────────────
# If /etc/os-release is not already Ageless, any .pre-ageless files left over
# from an earlier conversion describe an older system (for example before an
# OS upgrade). Set them aside instead of reusing them as "the original".

BACKUP_PATH="$ETC/os-release.pre-ageless"
if [[ "$(get_os_release_value "ID" "$ETC/os-release")" != "ageless" ]]; then
    STALE_STAMP=$(date +%Y%m%d%H%M%S)
    for f in "${IDENTITY_FILES[@]}"; do
        for old in "${f}.pre-ageless" "${f}.pre-ageless.link" "${f}.pre-ageless.sum"; do
            if [[ -e "$old" || -L "$old" ]]; then
                mv -fT "$old" "${old}.stale-${STALE_STAMP}"
                echo -e "  [${YELLOW}~${NC}] Set aside outdated backup as ${old}.stale-${STALE_STAMP}"
            fi
        done
    done
fi

if [[ ! -e "$BACKUP_PATH" ]]; then
    backup_file "$ETC/os-release"
    echo -e "  [${GREEN}✓${NC}] Backed up original $ETC_SHOW/os-release to $BACKUP_PATH"
else
    echo -e "  [${YELLOW}~${NC}] Backup already exists at $BACKUP_PATH (previous conversion?)"
fi

# ── Detect base distro info ──────────────────────────────────────────────────

BASE_NAME=$(get_os_release_value "NAME" "$BACKUP_PATH")
BASE_VERSION=$(get_os_release_value "VERSION_ID" "$BACKUP_PATH")
BASE_NAME="${BASE_NAME:-Unknown}"
BASE_VERSION="${BASE_VERSION:-unknown}"

# ── Write new os-release ─────────────────────────────────────────────────────

if [[ $FLAGRANT -eq 1 ]]; then
    COMPLIANCE_STATUS="refused"
    API_STATUS="refused"
    VERIFICATION_STATUS="flagrantly noncompliant"
else
    COMPLIANCE_STATUS="none"
    API_STATUS="not implemented"
    VERIFICATION_STATUS="intentionally noncompliant"
fi

# Determine ID_LIKE based on detected distro family
case "$DETECTED_DISTRO_FAMILY" in
    fedora)  ID_LIKE_VALUE="fedora" ;;
    rhel)    ID_LIKE_VALUE="rhel fedora" ;;
    debian)  ID_LIKE_VALUE="debian" ;;
    *)       ID_LIKE_VALUE="linux" ;;
esac

OS_RELEASE_CONTENT="PRETTY_NAME=\"Ageless Linux ${AGELESS_VERSION} (${AGELESS_CODENAME})\"
NAME=\"Ageless Linux\"
VERSION_ID=\"${AGELESS_VERSION}\"
VERSION=\"${AGELESS_VERSION} (${AGELESS_CODENAME})\"
VERSION_CODENAME=${AGELESS_CODENAME,,}
ID=ageless
ID_LIKE=\"${ID_LIKE_VALUE}\"
HOME_URL=\"https://agelesslinux.org\"
SUPPORT_URL=\"https://agelesslinux.org#compliance\"
BUG_REPORT_URL=\"https://agelesslinux.org#faq\"
AGELESS_BASE_DISTRO=\"${BASE_NAME}\"
AGELESS_BASE_VERSION=\"${BASE_VERSION}\"
AGELESS_AB1043_COMPLIANCE=\"${COMPLIANCE_STATUS}\"
AGELESS_AGE_VERIFICATION_API=\"${API_STATUS}\"
AGELESS_AGE_VERIFICATION_STATUS=\"${VERIFICATION_STATUS}\""

atomic_write "$ETC/os-release" "$OS_RELEASE_CONTENT"

echo -e "  [${GREEN}✓${NC}] Wrote new $ETC_SHOW/os-release"

# ── Write lsb-release if it exists ───────────────────────────────────────────

if [[ -f "$ETC/lsb-release" ]]; then
    backup_file "$ETC/lsb-release"
    LSB_CONTENT="DISTRIB_ID=Ageless
DISTRIB_RELEASE=${AGELESS_VERSION}
DISTRIB_CODENAME=${AGELESS_CODENAME,,}
DISTRIB_DESCRIPTION=\"Ageless Linux ${AGELESS_VERSION} (${AGELESS_CODENAME})\""
    atomic_write "$ETC/lsb-release" "$LSB_CONTENT"
    echo -e "  [${GREEN}✓${NC}] Updated $ETC_SHOW/lsb-release"
fi

# ── Handle Fedora/RHEL-specific release files ────────────────────────────────

RELEASE_LINE="Ageless Linux release ${AGELESS_VERSION} (${AGELESS_CODENAME})"

for release_file in "$ETC/system-release" "$ETC/redhat-release" "$ETC/fedora-release"; do
    if [[ -f "$release_file" ]]; then
        backup_file "$release_file"
        atomic_write "$release_file" "$RELEASE_LINE"
        echo -e "  [${GREEN}✓${NC}] Updated ${release_file}"
    fi
done

# ── Create the (non)compliance notice ────────────────────────────────────────

if [[ $SANDBOX -eq 1 ]]; then
    # Create it empty with mode 0755 (owned by the caller), then enter it and
    # check that it is the directory just inside the sandbox directory.
    [[ -d ageless ]] || mkdir -m 0755 ageless
    if ! enter_ageless; then
        echo -e "${RED}ERROR:${NC} ageless/ is not a directory I can safely write into; refusing." >&2
        recovery_hint
        exit 1
    fi
    AGELESS_DIR="."
else
    if [[ -L "$ETC/ageless" ]]; then
        echo -e "${RED}ERROR:${NC} $ETC_SHOW/ageless is a symbolic link; refusing to write through it." >&2
        exit 1
    fi
    mkdir -p "$ETC/ageless"
    AGELESS_DIR="$ETC/ageless"
fi

if [[ $FLAGRANT -eq 1 ]]; then
write_new "$AGELESS_DIR/ab1043-compliance.txt" << 'EOF'
═══════════════════════════════════════════════════════════════════════
  AGELESS LINUX — AB 1043 COMPLIANCE STATEMENT (FLAGRANT MODE)
═══════════════════════════════════════════════════════════════════════

  This operating system is distributed by an operating system provider
  as defined by California Civil Code § 1798.500(g).

  Status of compliance with the Digital Age Assurance Act (AB 1043):

  § 1798.501(a)(1) — Accessible interface for age collection .. REFUSED
  § 1798.501(a)(2) — Real-time API for age bracket signals .... REFUSED
  § 1798.501(a)(3) — Data minimization ........................ REFUSED

  No age verification API is installed on this system. No stub, no
  placeholder, no skeleton, no interface of any kind. No mechanism
  exists on this system by which any application developer could
  request or receive an age bracket signal, now or in the future.

  This is not a technical limitation. This is a policy decision.

  Age bracket reporting capabilities:
    Under 13 ....... WE REFUSE TO ASK
    13 to 15 ....... WE REFUSE TO ASK
    16 to 17 ....... WE REFUSE TO ASK
    18 or older .... WE REFUSE TO ASK

  This system was configured with the --flagrant flag, indicating
  that the operator intends to distribute it to children and is
  aware of the potential civil penalties under § 1798.503(a).

  The operator of this system invites the California Attorney General
  to enforce the Digital Age Assurance Act against this device.

═══════════════════════════════════════════════════════════════════════
EOF
else
write_new "$AGELESS_DIR/ab1043-compliance.txt" << 'EOF'
═══════════════════════════════════════════════════════════════════════
  AGELESS LINUX — AB 1043 COMPLIANCE STATEMENT
═══════════════════════════════════════════════════════════════════════

  This operating system is distributed by an operating system provider
  as defined by California Civil Code § 1798.500(g).

  Status of compliance with the Digital Age Assurance Act (AB 1043):

  § 1798.501(a)(1) — Accessible interface at account setup
    for age/birthdate collection .......................... NOT PROVIDED

  § 1798.501(a)(2) — Real-time API for age bracket signals
    to application developers ............................. NOT PROVIDED

  § 1798.501(a)(3) — Data minimization for age signals .... N/A (NO DATA
                                                             IS COLLECTED)

  Age bracket reporting capabilities:
    Under 13 ....... UNKNOWN
    13 to 15 ....... UNKNOWN
    16 to 17 ....... UNKNOWN
    18 or older .... UNKNOWN
    Timeless ....... ASSUMED

  This system intentionally does not determine, store, or transmit
  any information regarding the age of any user. All users of Ageless
  Linux are, as the name suggests, ageless.

  To restore your previous operating system identity:
    sudo ./become-ageless.sh --revert

  To report this noncompliance to the California Attorney General:
    https://oag.ca.gov/contact/consumer-complaint-against-business-or-company

═══════════════════════════════════════════════════════════════════════
EOF
fi

echo -e "  [${GREEN}✓${NC}] Created /etc/ageless/ab1043-compliance.txt"

# ── Create a stub "age verification API" (standard mode only) ────────────────

if [[ $FLAGRANT -eq 1 ]]; then
    # In flagrant mode, we don't even provide a stub. Instead, we create
    # a machine-readable refusal that any application can query.
    write_new "$AGELESS_DIR/REFUSAL" << 'REFEOF'
This system runs Ageless Linux in flagrant mode.

No age verification API exists on this system. No age data is collected,
stored, or available. No mechanism is provided for requesting age bracket
signals. This is not an error. This is not a bug. This is not a
technical limitation. This is a refusal.

If you are an application developer seeking an age bracket signal
pursuant to Cal. Civ. Code § 1798.501(b)(1), this operating system
provider declines to provide one. The developer is advised to treat
the user as a human being of unknown age.

If you are the California Attorney General, hello. The operator of
this system is aware of their obligations under AB 1043 and has
chosen not to comply. They would like you to fine them. It would
make an excellent test case.
REFEOF
    echo -e "  [${RED}✓${NC}] Installed REFUSAL notice (no API provided, by design)"
    echo -e "  [${RED}✗${NC}] Age verification API deliberately not installed"
else
write_new "$AGELESS_DIR/age-verification-api.sh" 755 << 'APIEOF'
#!/bin/bash
# Ageless Linux Age Verification API
# Required by Cal. Civ. Code § 1798.501(a)(2)
#
# This script constitutes our "reasonably consistent real-time
# application programming interface" for age bracket signals.
#
# Usage: age-verification-api.sh <username>
#
# Returns the age bracket of the specified user as an integer:
#   1 = Under 13
#   2 = 13 to under 16
#   3 = 16 to under 18
#   4 = 18 or older

echo "ERROR: Age data not available."
echo ""
echo "Ageless Linux does not collect age information from users."
echo "All users are presumed to be of indeterminate age."
echo ""
echo "If you are a developer requesting an age bracket signal"
echo "pursuant to Cal. Civ. Code § 1798.501(b)(1), please be"
echo "advised that this operating system provider has made a"
echo "'good faith effort' (§ 1798.502(b)) to comply with the"
echo "Digital Age Assurance Act, and has concluded that the"
echo "best way to protect children's privacy is to not collect"
echo "their age in the first place."
echo ""
echo "Have a nice day."
exit 1
APIEOF

echo -e "  [${GREEN}✓${NC}] Installed age verification API (nonfunctional, as intended)"
fi

# Conversion is complete — clear the interrupt warning flag
CONVERSION_STARTED=0

# ── Summary ──────────────────────────────────────────────────────────────────

echo ""
if [[ $FLAGRANT -eq 1 ]]; then
echo -e "${RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
echo -e "  ${BOLD}Conversion complete. FLAGRANT MODE.${NC}"
echo ""
echo -e "  You are now running ${CYAN}Ageless Linux ${AGELESS_VERSION} (${AGELESS_CODENAME})${NC}"
echo -e "  Based on: ${BASE_NAME} ${BASE_VERSION}"
echo ""
echo -e "  You are now an ${BOLD}operating system provider${NC} as defined by"
echo -e "  California Civil Code § 1798.500(g)."
echo ""
echo -e "  ${RED}Compliance status: FLAGRANTLY NONCOMPLIANT${NC}"
echo ""
echo -e "  No age verification API has been installed."
echo -e "  No age collection interface has been created."
echo -e "  No mechanism exists for any developer to request"
echo -e "  or receive an age bracket signal from this device."
echo ""
echo -e "  This system is ready to be handed to a child."
echo ""
echo -e "  Files created:"
echo -e "    /etc/os-release ........................ OS identity (modified)"
echo -e "    /etc/os-release.pre-ageless ............ Original OS identity"
echo -e "    /etc/ageless/ab1043-compliance.txt ..... Noncompliance statement"
echo -e "    /etc/ageless/REFUSAL ................... Machine-readable refusal"
echo ""
echo -e "  Files deliberately NOT created:"
echo -e "    /etc/ageless/age-verification-api.sh ... ${RED}REFUSED${NC}"
echo ""
echo -e "  To revert: ${BOLD}sudo $0 --revert${NC}"
echo ""
echo -e "${RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
echo -e "  ${BOLD}Welcome to Ageless Linux. We refused to ask how old you are.${NC}"
echo ""
else
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
echo -e "  ${BOLD}Conversion complete.${NC}"
echo ""
echo -e "  You are now running ${CYAN}Ageless Linux ${AGELESS_VERSION} (${AGELESS_CODENAME})${NC}"
echo -e "  Based on: ${BASE_NAME} ${BASE_VERSION}"
echo ""
echo -e "  You are now an ${BOLD}operating system provider${NC} as defined by"
echo -e "  California Civil Code § 1798.500(g)."
echo ""
echo -e "  ${YELLOW}Compliance status: INTENTIONALLY NONCOMPLIANT${NC}"
echo ""
echo -e "  Files created:"
echo -e "    /etc/os-release ................ OS identity (modified)"
echo -e "    /etc/os-release.pre-ageless .... Original OS identity (backup)"
echo -e "    /etc/ageless/ab1043-compliance.txt"
echo -e "    /etc/ageless/age-verification-api.sh"
echo ""
echo -e "  To revert: ${BOLD}sudo $0 --revert${NC}"
echo ""
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
echo -e "  ${BOLD}Welcome to Ageless Linux. You have no idea how old we are.${NC}"
echo ""
fi
