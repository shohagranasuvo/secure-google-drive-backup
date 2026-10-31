# Secure Google Drive Backup — Complete Project Handoff & AI Agent Context

**Last updated:** 2026-10-31  
**Purpose:** Read this document before modifying the backup architecture, adding scripts, troubleshooting mounts, or setting up this system on a new computer in any future AI-agent session.

---

## 1. Goal & Zero-Knowledge Security Architecture

The system provides a zero-knowledge, client-side encrypted cloud backup and live Read/Write cloud filesystem over a multi-terabyte Google Drive / Google One plan, integrated directly into Ubuntu Linux (`Files` / Nautilus), `systemd`, and AI agents via MCP.

```text
Linux Home + Secret Dotfiles + Dual-Boot Windows NTFS Partitions
            |
            | 1. Storage-Smart Filter (exclude-cache-only.txt)
            |    (Skips OS files, node_modules, .venv, caches, build artifacts)
            | 2. Exact-Path Mapper (map_local_to_remote)
            |    (Maps every local file/folder to its exact cloud path)
            v
rclone crypt remote: securebackup:
            |
            | Encrypts file contents (NaCl XSalsa20 + Poly1305)
            | Encrypts filenames & directory names (AES-256 EME + scrypt)
            | Uses two independent local secrets: Password + Salt Password
            v
Google Drive: gdrive:SecureBackup (Zero-Knowledge Ciphertext)
```

### Why Google & Attackers Cannot Read Your Data
1. **End-to-End Client-Side Encryption:** Every file is encrypted in local memory before upload using `rclone crypt` (`XSalsa20` + `Poly1305` authenticated encryption for file streams; `AES-256` EME mode for file and directory names).
2. **Dual-Secret Key Derivation (`scrypt`):** Decryption requires both the private **Encryption Password** and the private **Salt Password**, which never leave the local machine.
3. **Protection Against Account Compromise:** Even if a Google account is compromised or inspected by the cloud provider, only unreadable ciphertext and scrambled filenames exist on Google Drive.
4. **Safe Secret Backup:** Because encryption happens locally before upload, sensitive local configuration files and keys (`.ssh`, `.gnupg`, `.pki`, `.kaggle`, `.aws`, `.azure`, `.env`, `*.pem`, `*.key`, shell dotfiles, and AI agent configurations) can be safely backed up inside `securebackup:`.

---

## 2. Evolution of the System (Phase 1 → Phase 6)

### Phase 1: Rclone OAuth & Crypt Initialization
- Created `gdrive:` using a private Google Cloud OAuth Client ID and Secret.
- Created `securebackup:` (`rclone crypt`) wrapping `gdrive:SecureBackup` with:
  - `filename_encryption = standard`
  - `directory_name_encryption = true`
  - Fresh, privately generated password and salt password (never shared in chat or logs).
- *(Note: An older test remote `encrypted:` wrapping `gdrive:EncryptedBackup` was retired during initial setup and is never used.)*

### Phase 2: Initial Bulk Upload & Storage Optimization
- Initially, multiple separate scripts (`dry-run.sh`, `upload.sh`, `study-upload.sh`, `large-files-upload.sh`, `large-all-upload.sh`, `largest-first.py`) and a 214 MB SQLite database (`largest-first.db`) plus 60+ MB verbose `INFO` logs were created.
- **Optimization (Phase 6):** Consolidated all backup workflows into **one single unified script** (`backup-complete-pc.sh` with `upload.sh` symlinked for backward compatibility), deleted the redundant scripts and 280+ MB of temporary index/log files, switched bulk logging to `--log-level NOTICE` with automatic 5 MB log rotation, and added `flock` single-instance locking.

### Phase 3: Fixing Nautilus Right-Click & Interactive Upload on Ubuntu 24.10+ / 26.04
- **Root Cause Found:** Ubuntu 26.04 uses **`ptyxis`** (`/usr/bin/ptyxis`) as the default GNOME terminal instead of `gnome-terminal`. The original Nautilus script called `gnome-terminal -- ...`, which silently failed with exit code 127 (`command not found`).
- **Additional UX Fix:** Tapping or executing `Upload to Secure Backup` directly inside `~/.local/share/nautilus/scripts` (without right-clicking an external file) passed an empty selection or the script path itself.
- **Solution Implemented in `scripts/Upload to Secure Backup`:**
  1. Automatically detects and launches the installed terminal emulator (`ptyxis --new-window --`, falling back to `gnome-terminal`, `kgx`, `x-terminal-emulator`, or `xterm`).
  2. Filters out empty lines and ignores paths inside `~/.local/share/nautilus/scripts`.
  3. If launched with no pre-selected files, opens a graphical `zenity` dialog allowing the user to pick file(s), pick a folder, or run the Complete PC Backup.

### Phase 4: Exact-Path Sync (`map_local_to_remote`)
- Initially, the right-click helper uploaded files into a generic `securebackup:Uploads/<basename>` directory.
- **Solution Implemented:** Added `map_local_to_remote` in `backup-complete-pc.sh` so any selected file or folder is mapped to its **exact matching remote path** on `securebackup:`:
  - Files inside `$HOME/...` map to `securebackup:Ubuntu/<relative-path>` (plus any custom directory aliases defined in `config.local.sh`).
  - Files on the Windows C: mount map to `securebackup:Windows-C/<relative-path>` (preserving custom aliases such as `Windows-C/Research`, `Windows-C/ALL-from-Ubuntu`, `Windows-Browsers/*`, `Windows-Settings/VSCode/*`).
  - Files on the Windows D: mount map to `securebackup:Windows-D/<relative-path>`.

### Phase 5: Read/Write FUSE Mount (`~/SecureBackup`) with Systemd Auto-Upload
- Initially, `~/SecureBackup` was mounted with `--read-only --vfs-cache-mode off`, preventing users from creating folders or saving/pasting files directly inside `~/SecureBackup`.
- **Solution Implemented:**
  - Created `~/.config/systemd/user/secure-backup-mount.service` (template in `systemd/secure-backup-mount.service`) and updated `~/.local/bin/secure-backup-mount`.
  - Removed `--read-only` and enabled `--vfs-cache-mode writes --vfs-write-back 3s --vfs-cache-max-age 5m --vfs-cache-max-size 2G`.
  - Any folder or file created, edited, or pasted inside `~/SecureBackup` now encrypts and auto-uploads to `securebackup:` within 3 seconds, and the local write buffer is automatically evicted after upload so local SSD space is never wasted.

### Phase 6: Privacy Separation & MCP Server Integration
- Separated machine-specific paths (local usernames, NTFS partition UUIDs, and custom folder aliases) into an untracked, `.gitignore`d `config.local.sh` (`chmod 600`), while providing `config.example.sh` for new machines.
- Created `mcp-server/secure_backup_mcp.py`, a zero-dependency Python 3 Model Context Protocol (MCP) server exposing safe backup, mount, listing, and restore tools to AI agents without reading or exposing credentials.

---

## 3. Core Files & Components

| File Path | Purpose |
| :--- | :--- |
| `backup-complete-pc.sh` | Single unified script for exact-path file/folder upload (`./backup-complete-pc.sh <path>`), GUI picker (`--pick`), dry-run (`--dry-run`), status (`--status`), and full PC incremental backup (including secret files). |
| `exclude-cache-only.txt` | Storage-smart rclone filter file. Excludes `~/SecureBackup` FUSE mount, OS directories, Trash, `node_modules`, `.venv`, `__pycache__`, `.cache`, `snap`, `flatpak`, `bin/Debug`, `obj/Debug`, `.vs`, and browser caches while **retaining secret/config files**. |
| `config.example.sh` | Sanitized template for local partition mount paths and custom folder mappings. |
| `config.local.sh` | *(Git-ignored, local only)* Machine-specific partition mounts and directory mappings. |
| `install.sh` | One-command installer that sets up `~/.local/bin/*`, `~/.local/share/nautilus/scripts/Upload to Secure Backup`, `~/.config/systemd/user/secure-backup-mount.service`, and desktop launcher entries. |
| `mcp-server/secure_backup_mcp.py` | Zero-dependency stdio MCP server for AI coding agents. |
| `scripts/Upload to Secure Backup` | Nautilus context-menu and standalone Zenity launcher script (`ptyxis`-compatible). |
| `scripts/secure-backup-mount` | Starts `secure-backup-mount.service` (Read/Write auto-upload FUSE mount at `~/SecureBackup`). |
| `scripts/secure-backup-unmount` | Stops `secure-backup-mount.service` and unmounts `~/SecureBackup` cleanly. |
| `systemd/secure-backup-mount.service` | Systemd user unit that keeps `~/SecureBackup` mounted with Read/Write auto-upload across logins and network reconnects. |

---

## 4. Instructions for Future AI Agents Setting Up a New Computer

When asked to set up or restore this system on a new Linux machine:

1. **Install System Dependencies:**
   ```bash
   sudo apt update && sudo apt install -y rclone fuse3 zenity libnotify-bin
   ```
2. **Run the Installer:**
   ```bash
   cd ~/secure-backup
   ./install.sh
   ```
3. **Configure Local Partition Paths (`config.local.sh`):**
   - Inspect mounted drives (`lsblk -f` or `ls -la /run/media/$USER`).
   - Copy `config.example.sh` to `config.local.sh` (`chmod 600 config.local.sh`) and set `SECURE_BACKUP_WIN_C`, `SECURE_BACKUP_WIN_D`, and any custom folder mappings.
4. **Verify `rclone` Remotes (`gdrive:` and `securebackup:`):**
   - Run `rclone listremotes`.
   - If `securebackup:` is not configured yet, instruct the user to either restore `~/.config/rclone/rclone.conf` from their secure offline backup or run `rclone config` in their own terminal.
   - **NEVER ask the user to paste their OAuth secret, crypt password, or salt password into chat.**
5. **Enable & Verify Read/Write Mount:**
   ```bash
   systemctl --user daemon-reload
   systemctl --user enable --now secure-backup-mount.service
   ~/secure-backup/backup-complete-pc.sh --status
   ```
6. **Register the MCP Server (Optional):**
   - Point the IDE/CLI agent's MCP configuration to `python3 ~/secure-backup/mcp-server/secure_backup_mcp.py`.

---

## 5. Strict Security & Safety Rules for AI Agents

1. **Zero Secret Exposure:** Never read, print, log, or commit `~/.config/rclone/rclone.conf`, OAuth tokens, crypt passwords, or salt passwords.
2. **Zero Privacy Leakage in Git:** Never commit `config.local.sh`, `.log` files, `.db` files, local usernames, drive serial numbers, or personal directory listings to Git. Always run `git status` and `git diff` before pushing.
3. **Never Run Destructive Cloud Commands:** Always use `rclone copy` / `rclone copyto` in automated scripts. Never replace `rclone copy` with `rclone sync` or `rclone purge` in full-PC scripts, so unmounted drives can never cause cloud deletions.
4. **Prevent Recursive Mount Backups:** Always ensure `- /SecureBackup/**` and `- SecureBackup/**` remain at the top of `exclude-cache-only.txt` so backing up `$HOME` never backs up the mounted cloud drive into itself.
