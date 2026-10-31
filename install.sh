#!/usr/bin/env bash
# ==============================================================================
# One-Command Installer for Secure Google Drive Backup
# Installs:
#   - ~/.local/bin/secure-backup-gui (Graphical Control Center App)
#   - ~/.local/bin/secure-backup-mount
#   - ~/.local/bin/secure-backup-unmount
#   - ~/.local/bin/secure-backup-upload-selected
#   - ~/.local/share/nautilus/scripts/Upload to Secure Backup
#   - ~/.config/systemd/user/secure-backup-mount.service
#   - ~/.local/share/applications/secure-backup.desktop
#   - ~/.local/share/applications/secure-backup-disconnect.desktop
#   - ~/Desktop/Secure-Backup.desktop
# ==============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "============================================================"
echo "Installing Secure Google Drive Backup Integration..."
echo "Repository: $REPO_DIR"
echo "============================================================"

mkdir -p "$HOME/.local/bin"
mkdir -p "$HOME/.local/share/nautilus/scripts"
mkdir -p "$HOME/.local/share/applications"
mkdir -p "$HOME/.config/systemd/user"
mkdir -p "$HOME/.local/state/rclone"
mkdir -p "$HOME/.cache/rclone-vfs"
mkdir -p "$HOME/SecureBackup"

chmod +x "$REPO_DIR/backup-complete-pc.sh"
chmod +x "$REPO_DIR/mcp-server/secure_backup_mcp.py"

install -m 755 "$REPO_DIR/scripts/secure-backup-gui" "$HOME/.local/bin/secure-backup-gui"
install -m 755 "$REPO_DIR/scripts/secure-backup-mount" "$HOME/.local/bin/secure-backup-mount"
install -m 755 "$REPO_DIR/scripts/secure-backup-unmount" "$HOME/.local/bin/secure-backup-unmount"
install -m 755 "$REPO_DIR/scripts/secure-backup-upload-selected" "$HOME/.local/bin/secure-backup-upload-selected"
install -m 755 "$REPO_DIR/scripts/Upload to Secure Backup" "$HOME/.local/share/nautilus/scripts/Upload to Secure Backup"
install -m 644 "$REPO_DIR/systemd/secure-backup-mount.service" "$HOME/.config/systemd/user/secure-backup-mount.service"

cat > "$HOME/.local/share/applications/secure-backup.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Secure Backup
GenericName=Encrypted Google Drive Backup Control Center
Comment=Open SecureBackup folder, upload files/folders to exact paths, run Full PC Backup, or check cloud storage quota
Exec=$HOME/.local/bin/secure-backup-gui
Icon=drive-multidisk
Terminal=false
Categories=Utility;Archiving;System;
Keywords=backup;google;drive;rclone;encrypt;cloud;
StartupNotify=true
EOF

if [ -d "$HOME/Desktop" ]; then
    cp -f "$HOME/.local/share/applications/secure-backup.desktop" "$HOME/Desktop/Secure-Backup.desktop"
    chmod +x "$HOME/Desktop/Secure-Backup.desktop"
    gio set "$HOME/Desktop/Secure-Backup.desktop" metadata::trusted true 2>/dev/null || true
fi

cat > "$HOME/.local/share/applications/secure-backup-disconnect.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Disconnect Secure Backup
Comment=Unmount encrypted Google Drive backup
Exec=$HOME/.local/bin/secure-backup-unmount
Icon=network-offline
Terminal=false
Categories=Utility;Archiving;
EOF

if command -v systemctl >/dev/null 2>&1; then
    systemctl --user daemon-reload 2>/dev/null || true
    if rclone listremotes 2>/dev/null | grep -q '^securebackup:$'; then
        systemctl --user enable --now secure-backup-mount.service 2>/dev/null || true
    else
        echo "NOTE: 'securebackup:' remote not yet configured in rclone."
        echo "      Run 'rclone config' to set up gdrive: and securebackup:, then run:"
        echo "      systemctl --user enable --now secure-backup-mount.service"
    fi
fi

echo
echo "✅ Installation complete!"
echo "  - Desktop & Menu App    : Secure Backup Control Center ($HOME/.local/bin/secure-backup-gui)"
echo "  - Unified backup script : $REPO_DIR/backup-complete-pc.sh"
echo "  - Nautilus menu action  : Right-click -> Scripts -> Upload to Secure Backup"
echo "  - Encrypted Mount Folder: $HOME/SecureBackup (Read/Write Auto-Upload)"
echo "  - MCP Server            : $REPO_DIR/mcp-server/secure_backup_mcp.py"
