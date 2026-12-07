<h1 align="center">TextKit</h1>

<p align="center">
  <img src="logo.png" width="128" alt="TextKit icon">
</p>

<p align="center">
A macOS menu bar app for people who type in more than one language. It fixes text typed in the wrong keyboard layout and lets you dictate, with or without translation. Speech recognition and layout fixing run on your Mac.
</p>

<p align="center">
  <a href="https://github.com/tretten/textkit/releases/latest/download/TextKit.dmg">
    <img src="download-macos.svg" width="260" alt="Download for macOS">
  </a>
</p>

The interface is available in English, Russian, Portuguese (Brazil) and Spanish.

## Features

**Keyboard layout**
- Automatic correction of words typed in the wrong layout (Russian ↔ English). A word is fixed once you finish it.
- Manual fix with a hotkey. It can convert the whole typed phrase.
- Instant layout switch on Caps Lock, without the system delay. Shift+Caps Lock still turns on capitals. Optionally, the Caps Lock light shows the current language.
- Exceptions and ambiguous word pairs, so words that are valid in both layouts are left alone.

**Voice input**
- Hold or press a hotkey and speak. Text is inserted in the language you spoke.
- A separate translation hotkey: dictate in one language, get the text in another. Any language pair that Apple Translation supports works (Portuguese → Russian, Russian → Spanish, and so on).
- Speech recognition models run on the device: Parakeet (Core ML, Neural Engine) or Whisper (whisper.cpp). You download the one you want from the settings.
- Text rules after dictation: spoken punctuation, numbers as digits, spacing, paragraphs.
- Extra dictation modes, with their own hotkeys or picked by app or trigger word. They can clean up text with AI: Apple Intelligence on the Mac, Ollama or LM Studio locally, or a cloud provider (OpenAI, Anthropic, Groq, OpenRouter, or any OpenAI-compatible URL) with your own key.
- Dictation history, encrypted on disk, with optional saved audio and a password.

**Other**
- Translate selected text in place with a hotkey (⌃⌥T, Russian ↔ English).
- Snippets: short abbreviations expand into longer text.
- Updates itself through Sparkle, if you allow it.

## Privacy

There are no accounts and no analytics. TextKit goes online only in these cases:

- You click Download for a speech recognition model. Models come from huggingface.co.
- You download an Apple Translation language pack. macOS downloads it.
- You turn on a cloud AI provider and enter a key. The dictated text is then sent to that provider. Keys are stored in the Keychain.
- You allow update checks (TextKit asks on the second launch). Once a day it asks github.com whether a newer version exists and downloads it from there. The request carries your IP and the app version, nothing else.

Ollama and LM Studio run on your Mac.

## Requirements

- macOS 14 or later on Apple Silicon (the build is arm64 only).
- macOS 15 or later for translation (Apple Translation).
- Xcode Command Line Tools and cmake to build.

## Install

Download `TextKit.dmg` with the button above, open it and drag TextKit to Applications. The app is signed with a Developer ID and notarized by Apple. On first launch TextKit asks for the permissions below.

## Building from source

Dependencies go into `vendor/`, which is not part of the repository.

**whisper.cpp**

```bash
mkdir -p vendor && cd vendor
git clone https://github.com/ggml-org/whisper.cpp
cd whisper.cpp
cmake -B build-macos14 -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=OFF -DWHISPER_BUILD_EXAMPLES=OFF -DWHISPER_BUILD_TESTS=OFF \
  -DWHISPER_BUILD_SERVER=OFF
cmake --build build-macos14 -j
cd ../..
```

Keep `CMAKE_OSX_DEPLOYMENT_TARGET=14.0`. Without it the library targets the macOS version you build on, and the app will not launch on older systems.

**FluidAudio** (Parakeet)

Build [FluidAudio](https://github.com/FluidInference/FluidAudio) as a static library and put the result in `vendor/fluidaudio-prebuilt/`: `libFluidAudio.a`, `Modules/` and `include/`. The build script does not do this for you and stops with an error if the folder is missing.

**Sparkle** (updates)

Download a [Sparkle 2](https://github.com/sparkle-project/Sparkle/releases) release archive and unpack it into `vendor/sparkle/`, so that `vendor/sparkle/Sparkle.framework` and `vendor/sparkle/bin/` exist.

**The app**

```bash
./build-app.sh
```

This produces `TextKit.app` in the repository root. Local builds have no update feed and never update themselves. To build somewhere else, set `TEXTKIT_BUILD_APP=/path/TextKit.app`. `./install-local.sh` quits a running TextKit and replaces `/Applications/TextKit.app` with the new build.

**Signing.** The script signs with a certificate named "TextKit Dev" if your keychain has one, and falls back to ad-hoc signing otherwise. With ad-hoc signing macOS treats every build as a new app, so you will have to grant permissions again after each rebuild. A self-signed code signing certificate named "TextKit Dev" (Keychain Access → Certificate Assistant) avoids that.

## Permissions

- **Accessibility**: to read and fix what you type.
- **Input Monitoring**: only for the Caps Lock light.
- **Microphone**: for voice input.

## Tests

```bash
bash Tools/voice-rules-test.sh
```

Checks the text rules applied after dictation.

## License

MIT, see [LICENSE](LICENSE). Third-party components and their licenses are listed in [THIRD_PARTY.md](THIRD_PARTY.md).
