#!/bin/bash
# Установщик из DMG: копирует TextKit в «Программы», снимает карантин и запускает.
# Сборка подписана Apple Development и не нотаризована, поэтому без снятия карантина
# Gatekeeper на другом Mac приложение не откроет.
DIR="$(cd "$(dirname "$0")" && pwd)"
APP="/Applications/TextKit.app"
SRC="$DIR/TextKit.app"
[ -d "$SRC" ] || { echo "Не нашёл TextKit.app рядом с установщиком."; exit 1; }

echo "Устанавливаю TextKit…"
osascript -e 'quit app id "app.textkit.dev"' >/dev/null 2>&1
sleep 1
pkill -x TextKit >/dev/null 2>&1

install_app() { rm -rf "$APP" && ditto "$SRC" "$APP" && xattr -dr com.apple.quarantine "$APP"; }
# Нет прав на «Программы» (не администратор) — спросим пароль.
if ! install_app 2>/dev/null; then
    echo "Нужен пароль администратора, чтобы записать в «Программы»."
    sudo bash -c "rm -rf '$APP' && ditto '$SRC' '$APP' && xattr -dr com.apple.quarantine '$APP'" || { echo "Не получилось установить."; exit 1; }
fi

open "$APP"
echo "Готово: TextKit в «Программах» и запущен. Это окно можно закрыть."
