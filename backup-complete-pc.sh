#!/usr/bin/env bash
# ==============================================================================
# Unified Secure Backup Script (Exact Path Sync + Complete PC + Secret Files)
# Client-Side Encrypted Backup via rclone crypt (Zero-Knowledge Cloud Storage)
#
# Usage:
#   1) Upload specific file(s)/folder(s) to their EXACT matching remote folder:
#        ~/secure-backup/backup-complete-pc.sh /path/to/file1 /path/to/folder2
#   2) Interactive GUI file/folder picker:
#        ~/secure-backup/backup-complete-pc.sh --pick
#   3) Complete PC incremental backup (Linux Home + Dual-Boot Drives + Secrets):
#        ~/secure-backup/backup-complete-pc.sh
#   4) Dry-run preview (no data uploaded):
#        ~/secure-backup/backup-complete-pc.sh --dry-run
#   5) Check status, mount state & cloud storage quota:
#        ~/secure-backup/backup-complete-pc.sh --status
# ==============================================================================

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load private local machine configuration if present (git-ignored)
if [ -f "$SCRIPT_DIR/config.local.sh" ]; then
    # shellcheck disable=SC1091
    source "$SCRIPT_DIR/config.local.sh"
fi

REMOTE="${SECURE_BACKUP_REMOTE:-securebackup:}"
UNDERLYING_REMOTE="${SECURE_BACKUP_GDRIVE_REMOTE:-gdrive:}"
FILTER="${SECURE_BACKUP_FILTER:-$SCRIPT_DIR/exclude-cache-only.txt}"
LOG="${SECURE_BACKUP_LOG:-$SCRIPT_DIR/backup-complete-pc.log}"
LOCKFILE="$SCRIPT_DIR/.backup.lock"

C="${SECURE_BACKUP_WIN_C:-/run/media/$USER/Windows-OS}"
N="${SECURE_BACKUP_WIN_D:-/run/media/$USER/Data-Volume}"
U="${SECURE_BACKUP_HOME:-$HOME}"
W="${SECURE_BACKUP_WIN_USER:-$C/Users/$USER}"

if ! declare -p SECURE_BACKUP_CUSTOM_MAPPINGS >/dev/null 2>&1; then
    SECURE_BACKUP_CUSTOM_MAPPINGS=()
fi
if ! declare -p SECURE_BACKUP_WIN_C_FOLDERS >/dev/null 2>&1; then
    SECURE_BACKUP_WIN_C_FOLDERS=(
        "$W/Desktop"
        "$W/Documents"
        "$W/Downloads"
        "$W/Pictures"
        "$W/Videos"
    )
fi
if ! declare -p SECURE_BACKUP_WIN_D_FOLDERS >/dev/null 2>&1; then
    SECURE_BACKUP_WIN_D_FOLDERS=()
fi

DRY_RUN_FLAG=()
if [ "${1:-}" = "--dry-run" ]; then
    DRY_RUN_FLAG=(--dry-run)
    shift
fi

RCLONE_COMMON_ARGS=(
    --transfers 8
    --checkers 16
    --drive-chunk-size 64M
    --retries 10
    --low-level-retries 20
    --fast-list
    --progress
    --log-level NOTICE
    --log-file "$LOG"
    --stats 30s
    "${DRY_RUN_FLAG[@]}"
)

notify_user() {
    local title="$1"
    local msg="$2"
    if command -v notify-send >/dev/null 2>&1; then
        notify-send "$title" "$msg" 2>/dev/null || true
    fi
}

if ! command -v rclone >/dev/null 2>&1; then
    echo "ERROR: rclone is not installed."
    notify_user "Secure Backup Error" "rclone is not installed."
    exit 1
fi

mkdir -p "$SCRIPT_DIR"

# Keep log file under 5 MB so it never wastes local SSD storage
if [ -f "$LOG" ] && [ "$(stat -c%s "$LOG" 2>/dev/null || echo 0)" -gt 5242880 ]; then
    tail -c 1048576 "$LOG" > "${LOG}.tmp" && mv -f "${LOG}.tmp" "$LOG"
fi
touch "$LOG"

# ------------------------------------------------------------------------------
# Mode 0: Status check (--status)
# ------------------------------------------------------------------------------
if [ "${1:-}" = "--status" ]; then
    echo "============================================================"
    echo "SECURE BACKUP STATUS"
    echo "============================================================"
    if mountpoint -q "$HOME/SecureBackup"; then
        echo "Mount ($HOME/SecureBackup): CONNECTED (Read/Write Auto-Upload)"
    else
        echo "Mount ($HOME/SecureBackup): DISCONNECTED"
    fi
    echo
    echo "Active rclone processes:"
    pgrep -a rclone || echo "  (none)"
    echo
    echo "Google Drive Storage Quota ($UNDERLYING_REMOTE):"
    rclone about "$UNDERLYING_REMOTE" 2>/dev/null || echo "  (unable to query quota)"
    echo
    echo "Top-level Encrypted Folders ($REMOTE):"
    rclone lsd "$REMOTE" 2>/dev/null || echo "  (unable to list remote)"
    exit 0
fi

# ------------------------------------------------------------------------------
# Map any local path on Ubuntu / Windows C / Windows D to its EXACT remote path
# ------------------------------------------------------------------------------
map_local_to_remote() {
    local item
    item="$(realpath -s "$1")"

    local prefix remote_prefix sub
    local mappings=(
        "${SECURE_BACKUP_CUSTOM_MAPPINGS[@]}"
        "$W/AppData/Roaming/Code/User|Windows-Settings/VSCode"
        "$W/AppData/Local/Google/Chrome/User Data/Default|Windows-Browsers/Chrome"
        "$W/AppData/Local/BraveSoftware/Brave-Browser/User Data/Default|Windows-Browsers/Brave"
        "$W/AppData/Local/Microsoft/Edge/User Data|Windows-Browsers/Edge"
        "$C|Windows-C"
        "$N|Windows-D"
        "$U|Ubuntu"
    )

    local entry
    for entry in "${mappings[@]}"; do
        [ -z "$entry" ] && continue
        prefix="${entry%%|*}"
        remote_prefix="${entry#*|}"
        if [ "$item" = "$prefix" ]; then
            printf '%s\n' "$remote_prefix"
            return 0
        elif [[ "$item" == "$prefix/"* ]]; then
            sub="${item#"$prefix/"}"
            printf '%s/%s\n' "$remote_prefix" "$sub"
            return 0
        fi
    done

    printf 'System/%s\n' "${item#/}"
}

# ------------------------------------------------------------------------------
# Helper: Sync/Upload individual file or folder into its EXACT remote location
# ------------------------------------------------------------------------------
upload_single_item() {
    local item="$1"
    if [ ! -e "$item" ]; then
        echo "SKIPPED (not found): $item"
        return 1
    fi

    local abs_item base dest_path
    abs_item="$(realpath -s "$item")"
    base="$(basename "$abs_item")"
    dest_path="$(map_local_to_remote "$abs_item")"

    echo "============================================================"
    echo "Source     : $abs_item"
    echo "Destination: ${REMOTE}${dest_path}"
    echo "============================================================"
    notify_user "Secure Backup" "Uploading $base -> $dest_path"

    local rc=0
    if [ -d "$abs_item" ]; then
        rclone copy "$abs_item" "${REMOTE}${dest_path}" \
            --filter-from "$FILTER" \
            "${RCLONE_COMMON_ARGS[@]}" || rc=$?
    else
        rclone copyto "$abs_item" "${REMOTE}${dest_path}" \
            --drive-chunk-size 64M \
            --retries 10 \
            --low-level-retries 20 \
            --progress \
            --log-level NOTICE \
            --log-file "$LOG" \
            "${DRY_RUN_FLAG[@]}" || rc=$?
    fi

    if [ $rc -eq 0 ]; then
        echo "SUCCESS: Uploaded $abs_item -> ${REMOTE}${dest_path}"
        notify_user "Secure Backup" "Uploaded to $dest_path"
    else
        echo "ERROR: Failed to upload $abs_item (exit code $rc)"
        notify_user "Secure Backup Error" "Failed to upload: $base"
    fi
    return $rc
}

# ------------------------------------------------------------------------------
# Mode 1: Interactive file picker (--pick)
# ------------------------------------------------------------------------------
if [ "${1:-}" = "--pick" ]; then
    if command -v zenity >/dev/null 2>&1; then
        CHOICE=$(zenity --list --radiolist \
            --title="Secure Backup" \
            --text="What would you like to upload to Secure Backup (encrypted)?" \
            --column="Select" --column="Action" --column="Description" \
            TRUE "files" "Upload file(s) to their exact matching remote folder" \
            FALSE "folder" "Upload a folder to its exact matching remote folder" \
            FALSE "pc" "Backup Complete PC (Ubuntu + Windows + Secrets)" \
            --width=580 --height=280 2>/dev/null || true)

        case "$CHOICE" in
            files)
                mapfile -t PICKED < <(zenity --file-selection --multiple --separator=$'\n' --title="Select File(s) to Upload" 2>/dev/null || true)
                [ "${#PICKED[@]}" -gt 0 ] && set -- "${PICKED[@]}" || exit 0
                ;;
            folder)
                PICKED_DIR=$(zenity --file-selection --directory --title="Select Folder to Upload" 2>/dev/null || true)
                [ -n "$PICKED_DIR" ] && set -- "$PICKED_DIR" || exit 0
                ;;
            pc)
                set --
                ;;
            *)
                exit 0
                ;;
        esac
    fi
fi

# ------------------------------------------------------------------------------
# Mode 2: If file/folder paths were passed as arguments, upload only those items
# ------------------------------------------------------------------------------
if [ "$#" -gt 0 ] && [ "${1:-}" != "--full" ]; then
    OVERALL_RC=0
    for ITEM in "$@"; do
        [ -z "$ITEM" ] && continue
        upload_single_item "$ITEM" || OVERALL_RC=1
    done
    echo
    echo "Finished uploading selected item(s). Log: $LOG"
    exit $OVERALL_RC
fi

# ------------------------------------------------------------------------------
# Mode 3: Complete PC Backup (New/Changed Files + Secret Files in Exact Folders)
# Prevent duplicate full-backup runs using flock
# ------------------------------------------------------------------------------
exec 9>"$LOCKFILE"
if ! flock -n 9; then
    echo "Another Complete PC Backup is already running. Exiting to avoid duplicate uploads."
    notify_user "Secure Backup" "Complete PC Backup is already running."
    exit 0
fi

echo "============================================================"
echo "STARTING COMPLETE PC ENCRYPTED BACKUP (WITH SECRET FILES)"
echo "Remote: $REMOTE"
echo "Filter: $FILTER"
echo "Log   : $LOG"
echo "============================================================"
notify_user "Secure Backup" "Starting Complete PC Backup (with secret files)..."

copy_dir() {
    local src="$1"
    local dest="${2:-$(map_local_to_remote "$src")}"
    if [ -d "$src" ]; then
        echo
        echo ">>> Syncing directory (new/updated files): $src -> ${REMOTE}${dest}"
        rclone copy "$src" "${REMOTE}${dest}" \
            --filter-from "$FILTER" \
            "${RCLONE_COMMON_ARGS[@]}"
    else
        echo "SKIPPED (not mounted or not found): $src"
    fi
}

copy_file() {
    local src="$1"
    local dest="${2:-$(map_local_to_remote "$src")}"
    if [ -f "$src" ]; then
        echo ">>> Syncing file: $src -> ${REMOTE}${dest}"
        rclone copyto "$src" "${REMOTE}${dest}" \
            --drive-chunk-size 64M \
            --retries 10 \
            --low-level-retries 20 \
            --progress \
            --log-level NOTICE \
            --log-file "$LOG" \
            "${DRY_RUN_FLAG[@]}"
    fi
}

# 1. SECRET FILES & DOTFILES (In their exact Ubuntu/ & Windows-C/ folders)
echo
echo "--- [1/5] Backing up Secret Files, Keys & Configs ---"
SECRET_DIRS=(
    ".ssh"
    ".gnupg"
    ".pki"
    ".kaggle"
    ".aws"
    ".azure"
    ".wakatime"
    ".omniroute"
    ".claude"
    ".gemini"
    ".codex"
    ".continue"
    ".copilot"
    ".cline"
    ".roo"
    ".augment"
    ".openclaw"
    ".config/rclone"
    ".config/gh"
)
for SDIR in "${SECRET_DIRS[@]}"; do
    [ -d "$U/$SDIR" ] && copy_dir "$U/$SDIR"
done

SECRET_FILES=(
    ".bashrc"
    ".bash_aliases"
    ".bash_history"
    ".profile"
    ".zshrc"
    ".gitconfig"
    ".wakatime.cfg"
    ".claude.json"
    ".clinerules"
    ".cursorrules"
    ".roorules"
    ".packettracer"
)
for SFILE in "${SECRET_FILES[@]}"; do
    [ -f "$U/$SFILE" ] && copy_file "$U/$SFILE"
done

if [ -d "$W" ]; then
    for WSDIR in ".ssh" ".gnupg" ".aws" ".kaggle" ".azure" ".fcc"; do
        [ -d "$W/$WSDIR" ] && copy_dir "$W/$WSDIR"
    done
fi

# 2. UBUNTU HOME FOLDERS (Preserving exact remote paths)
echo
echo "--- [2/5] Backing up Ubuntu Home ---"
for ITEM in "$U"/*; do
    [ -e "$ITEM" ] || continue
    NAME="$(basename "$ITEM")"
    case "$NAME" in
        "SecureBackup"|"snap"|"subtitle-env")
            continue
            ;;
    esac
    if [ -d "$ITEM" ]; then
        copy_dir "$ITEM"
    elif [ -f "$ITEM" ]; then
        copy_file "$ITEM"
    fi
done
copy_dir "$U/.local/bin"
copy_dir "$U/.local/share/nautilus/scripts"
copy_dir "$U/.local/share/applications"

# 3. WINDOWS C: PARTITION (Preserving exact remote paths)
echo
echo "--- [3/5] Backing up Windows C: Partition ---"
if [ -d "$C" ]; then
    for WC_DIR in "${SECURE_BACKUP_WIN_C_FOLDERS[@]}"; do
        [ -n "$WC_DIR" ] && copy_dir "$WC_DIR"
    done
else
    echo "SKIPPED Windows C: ($C is not mounted)"
fi

# 4. WINDOWS D: PARTITION (Preserving exact remote paths)
echo
echo "--- [4/5] Backing up Windows D: Partition ---"
if [ -d "$N" ]; then
    for WD_DIR in "${SECURE_BACKUP_WIN_D_FOLDERS[@]}"; do
        [ -n "$WD_DIR" ] && copy_dir "$WD_DIR"
    done

    for ITEM in "$N"/*; do
        [ -e "$ITEM" ] || continue
        NAME="$(basename "$ITEM")"
        case "$NAME" in
            '$RECYCLE.BIN'|'.Trash-1000'|'System Volume Information'|'D drive')
                continue
                ;;
        esac
        # Skip if already synced in SECURE_BACKUP_WIN_D_FOLDERS
        ALREADY_DONE=0
        for WD_DIR in "${SECURE_BACKUP_WIN_D_FOLDERS[@]}"; do
            if [ "$ITEM" = "$WD_DIR" ]; then
                ALREADY_DONE=1
                break
            fi
        done
        [ "$ALREADY_DONE" -eq 1 ] && continue

        if [ -d "$ITEM" ]; then
            copy_dir "$ITEM"
        elif [ -f "$ITEM" ]; then
            copy_file "$ITEM"
        fi
    done
else
    echo "SKIPPED Windows D: ($N is not mounted)"
fi

# 5. BROWSER BOOKMARKS, HISTORY & VSCODE SETTINGS
echo
echo "--- [5/5] Backing up Browser Bookmarks/History & VSCode Settings ---"
browsercopy() {
    local src="$1"
    local dest
    dest="$(map_local_to_remote "$src")"
    if [ -d "$src" ]; then
        echo ">>> Syncing browser data: $src -> ${REMOTE}${dest}"
        rclone copy "$src" "${REMOTE}${dest}" \
            --include "Bookmarks" \
            --include "History" \
            --include "History-wal" \
            --include "History-shm" \
            --exclude "*" \
            "${RCLONE_COMMON_ARGS[@]}"
    fi
}

if [ -d "$W" ]; then
    browsercopy "$W/AppData/Local/Google/Chrome/User Data/Default"
    browsercopy "$W/AppData/Local/BraveSoftware/Brave-Browser/User Data/Default"
    for PROFILE in Default "Profile 3" "Profile 4" "Profile 5" "Profile 6"; do
        browsercopy "$W/AppData/Local/Microsoft/Edge/User Data/$PROFILE"
    done

    VS="$W/AppData/Roaming/Code/User"
    for FILE in keybindings.json settings.json; do
        [ -f "$VS/$FILE" ] && copy_file "$VS/$FILE"
    done
    [ -d "$VS/snippets" ] && copy_dir "$VS/snippets"
fi

echo
echo "============================================================"
echo "COMPLETE PC BACKUP FINISHED!"
echo "Log file: $LOG"
echo "============================================================"
notify_user "Secure Backup" "Complete PC Backup finished!"
