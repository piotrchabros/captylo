# Notices

Captylo, Copyright (c) 2026 Dawid Kawalec. The source code is licensed under the GNU General Public License v3.0 (see [LICENSE](LICENSE)), except for the parts listed below, which keep their own terms.

## Not covered by the GPL: the Captylo brand

The name "Captylo", the logo, the wordmark, the app and menu bar icons and the other brand artwork are not licensed under the GPL or any other open licence. All rights reserved. This covers the icon sets in `Captylo/Resources/`, `CaptyloMobile/App/Assets.xcassets` and `docs/og.jpg`. You may show them to refer to Captylo, but a fork or any other product must use its own name and icons.

The "Zmierzch" background video made from our own photo (`Captylo/Resources/Video/`) is not licensed for reuse either.

## Separately licensed code

### Grainient shader (React Bits)

The animated grain gradient is the "Grainient" component from [React Bits](https://github.com/DavidHDev/react-bits), ported to Metal and WebGL2. It is **not** covered by Captylo's GPLv3 and stays under its own licence, "MIT + Commons Clause License Condition v1.0", Copyright (c) 2026 David Haz. That licence allows using it as part of an application, website or product, but not selling, sublicensing or redistributing the component itself, alone, in a bundle or as a ported version.

Files: `Captylo/UI/Glass/Grainient.metal`, the shader in `docs/design/lab/brand/index.html`.

**Additional permission under GNU GPL version 3 section 7:** If you modify this Program, or any covered work, by linking or combining it with the Grainient shader (or a modified version of it), containing parts covered by the terms of the MIT + Commons Clause License Condition v1.0, the licensors of this Program grant you additional permission to convey the resulting work. Corresponding Source for a non-source form of such a combination shall include the source code for the parts of the Grainient shader used as well as that of the covered work. The shader itself stays under its own licence, so a fork may not sell or redistribute it on its own.

## Third-party components

| Component | Used for | Licence |
|---|---|---|
| [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift) (argmax-oss-swift) by Argmax, Inc. | on-device speech recognition runtime (Swift package) | MIT |
| [swift-transformers](https://github.com/huggingface/swift-transformers) by Hugging Face, modified by Argmax (`Sources/ArgmaxCore/External` of WhisperKit) | tokenizer and model download code inside WhisperKit | Apache License 2.0 |
| [Whisper large-v3-turbo](https://github.com/openai/whisper) by OpenAI, [Core ML conversion](https://huggingface.co/argmaxinc/whisperkit-coreml) by Argmax | the local speech model, downloaded on first launch (not bundled) | MIT |
| [FluidAudio](https://github.com/FluidInference/FluidAudio) | meeting voice detection and speaker labels runtime; speech recognition runtime on iOS (Swift package) | Apache License 2.0 |
| [Parakeet Ultra](https://huggingface.co/moondream/parakeet-ultra) by Moondream, post-trained from [parakeet-tdt-0.6b-v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) by NVIDIA, modified [Core ML conversion](https://huggingface.co/FluidInference/parakeet-ultra-coreml) by FluidInference | the speech model of the iOS app, downloaded on the user's request (not bundled) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| [wordfreq](https://github.com/rspeer/wordfreq) by Robyn Speer, modified (filtered and merged into `CaptyloMobile/Keyboard/Data/lexicon.bin`; that file is under the same licence) | word frequencies for the iOS keyboard's autocorrect | data [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| Polish spelling dictionary by [sjp.pl](https://sjp.pl/slownik/en/), English ones from [SCOWL](http://wordlist.aspell.net/) (LibreOffice builds) | deciding which words enter `lexicon.bin` | Apache License 2.0 (also GPL, LGPL, MPL, CC SA 1.0); SCOWL's own MIT-like and LGPL (en_GB) terms |
| [SGJP](https://sgjp.pl), the Grammatical Dictionary of Polish, modified (filtered to common forms in `Captylo/Vocabulary/Data/lemmas-pl.txt`) | base forms of Polish words in "Bogactwo słów" | BSD 2-Clause (`Captylo/Vocabulary/Data/LICENSES.txt`) |
| [LemmInflect](https://github.com/bjascob/LemmInflect) by Brad Jascob (output in `Captylo/Vocabulary/Data/lemmas-en.txt`; the forms in both files were picked by wordfreq frequencies) | base forms of English words in "Bogactwo słów" | MIT (same file) |
| [Unicode emoji data](https://unicode.org/Public/emoji/15.0/) | the iOS keyboard's emoji list | Unicode License v3 |
| [Silero VAD](https://github.com/snakers4/silero-vad) by Silero Team, [Core ML conversion](https://huggingface.co/FluidInference/silero-vad-coreml) by FluidInference | detecting speech in meetings, downloaded on first use (not bundled) | MIT |
| [pyannote speaker-diarization-community-1](https://huggingface.co/pyannote/speaker-diarization-community-1) by pyannote (segmentation, WeSpeaker speaker embedding, PLDA parameters by BUT Speech@FIT), modified [Core ML conversion](https://huggingface.co/FluidInference/speaker-diarization-coreml) by FluidInference | speaker labels in meetings (macOS 15+), downloaded on first use (not bundled) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| [Sparkle](https://github.com/sparkle-project/Sparkle) (sparkle-project/Sparkle) | software updates (Swift package, bundled as `Sparkle.framework`) | MIT; its bundled bsdiff, sais-lite, ed25519 and signature verifier parts keep their BSD, MIT and zlib terms (Sparkle's `LICENSE`) |
| [Inter](https://rsms.me/inter/) by Rasmus Andersson | UI typeface, app and site | SIL Open Font License 1.1 (`OFL-Inter.txt`) |
| [Manrope](https://github.com/sharanda/manrope) by Mikhail Sharanda | display typeface, app and site | SIL Open Font License 1.1 (`OFL-Manrope.txt`) |

## Server

The service behind Pro (`api.captylo.com`: accounts, payments and Captylo AI) is a separate service and is not part of this repository.

## Prior work

Captylo is a clean rewrite of VocaType 1, a private fork of [VoiceInk](https://github.com/Beingpax/VoiceInk) by Prakash Joshi Pax (GPLv3).

## Other assets

- The sound cues in the app are synthesized for Captylo.
