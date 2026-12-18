# Quill Speech

A local transcription worker for Apple silicon Macs (macOS 14+). It runs
[OpenWhispr Ribbon 1 Clean](https://huggingface.co/OpenWhispr/ribbon-1)
through [FluidAudio](https://github.com/FluidInference/FluidAudio) and Core ML.
It recognizes 25 European languages automatically. No microphone, account,
background service or listening port.

## Build and run

Use Swift 6.2 or newer. `build.sh` checks out a pinned FluidAudio in
`.build` and patches its Parakeet decoder to preserve Ribbon's 8,198 blank
token ID instead of overriding it with 8,192.

```sh
./build.sh
export PATH="$PWD/.build/release:$PATH"
quill-speech status
quill-speech install
quill-speech transcribe recording.wav Piron WebSocket
```

Only `install` downloads weights. Ask the user first. It emits JSON lines
like `{"progress":25}` and finally `{"installed":true}`. The download is
about 556 MB, the installed files about 635 MB. The archive is verified
against a pinned SHA-256 before extraction. Concurrent installers share a
lock. Versions live separately under `~/Library/Application Support/Quill Speech/models`.
Set `QUILL_MODEL_DIR` to isolate a test. Disabling a host should stop its
worker, not delete the shared files. Run `swift tests/smoke.swift` after
installing to exercise the CLI and worker with the pinned test fixtures.

## Releases

Run **Release** from GitHub Actions. By default it builds and tests a dry
run. Choose a version bump and enable `publish` on `main` to ship. For
example, the first minor release is `v0.1.0`:

```sh
gh workflow run release.yml --ref main -f bump=minor -f publish=true
```

CI and releases test offline startup, then install Ribbon in a temporary
runner directory for English and Spanish transcription tests. Only the
executable and notices go in the archive. Ship fixes under a new version,
never by replacing files that hosts have pinned.

## Embed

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

## Licenses

Quill Speech code: MIT. FluidAudio: Apache-2.0. No weights are bundled.
The separately downloaded Ribbon model is licensed under
[AGPL-3.0](https://huggingface.co/OpenWhispr/ribbon-1/blob/main/LICENSE).
See [NOTICE](NOTICE) and the model publisher's terms before distribution.
