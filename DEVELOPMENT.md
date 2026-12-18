# Quill Speech developer guide

## Embed Quill in your app

Download a [release](https://github.com/iyazerski/quill-speech/releases)
and verify its GitHub build attestation before pinning the version and
SHA-256 in your app:

```sh
gh release download v0.1.0 -R iyazerski/quill-speech -p quill-speech-macos-arm64.tar.gz -p checksums.txt
gh attestation verify quill-speech-macos-arm64.tar.gz --repo iyazerski/quill-speech --source-ref refs/heads/main
shasum -a 256 -c checksums.txt
```

Bundle `quill-speech` and `NOTICES.txt`. Sign the nested binary with your
app's identity before signing the app. Each host launches its own child
with `serve`, pipes stdin/stdout, and keeps stderr separate. Hosts own
capture, consent, vocabulary selection and the idle timeout. Start the
worker while recording. Close stdin to exit, or terminate to cancel in-flight
inference. No recording is written to disk by the worker.

## Model installation

Only `install` downloads weights. Ask the user first. It emits JSON lines
like `{"progress":25}` and finally `{"installed":true}`. The download is
about 556 MB, the installed files about 635 MB. The archive is verified
against a pinned SHA-256 before extraction. Concurrent installers share a
lock. Versions live separately under `~/Library/Application Support/Quill Speech/models`.
Set `QUILL_MODEL_DIR` to isolate a test. Disabling a host should stop its
worker, not delete the shared files.

## Worker protocol

Protocol 1 is sequential. Wait for one JSON line `{"ready":1}`, then for
each recording write:

1. Four bytes: unsigned big-endian byte length of the header (max 64 KiB).
2. UTF-8 JSON, no delimiter. Example:
   `{"bytes":32000,"sampleRate":16000,"vocabulary":["Piron","WebSocket"]}`.
3. Exactly `bytes` binary bytes. With `sampleRate`: mono signed 16-bit
   little-endian PCM (8–192 kHz). Without it: AAC in MPEG-4, including
   concatenated MediaRecorder fragments. Limit: 32 MiB or five minutes,
   whichever comes first.

Read one JSON line: `{"text":"..."}` or `{"error":"..."}`. Framing errors
terminate the process. A new request has fresh decoder state and replaces
all vocabulary terms. Use an empty list for general dictation.

## Build and test

Use Swift 6.2 or newer. The `QuillSpeech` target in `Sources/QuillSpeech`
builds the `quill-speech` executable. `CLI.swift` handles commands and file
transcription. `Worker.swift` handles the pipe protocol, `Audio.swift` decodes
recordings and `ModelStore.swift` manages the shared model.

The build runs `./scripts/bootstrap.sh` automatically. Run it separately
before opening a fresh checkout in Xcode or using SwiftPM directly.
It checks out a pinned revision of [FluidAudio](https://github.com/FluidInference/FluidAudio)
in `.build/FluidAudio` and applies `patches/fluidaudio-ribbon.patch` to keep
Ribbon’s blank token ID (8198) instead of the default (8192).

```sh
./scripts/build.sh
.build/release/quill-speech status
.build/release/quill-speech install
swift Tests/Integration/Smoke.swift
```

The smoke test sends invalid audio, English PCM and Spanish AAC to the
same worker. It uses FluidAudio’s test recordings and checks that both
transcripts still come back after the error.

## Releases

Run **Release** from GitHub Actions. By default it builds and tests a dry
run. Choose a version bump and enable `publish` on `main` to ship. For
example, the first minor release is `v0.1.0`:

```sh
gh workflow run release.yml --ref main -f bump=minor -f publish=true
```

CI and releases test offline startup, check that two concurrent installs
share one download, then run the smoke test in an isolated store. Only the
executable and notices go in the archive. Ship fixes under a new version,
never by replacing files that hosts have pinned.

## Licenses

Quill Speech code: MIT. FluidAudio: Apache-2.0. No weights are bundled.
The separately downloaded Ribbon model is licensed under
[AGPL-3.0](https://huggingface.co/OpenWhispr/ribbon-1/blob/main/LICENSE).
See [NOTICE](NOTICE) and the model publisher's terms before distribution.
