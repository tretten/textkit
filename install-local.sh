#!/bin/bash
# Скрипт для разработчика: собирает dev-сборку TextKit, закрывает запущенный TextKit,
# заменяет /Applications/TextKit.app этой сборкой и запускает её.
# Обычному пользователю он не нужен.
#
# ⚠️ Ставится DEV-сборка (app.textkit.dev): свой домен настроек и СВОЙ лог (TextKit-dev.log).
# Не используй его для установки релиза: версия совпадёт, и подмену не заметишь.
set -e
cd "$(dirname "$0")"

bash build-app.sh

VER=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" TextKit.app/Contents/Info.plist 2>/dev/null)
echo "▸ Перезапуск и установка в /Applications (v$VER)…"

# Закрыть работающий экземпляр (мягко, потом жёстко).
osascript -e 'tell application "TextKit" to quit' 2>/dev/null || true
pkill -f "TextKit.app/Contents/MacOS/TextKit" 2>/dev/null || true
sleep 0.6

# Заменить в /Applications. ВАЖНО: rm -rf ОБЯЗАТЕЛЕН перед cp -R — иначе при существующем
# приёмнике 'cp -R TextKit.app /Applications/TextKit.app' вложит бандл ВНУТРЬ
# (TextKit.app/TextKit.app) → unsealed contents → TCC слетает + запустится старая версия.
rm -rf /Applications/TextKit.app
cp -R TextKit.app /Applications/TextKit.app

# Пост-проверка установленного бандла: версия совпадает, нет вложенности, подпись цела.
INST_VER=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" /Applications/TextKit.app/Contents/Info.plist 2>/dev/null)
if [ -e /Applications/TextKit.app/TextKit.app ]; then
  echo "  ⚠️  ОШИБКА: вложенный /Applications/TextKit.app/TextKit.app — установка битая!"
elif [ "$INST_VER" != "$VER" ]; then
  echo "  ⚠️  ОШИБКА: установлена v$INST_VER, ожидалась v$VER — старая версия не заменилась!"
elif codesign --verify --deep --strict /Applications/TextKit.app 2>/dev/null; then
  echo "  проверка установки: v$INST_VER, подпись --deep --strict OK (TCC стабилен)"
else
  echo "  ⚠️  ОШИБКА: установленный бандл не проходит codesign --deep --strict (TCC будет слетать)"
fi

# Запустить свежую версию.
open /Applications/TextKit.app
BID=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" /Applications/TextKit.app/Contents/Info.plist)
echo "✓ Установлено и запущено: /Applications/TextKit.app  (v$VER, $BID)"
echo "  ⚠️ Это DEV-сборка: настройки и лог у неё свои."
