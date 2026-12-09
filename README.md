# 🔐 Secure Google Drive Backup (`rclone crypt` + Linux GUI + MCP Server)

> **Zero-Knowledge, Client-Side Encrypted Full-PC Backup & Live Read/Write Cloud Drive for Linux (Ubuntu / Dual-Boot Windows) — with Nautilus Right-Click Sync, Systemd Auto-Mount, and AI Agent (MCP) Integration.**


## Desktop backup picker

![The Secure Backup dialog offering file and folder selection in dry-run mode](docs/screenshots/picker.png)

---

## Verify a small restore first

Use a disposable test folder with a few sample files. Preview the upload with the documented dry-run option, upload the sample, then copy it back from the encrypted remote into a separate local folder. Compare the restored files with the originals before expanding to a full backup.

[Review the backup script](backup-complete-pc.sh) · [Open the example configuration](config.example.sh)

## 🛡️ Why This Exists: True Zero-Knowledge Security

Standard cloud uploads expose your filenames, directory structure, documents, datasets, and source code to the cloud provider—and to anyone who compromises your cloud account.

This project layers **`rclone crypt` client-side encryption** on top of Google Drive (`gdrive:SecureBackup` → `securebackup:`):

| Security Property | What Happens Locally on Your PC | What Google Drive & Attackers See |
| :--- | :--- | :--- |
| **File Contents** | Encrypted locally before upload using **NaCl SecretBox (`XSalsa20` cipher + `Poly1305` MAC)** with per-file random nonces. | Unreadable random binary ciphertext blocks. |
| **Filenames & Folder Names** | Encrypted locally using **AES-256 (EME mode)** + base32/base64 encoding. | Obfuscated random strings (e.g. `9p8k2m...`). |
| **Key Derivation** | Derived locally from two independent secrets—a **Private Encryption Password** + a **Private Salt Password**—using **`scrypt`**. | **Zero keys stored in the cloud.** |
| **If Google Account Is Compromised** | Your local keys remain exclusively on your device / offline recovery vault. | **Attackers cannot view, read, or decrypt a single file or filename** without your encryption password and salt. |
| **Google Cloud Inspection** | All encryption/decryption happens in local RAM via FUSE / `rclone`. | **Google cannot scan, index, or read your files.** |

Because all data is encrypted client-side before leaving your machine, you can safely back up **your complete PC—including secret files** (`.ssh`, `.gnupg`, `.env`, API configs, dotfiles, and private projects)—into a single encrypted vault.

---

## ✨ Key Features

1. **One Unified, Storage-Smart Backup Script ([`backup-complete-pc.sh`](backup-complete-pc.sh))**
   - **Incremental by design (`rclone copy`)**: Only uploads new or modified files; unchanged files already on the cloud are skipped automatically. Never deletes cloud files if a local drive is unmounted.
   - **Includes Secret Files & Dotfiles**: Safely encrypts and backs up `.ssh`, `.gnupg`, `.pki`, `.kaggle`, `.aws`, `.azure`, `.env`, `*.pem`, `*.key`, shell dotfiles, and AI tool configs.
   - **Zero Wasted Storage**: Uses [`exclude-cache-only.txt`](exclude-cache-only.txt) to automatically skip OS binaries (`Windows/`, `Program Files/`), package/runtime caches (`node_modules/`, `.venv/`, `__pycache__/`, `.cache/`, `.gradle/`, `.npm/`, `snap/`, `flatpak/`), compiler build artifacts (`bin/Debug/`, `obj/Debug/`, `.vs/`), browser caches, and recycle bins.
   - **Self-Rotating Logs & Single-Instance Lock**: Automatically caps log files at 5 MB and uses `flock` so duplicate backup runs never collide.

2. **Exact-Path Sync (Nautilus Right-Click & CLI)**
   - Right-click any file or folder in Ubuntu Files (Nautilus) → **Scripts → Upload to Secure Backup** (or run `./backup-complete-pc.sh /path/to/item`).
   - Instead of dumping files into a generic folder, [`map_local_to_remote`](backup-complete-pc.sh) automatically resolves the file's **exact matching remote folder** (e.g., `~/Documents/project/report.pdf` → `securebackup:Ubuntu/Documents/project/report.pdf`) and syncs it right where it belongs.
   - Tapping the script directly with no file selected opens a graphical Zenity dialog to pick files, pick a folder, or trigger a full PC backup.

3. **Live Read/Write Encrypted Mount (`~/SecureBackup`) with Auto-Upload**
   - Managed by a persistent `systemd` user service ([`systemd/secure-backup-mount.service`](systemd/secure-backup-mount.service)) that mounts automatically on login.
   - Stream and browse terabytes of cloud files in Ubuntu Files (Nautilus) **without downloading the backup to your SSD**.
   - **Full Read/Write Support (`--vfs-cache-mode writes --vfs-write-back 3s`)**: Create new folders, edit files, or drag-and-drop files directly inside `~/SecureBackup`—they are automatically encrypted and uploaded to Google Drive within 3 seconds, and the temporary write cache is automatically cleaned up.

4. **Built-in Model Context Protocol (MCP) Server ([`mcp-server/secure_backup_mcp.py`](mcp-server/secure_backup_mcp.py))**
   - Zero-dependency Python 3 stdio MCP server for AI agents (**Google Antigravity**, **Claude Code**, **Cursor**, **Cline**, **Codex**).
   - Provides `backup_status`, `backup_upload_path`, `backup_mount_control`, `backup_list_remote`, and `backup_restore_path` tools without ever reading or exposing `rclone.conf` tokens or encryption passwords.

---

## 🏗️ Architecture

```mermaid
flowchart TD
    subgraph LocalPC["Local PC (Ubuntu Linux + Dual-Boot Windows NTFS)"]
        Home["Linux Home + Secret Dotfiles (~/.ssh, .env, Projects)"]
        Win["Windows C: & D: Partitions (Study, Media, Workspaces)"]
        Nautilus["Ubuntu Files (Nautilus)\nRight-Click -> Upload to Secure Backup"]
        FuseMount["~/SecureBackup (FUSE3 Read/Write Mount)\nCreate / Edit / Paste -> Auto-Upload (3s)"]
        MCP["MCP Server (secure_backup_mcp.py)\nAI Agent Control"]
    end

    subgraph CryptoLayer["Local Client-Side Encryption (rclone crypt: securebackup:)"]
        Filter["Storage-Smart Filter (exclude-cache-only.txt)\nSkips node_modules, .venv, caches, OS junk"]
        PathMap["Exact-Path Mapper (map_local_to_remote)\nPreserves exact directory hierarchy"]
        Crypt["NaCl XSalsa20+Poly1305 (File Data)\nAES-256 EME + scrypt (Filenames & Directories)"]
    end

    subgraph Cloud["Google Drive (gdrive:SecureBackup)"]
        Ciphertext["Encrypted Ciphertext Vault\n(Zero-Knowledge: Unreadable by Google or Attackers)"]
    end

    Home --> Filter
    Win --> Filter
    Nautilus --> PathMap
    MCP --> PathMap
    Filter --> PathMap
    PathMap --> Crypt
    FuseMount <--> Crypt
    Crypt <--> Ciphertext
```

---

## 🚀 Quick Start (Human or AI Agent Setup on Any Computer)

### Prerequisites

```bash
sudo apt update && sudo apt install -y rclone fuse3 zenity libnotify-bin
```

### Step 1: Clone & Install

```bash
git clone https://github.com/shohagranasuvo/secure-google-drive-backup.git ~/secure-backup
cd ~/secure-backup
./install.sh
```

### Step 2: Configure `rclone` (One-Time Setup)

> ⚠️ **Security Rule:** Always run `rclone config` directly in your own terminal. **Never paste your OAuth Client Secret, encryption password, or salt password into an AI chat or commit them to Git.**

1. **Create the base Google Drive remote (`gdrive:`):**
   - Run `rclone config` → `n` (New remote) → Name: `gdrive` → Storage: `drive` (Google Drive).
   - Provide your own Google Cloud OAuth Client ID & Secret, select scope `1` (Full access), and authorize in your browser.
2. **Create the client-side encrypted remote (`securebackup:`):**
   - In `rclone config` → `n` (New remote) → Name: `securebackup` → Storage: `crypt` (Encrypt/Decrypt a remote).
   - Remote to encrypt: `gdrive:SecureBackup`
   - Filename encryption: `standard`
   - Directory name encryption: `true`
   - Enter a strong **Password** and a strong **Salt Password** (save both in your offline password manager / recovery vault!).
3. **Start the Read/Write Auto-Mount:**
   ```bash
   systemctl --user enable --now secure-backup-mount.service
   ```

### Step 3: Optional Local Drive Mapping (`config.local.sh`)

If you have dual-boot Windows NTFS partitions or custom directory mappings, copy the example config:

```bash
cp config.example.sh config.local.sh
chmod 600 config.local.sh
nano config.local.sh
```

*(Note: `config.local.sh` is strictly `.gitignore`d so your local usernames, drive serials, and directory paths are never committed to Git.)*

---

## 💻 Usage Guide

### 1. Full PC Incremental Backup (Includes Secret Files, Skips Caches)
```bash
~/secure-backup/backup-complete-pc.sh
```

### 2. Upload Specific File(s) or Folder(s) to Their Exact Remote Folder
```bash
~/secure-backup/backup-complete-pc.sh ~/Documents/Notes.pdf ~/.ssh/config
```

### 3. Graphical File Manager (Nautilus) Workflows
- **Right-Click Upload:** Select any file(s) or folder(s) in **Files** → Right-click → **Scripts → Upload to Secure Backup**.
- **Interactive Picker:** Run `~/secure-backup/backup-complete-pc.sh --pick` (or tap the Nautilus script directly) to open a GUI dialog to pick files, pick a folder, or run a full PC backup.
- **Direct Read/Write Cloud Folder (`~/SecureBackup`):** Open `~/SecureBackup` in **Files**. Create folders, edit files, or paste files directly—they encrypt and auto-upload to Google Drive within 3 seconds.

### 4. Check Status & Cloud Storage Quota
```bash
~/secure-backup/backup-complete-pc.sh --status
```

### 5. Preview Without Uploading (`--dry-run`)
```bash
~/secure-backup/backup-complete-pc.sh --dry-run
```

---

## 🤖 AI Agent & MCP Server Integration

### Connect the MCP Server (Antigravity / Claude Code / Cursor)

Add the following entry to your MCP settings (`mcp_config.json` or `.claude.json`):

```json
{
  "mcpServers": {
    "secure-gdrive-backup": {
      "command": "python3",
      "args": ["/home/YOUR_USERNAME/secure-backup/mcp-server/secure_backup_mcp.py"]
    }
  }
}
```

**Available MCP Tools:**
- `backup_status` — Inspect mount status, active `rclone` transfers, Google Drive quota, and top-level encrypted directories.
- `backup_upload_path` — Encrypt and upload any file/folder to its exact matching remote directory on `securebackup:`.
- `backup_mount_control` — Mount, unmount, or check `~/SecureBackup` (Read/Write auto-upload).
- `backup_list_remote` — List decrypted filenames/folders inside any remote path on `securebackup:`.
- `backup_restore_path` — Decrypt and restore any file/folder from `securebackup:` back to local storage.

### One-Prompt Setup for AI Agents on a New Computer

Give any AI coding agent (Antigravity, Claude Code, Cursor, Codex) this prompt on a new machine:

> *"Read `~/secure-backup/secure-google-drive-backup-handoff.md` and `~/secure-backup/README.md`, install required packages (`rclone`, `fuse3`, `zenity`, `libnotify-bin`), run `./install.sh`, configure `config.local.sh` for my mounted partitions, and register `mcp-server/secure_backup_mcp.py`."*

---

## 🔄 New Computer Recovery / Migration Guide

When setting up a brand-new computer or recovering after hardware failure:
1. Install `rclone` and clone this repository (`git clone ... ~/secure-backup && cd ~/secure-backup && ./install.sh`).
2. Restore your `~/.config/rclone/rclone.conf` from your offline backup **OR** run `rclone config` and recreate `gdrive:` + `securebackup:` (`gdrive:SecureBackup`, `standard` filename encryption, directory encryption `true`) using your saved **Encryption Password** and **Salt Password**.
3. Run `~/.local/bin/secure-backup-mount` — your entire multi-terabyte backup is immediately browsable at `~/SecureBackup` without downloading the whole cloud drive!
4. To restore a specific folder to local disk:
   ```bash
   rclone copy securebackup:Ubuntu/Documents ~/Documents --progress
   ```

---

## 📁 Repository Structure

```text
secure-backup/
├── README.md                                 # Complete user & architecture documentation
├── secure-google-drive-backup-handoff.md     # Full AI Agent context & engineering handoff
├── backup-complete-pc.sh                     # Unified single script (exact-path + full PC + secrets)
├── exclude-cache-only.txt                    # Storage-smart filter (skips caches/OS, keeps secrets)
├── config.example.sh                         # Template for private local drive/folder mappings
├── install.sh                                # One-command installer for scripts, systemd & desktop apps
├── mcp-server/
│   └── secure_backup_mcp.py                  # Zero-dependency Python MCP server for AI agents
├── scripts/
│   ├── Upload to Secure Backup               # Nautilus right-click & interactive Zenity script
│   ├── secure-backup-upload-selected         # Terminal progress wrapper
│   ├── secure-backup-mount                   # Read/Write auto-upload mount helper
│   └── secure-backup-unmount                 # Clean unmount helper
└── systemd/
    └── secure-backup-mount.service           # Systemd user service for persistent Read/Write mount
```
