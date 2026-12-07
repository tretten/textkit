# Third-party notices

TextKit is MIT licensed. This file lists third-party code and data that ship in the app, and models the app downloads when you ask it to.

## 1. whisper.cpp (Whisper speech recognition)

<https://github.com/ggml-org/whisper.cpp>, MIT License. Linked statically from `vendor/whisper.cpp`.

```
MIT License
Copyright (c) 2023-2026 The ggml authors
(full text: vendor/whisper.cpp/LICENSE)
```

Whisper models (`ggml-*.bin`) are not bundled. You download them in the settings from <https://huggingface.co/ggerganov/whisper.cpp>. The Whisper weights are by OpenAI, MIT License.

## 2. FluidAudio (Parakeet speech recognition)

<https://github.com/FluidInference/FluidAudio>, Apache License 2.0. Linked statically from `vendor/fluidaudio-prebuilt`. FluidAudio's own third-party dependencies are listed in its repository under `ThirdPartyLicenses`.

```
Apache License, Version 2.0
(full text: https://github.com/FluidInference/FluidAudio/blob/main/LICENSE)
```

## 3. Parakeet models (NVIDIA), downloaded on request

NVIDIA Parakeet TDT speech recognition models, ported to Core ML by FluidInference. They are not bundled. You download them in the settings, directly from Hugging Face:

- Parakeet v3: through FluidAudio's own downloader.
- Parakeet Ultra: from <https://huggingface.co/FluidInference/parakeet-ultra-coreml>.

The base models are by NVIDIA, licensed CC BY 4.0. The Core ML ports are by FluidInference under the licenses stated in their repositories. CC BY 4.0 requires attribution, which is also shown in the app's About section.

## 4. Language data (Russian and English trigrams and word lists)

`Sources/TextKit/Resources/trigrams_ru.json`, `trigrams_en.json`, `words_ru.json` and `words_en.json` come from keyswitcher (<https://github.com/graninilya/keyswitcher>), MIT License.

```
MIT License

Copyright (c) 2026 Ilya Granin

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## 5. Sparkle (updates)

<https://sparkle-project.org>, MIT License. Embedded as `Sparkle.framework` from `vendor/sparkle`.

```
Copyright (c) 2006-2013 Andy Matuschak.
Copyright (c) 2009-2013 Elgato Systems GmbH.
Copyright (c) 2011-2014 Kornel Lesiński.
Copyright (c) 2015-2017 Mayur Pawashe.
Copyright (c) 2014 C.W. Betts.
Copyright (c) 2014 Petroules Corporation.
Copyright (c) 2014 Big Nerd Ranch.
(full text, including the licenses of bundled code: vendor/sparkle/LICENSE)
```

## 6. Apple frameworks

AppKit, Carbon (Text Input Services), CoreGraphics, IOKit, AVFoundation, Speech, Translation, FoundationModels and other system frameworks are part of macOS and need no separate notice.
