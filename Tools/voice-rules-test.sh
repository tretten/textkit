#!/bin/bash
# Тест правил диктовки без ИИ: компилирует чистые файлы вместе с voice-rules-test.swift и
# прогоняет таблицу «вход → ожидаемый выход». Запуск: bash Tools/voice-rules-test.sh
set -e
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/textkit-voice-rules-test"
S=Sources/TextKit
# Верхнеуровневый код Swift разрешает только в main.swift, поэтому копируем под этим именем.
mkdir -p "$OUT.d" && cp Tools/voice-rules-test.swift "$OUT.d/main.swift"
swiftc -O -swift-version 5 -o "$OUT" "$OUT.d/main.swift" \
  $S/VoicePostRules.swift $S/SpokenPunctuation.swift $S/LatinRestore.swift $S/SpokenNumbers.swift $S/VoiceOutputCase.swift $S/VoiceStats.swift \
  $(ls $S/SmartParagraphs.swift $S/SmartSpacing.swift $S/VoiceMode.swift 2>/dev/null)
"$OUT"
