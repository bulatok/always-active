#!/bin/bash
set -euo pipefail

LABEL="ru.ozon.alwaysactive"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"

sudo pmset -a disablesleep 0
sudo rm -f /usr/local/libexec/always-active-helper
sudo rm -f /etc/sudoers.d/always-active

echo "Помощник и настройки удалены."
echo "Приложение можно удалить вручную: rm -rf /Applications/AlwaysActive.app"
