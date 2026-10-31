# ==============================================================================
# Example Local Configuration (Copy to config.local.sh to customize)
# config.local.sh is git-ignored so your local drive paths stay private.
# ==============================================================================

SECURE_BACKUP_REMOTE="securebackup:"
SECURE_BACKUP_GDRIVE_REMOTE="gdrive:"

# Optional: Dual-boot Windows NTFS partition mount points
SECURE_BACKUP_WIN_C="/run/media/$USER/Windows-OS"
SECURE_BACKUP_WIN_D="/run/media/$USER/Data-Volume"
SECURE_BACKUP_HOME="$HOME"
SECURE_BACKUP_WIN_USER="$SECURE_BACKUP_WIN_C/Users/YourWindowsUser"

# Optional custom path mappings ("local_full_path|remote_relative_path")
SECURE_BACKUP_CUSTOM_MAPPINGS=(
    "$SECURE_BACKUP_WIN_USER/Projects|Windows-C/Projects"
    "$SECURE_BACKUP_WIN_USER/AppData/Roaming/Code/User|Windows-Settings/VSCode"
)

# Optional list of Windows C directories to back up during full PC backup
SECURE_BACKUP_WIN_C_FOLDERS=(
    "$SECURE_BACKUP_WIN_USER/Desktop"
    "$SECURE_BACKUP_WIN_USER/Documents"
    "$SECURE_BACKUP_WIN_USER/Downloads"
    "$SECURE_BACKUP_WIN_USER/Pictures"
    "$SECURE_BACKUP_WIN_USER/Videos"
)

# Optional list of Windows D directories to back up first during full PC backup
SECURE_BACKUP_WIN_D_FOLDERS=()
