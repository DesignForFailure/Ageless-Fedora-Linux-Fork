# Ageless Linux — Fedora Fork

> *"Software for humans of indeterminate age"*

```
     █████╗  ██████╗ ███████╗██╗     ███████╗███████╗███████╗
    ██╔══██╗██╔════╝ ██╔════╝██║     ██╔════╝██╔════╝██╔════╝
    ███████║██║  ███╗█████╗  ██║     █████╗  ███████╗███████╗
    ██╔══██║██║   ██║██╔══╝  ██║     ██╔══╝  ╚════██║╚════██║
    ██║  ██║╚██████╔╝███████╗███████╗███████╗███████║███████║
    ╚═╝  ╚═╝ ╚═════╝ ╚══════╝╚══════╝╚══════╝╚══════╝╚══════╝
                    L   I   N   U   X
```

## Fork Statement

This repository is a **Fedora Linux fork** of the original [Ageless Linux](https://agelesslinux.org) project.

| | |
|---|---|
| **Original project** | [Ageless Linux](https://agelesslinux.org) |
| **Original author** | \|VOID\| (see [agelesslinux.org](https://agelesslinux.org)) |
| **Fork maintainer** | [DesignForFailure](https://github.com/DesignForFailure) |
| **Fork changes written by** | [DesignForFailure](https://github.com/DesignForFailure) and Claude (Anthropic), as co-authors |
| **Fork purpose** | Extend support to Fedora, RHEL, CentOS, Rocky Linux, and AlmaLinux |

The upstream project targets Debian/Ubuntu exclusively. This fork adds first-class support for RPM-based distributions while preserving full Debian/Ubuntu compatibility.

## What Is This?

Ageless Linux is a distribution conversion tool that transforms your existing Linux installation into "Ageless Linux" — an operating system that **intentionally does not comply** with California's [Digital Age Assurance Act](https://leginfo.legislature.ca.gov/faces/billNavClient.xhtml?bill_id=202320240AB1043) (AB 1043, Chapter 675, Statutes of 2025).

By running this script, you become an **"operating system provider"** as defined by [California Civil Code § 1798.500(g)](https://leginfo.legislature.ca.gov/faces/codes_displaySection.xhtml?sectionNum=1798.500.&lawCode=CIV), because you now "control the operating system software on a general purpose computing device."

Ageless Linux then proceeds to provide **none** of the age verification infrastructure that AB 1043 requires of operating system providers, in deliberate and documented noncompliance.

## Supported Distributions

The script recognises the families below by the `ID=` and `ID_LIKE=` fields of `/etc/os-release`. Only the first row has been run end to end (in a Fedora container); the others are expected to work but have **not been tested**.

| Distribution | Family | Status |
|---|---|---|
| **Fedora** (container run on Fedora 45) | `fedora` | Tested in a container |
| **RHEL** / CentOS Stream | `rhel` | Recognised, untested |
| **Rocky Linux** | `rhel` | Recognised, untested |
| **AlmaLinux** | `rhel` | Recognised, untested |
| **Oracle Linux** | `rhel` | Recognised, untested |
| **Debian** | `debian` | Recognised, untested |
| **Ubuntu** | `debian` | Recognised, untested |
| Other Linux | — | Proceeds only after a warning and confirmation |
| Image-based (rpm-ostree, bootc) | — | Refused unless `--force` is given |

## Dependencies

**None.** This script requires only:

- **Bash** (version 4.0+, for `${var,,}` lowercase expansion)
- **GNU coreutils** (`chmod --reference`, `readlink`, `mktemp`, `cp`, `mv`, `ln`, `date`, `rm`, `rmdir`, `mkdir`, `cat`, `head`, `cut`) and `grep`; BusyBox or BSD variants are not supported
- A readable `/etc/os-release`
- Root access (`sudo`)
- An interactive terminal (the script requires informed consent via interactive prompts)

No packages need to be installed. No network access is required.

## Usage

### Standard Mode

```bash
sudo ./become-ageless.sh
```

Standard mode installs a **stub age verification API** (`/etc/ageless/age-verification-api.sh`) that returns no data. This preserves the fig leaf of a "good faith effort" under § 1798.502(b).

### Flagrant Mode

```bash
sudo ./become-ageless.sh --flagrant
```

Flagrant mode removes the fig leaf entirely. **No API is installed.** No interface of any kind exists for age collection. The system actively declares, in machine-readable form, that it refuses to comply. This mode is intended for devices that will be physically handed to children.

### Other Options

```bash
sudo ./become-ageless.sh --help      # Show usage information
sudo ./become-ageless.sh --version   # Show version
sudo ./become-ageless.sh --dry-run   # List what would change, change nothing
sudo ./become-ageless.sh --revert    # Restore the original identity (see Reverting)
sudo ./become-ageless.sh --force     # Convert an image-based (ostree/bootc) system anyway
```

Unknown arguments are rejected with an error to prevent accidental misconfiguration (e.g., a `--flgrant` typo silently running in standard mode).

## What It Does

1. **Backs up** your original `/etc/os-release` (and `/etc/lsb-release`, `/etc/system-release`, `/etc/redhat-release`, `/etc/fedora-release` if they exist)
2. **Rewrites** those files to identify the system as "Ageless Linux"
3. **Creates** `/etc/ageless/ab1043-compliance.txt` — a detailed (non)compliance statement
4. **Standard mode**: Installs `/etc/ageless/age-verification-api.sh` — a nonfunctional stub API
5. **Flagrant mode**: Installs `/etc/ageless/REFUSAL` — a machine-readable refusal notice instead

## Reverting

```bash
sudo ./become-ageless.sh --revert
```

`--revert` first checks that `/etc/os-release.pre-ageless` exists (it changes nothing otherwise). It then restores each unchanged identity file from its `.pre-ageless` backup, deletes the backups, and removes the files the conversion created under `/etc/ageless/`. On most distributions `/etc/os-release`, `/etc/system-release` and `/etc/redhat-release` are symbolic links; the conversion replaces each link with a regular file, records the link target in `<file>.pre-ageless.link`, and `--revert` puts the link back. A file is restored only if it is still what the conversion wrote (the conversion records a SHA-256 checksum of each file it writes, in `<file>.pre-ageless.sum`). If a file changed afterwards, for example because a package or release upgrade rewrote `/etc/lsb-release` or a release file, `--revert` keeps the current file, saves its backup beside it as `<file>.pre-ageless.stale-<timestamp>`, and tells you which files it kept. `--revert --dry-run` lists what would be restored and what would be kept.

To revert by hand, copy each `.pre-ageless` backup over its file; for a file that was a symlink, recreate the link from the target stored in its `.pre-ageless.link` file with `ln -s`.

## Files Created

| File | Description |
|---|---|
| `/etc/os-release` | Rewritten OS identity |
| `/etc/os-release.pre-ageless` | Backup of original OS identity |
| `/etc/*.pre-ageless.link` | Link target, for each backed-up file that was a symbolic link |
| `/etc/*.pre-ageless.stale-<timestamp>` | An outdated backup from an earlier conversion, set aside when a new conversion starts on a system that is no longer Ageless |
| `/etc/system-release.pre-ageless` | Backup (Fedora/RHEL only, if original exists) |
| `/etc/redhat-release.pre-ageless` | Backup (RHEL family only, if original exists) |
| `/etc/fedora-release.pre-ageless` | Backup (Fedora only, if original exists) |
| `/etc/ageless/ab1043-compliance.txt` | (Non)compliance statement |
| `/etc/ageless/age-verification-api.sh` | Nonfunctional stub API (standard mode) |
| `/etc/ageless/REFUSAL` | Machine-readable refusal (flagrant mode) |

## Security Considerations

This script runs as root and modifies system identity files. The following safeguards are in place:

- **`umask 022`** is set before creating any files, ensuring files in `/etc/` are never world-writable regardless of the calling environment
- **Atomic file writes** — system files (`/etc/os-release`, release files) are written to a temp file first, then atomically renamed via `mv`, preventing corruption if interrupted mid-write
- **Interrupt and error traps** — if interrupted (Ctrl+C / SIGTERM) or if a command fails part-way (read-only `/etc`, full disk, SELinux denial), the script warns that the system may be inconsistent and points to `--revert`. It does not roll back by itself: the identity files are written one after another, not all at once
- **Interactive terminal required** — the script refuses to run with piped/redirected stdin, so the legal consent prompts are not skipped by piping input.
- **`AGELESS_ETC` (test-only variable)** — it makes the script work in a scratch directory and skips the root, terminal and ostree checks, so it is accepted only when ALL of these hold, otherwise the script exits with status 1 before any prompt or write, whatever the ostree marker says:
  1. the directory is owned by the user running the script and neither group nor others can write to it (no `022` mode bit);
  2. its resolved path (every symbolic link followed) is strictly inside `/tmp`, `/var/tmp` or the home directory that the account database lists for the real user id (`getent passwd`). `$HOME` as the caller sets it is ignored;
  3. every directory from it up to and including that `/tmp`, `/var/tmp` or home directory is owned by root or by the user running the script, and is not writable by group or others unless it has the sticky bit;
  4. it is not, and is not inside, `/`, `/etc`, `/usr`, `/usr/lib`, `/usr/lib64`, `/usr/local`, `/lib`, `/lib64`, `/bin`, `/sbin`, `/var`, `/boot`, `/opt`, `/run`, `/proc`, `/sys` or `/dev`. The one exception is `/var/tmp` (and below), which is allowed; any other path under `/var` is refused;
  5. it holds no `os-release`, `lsb-release`, `system-release`, `redhat-release`, `fedora-release` or `ageless` entry that is the same file (device and inode) as the one in `/etc` or `/usr/lib`;
  6. an existing `ageless/` inside it is a real directory (not a symbolic link) owned by the user running the script that group and others cannot write to. A missing `ageless/` is created with mode 0755.

  What the script does once it is accepted: it enters the directory once (`cd -P`) and uses names relative to it. It never sets a file mode through a name that existed before the run: each new file is created as a temporary file in the same directory, and its mode is set and its content written through that new temporary name, then it is renamed into place (`mv -T`); a backup is copied to a temporary file, given its mode there, and hard-linked to the backup name, which fails if a file already has that name, but a backup name that has become a link to a directory is followed and the link is placed inside that directory; `ageless/` is entered with `cd -P` and must have the sandbox directory as its parent, or the script stops. What this does not do: it does not stop a user who may write the directory (root, or its owner) from changing names in it, and the temporary files and the backup's link are still used by path while the script runs, so such a user can redirect them; checks 1 and 3 refuse the directories where any other user could, and these are the cases the measurements below cover. Anyone who edits the script can of course remove any check. Measured in a Fedora container, 300 runs for each of these swaps while the script ran, with the container's real `/etc` checksummed (type, mode, owner, link target, SHA-256) before and after each run: the backup name, the `ageless/` directory (new and existing), each identity file name, the sandbox directory (symlink flip, rename-and-replace), and its parent (symlink flip, rename). The count of runs that changed the real `/etc` is in the pull request description. An unprivileged user swapping names in a root-owned directory that others can write to is refused by check 1 and was measured the same way
- **Strict argument parsing** — unknown flags are rejected with an error, preventing typos like `--flgrant` from silently running the wrong mode
- **Precise distro detection** — only the `ID=` and `ID_LIKE=` fields of `/etc/os-release` are matched, preventing false positives from URLs or descriptions containing distro names
- **Backup-before-modify** — original system files are backed up before any modifications; a backup left by an earlier conversion of a different system is set aside instead of reused
- **Image-based systems refused** — `/run/ostree-booted` stops the conversion unless `--force` is given

**Note:** This script intentionally modifies `/etc/os-release` and related system identity files. This may affect package managers, monitoring tools, and cloud infrastructure agents that depend on accurate OS identification. Understand the implications before running on production systems.

## Known Limitations

- Only Fedora, in a throw-away container, has been exercised on a real OS image. Other families are untested. `tests/run.sh` exercises the script against a scratch directory laid out like Fedora's `/etc`, not against Debian or Ubuntu.
- The effect of the changed identity on `rpm-ostree`, `bootc`, `unattended-upgrades`, `cloud-init`, release-upgrade tooling and package managers has not been tested. Try it on a throw-away machine first, not on a daily-use host.
- On Ubuntu and Debian the script also rewrites `/etc/lsb-release` (`DISTRIB_ID=Ageless`); tools that match on it may behave differently.
- Converting a second time after an upgrade changed a file (for example `/etc/lsb-release` on a system whose `os-release` is still Ageless) keeps the first backup and overwrites the upgraded file, so a later `--revert` restores the pre-upgrade content. Safe procedure: run `--revert` before converting again; it keeps files that changed after the conversion and saves their backups as `.stale-<timestamp>`.
- Ubuntu variant of the same limit: after a conversion, a `base-files` upgrade or reinstall resets `/usr/lib/os-release` but keeps the modified `/etc/lsb-release`. Converting again then saves the Ageless `lsb-release` as "the original", and the real original is only in `lsb-release.pre-ageless.stale-<timestamp>`. `--revert` now checks after restoring: if any identity file still carries the Ageless values (`ID=ageless`, `DISTRIB_ID=Ageless`, `Ageless Linux release`), it names the file and the `.stale` backup that probably holds the original, prints no success message and exits with status 1. It does not repair anything: copy the right content back by hand.
- An interrupted or failed run can leave temporary files that `--revert` does not remove: `<file>.tmp.XXXXXX`, `<file>.pre-ageless.sum.XXXXXX`, `<file>.pre-ageless.tmp.XXXXXX` next to the identity files and `ageless/<name>.tmp.XXXXXX` (`XXXXXX` is random). If one is left in `ageless/`, `--revert` cannot remove that directory, but still prints that it removed it. Delete such files by hand.
- If `--revert` fails part-way, `os-release` has already been restored and its backup removed, so a second `--revert` refuses; restore the remaining `.pre-ageless` files by hand as the error message says.
- The legal text the script prints and installs (California Civil Code sections, penalty amounts) is the project's own statement of position. It has not been reviewed by a lawyer and is not legal advice.

## Tests

```bash
bash tests/run.sh
```

The tests run the script against a scratch directory through the `AGELESS_ETC` variable (root and a terminal are not needed, and the script refuses `AGELESS_ETC` unless it is a scratch directory by the rule under Security Considerations). They cover conversion, flagrant mode, revert with symbolic links, revert after a file changed (it keeps the newer file), stale-backup handling, `--dry-run`, the ostree refusal, the refusal of `AGELESS_ETC` for system locations, the refusal of writable, foreign-owned and badly placed directories, modes of created files, a swapped-symlink race (200 runs, no write outside the scratch directory), the incomplete-revert report and the failure message. They do not depend on where the checkout is.

## Legal Disclaimer

**By using this software, you acknowledge that:**

1. You may become an "operating system provider" under California Civil Code § 1798.500(g).
2. You may be subject to civil penalties under § 1798.503(a) of up to **$2,500 per affected child** per negligent violation, or **$7,500 per affected child** per intentional violation.
3. This software intentionally does not comply with the age verification requirements of AB 1043.
4. **This is not legal advice.** Consult an attorney before deploying this on systems subject to California jurisdiction.

## Legal References

- [AB 1043 — Digital Age Assurance Act (Full Text)](https://leginfo.legislature.ca.gov/faces/billNavClient.xhtml?bill_id=202320240AB1043)
- [California Civil Code § 1798.500–1798.503](https://leginfo.legislature.ca.gov/faces/codes_displaySection.xhtml?sectionNum=1798.500.&lawCode=CIV) — Definitions and requirements for OS providers
- [California AG Consumer Complaint Form](https://oag.ca.gov/contact/consumer-complaint-against-business-or-company) — For reporting noncompliance (including your own)

## License

This project is released into the **public domain** under the [Unlicense](LICENSE).

See [SPDX: Unlicense](https://spdx.org/licenses/Unlicense.html) for details.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Links

- **Ageless Linux (upstream)**: [https://agelesslinux.org](https://agelesslinux.org)
- **This fork**: [https://github.com/DesignForFailure/Ageless-Fedora-Linux-Fork](https://github.com/DesignForFailure/Ageless-Fedora-Linux-Fork)
- **Issue tracker**: [https://github.com/DesignForFailure/Ageless-Fedora-Linux-Fork/issues](https://github.com/DesignForFailure/Ageless-Fedora-Linux-Fork/issues)
