# Sten developer guide

## Embed Sten in your app

Download a [release](https://github.com/iyazerski/sten/releases)
and verify its GitHub build attestation before pinning the version and
SHA-256 in your app. For example, on a Mac:

```sh
gh release download -R iyazerski/sten -p sten-macos-arm64.tar.gz -p checksums.txt
gh attestation verify sten-macos-arm64.tar.gz --repo iyazerski/sten --source-ref refs/heads/main
grep '  sten-macos-arm64.tar.gz$' checksums.txt | shasum -a 256 -c -
```

Bundle `sten` (`sten.exe` on Windows) and `NOTICES.txt`. On macOS sign the
nested binary with your app's identity before signing the app. Each host launches its own child
with `serve`, pipes stdin/stdout, and keeps stderr separate. Hosts own
capture, consent, vocabulary selection and the idle timeout. Start the
worker while recording. Close stdin to exit, or terminate to cancel in-flight
inference. No recording is written to disk by the worker.

## Model installation

Only `install` downloads weights. Ask the user first. It emits JSON lines
like `{"progress":25}` and finally `{"installed":true}`. The download is
about 556 MB for Core ML on macOS or 508 MB for the hybrid INT8 ONNX
model on Windows and Linux. Each archive is verified against a pinned SHA-256
before extraction. Concurrent installers share a lock. Versions live separately:

- macOS: `~/Library/Application Support/Sten/models`. Sten reuses an existing
  Quill Speech installation of the same revision if the new copy is absent.
- Windows: `%LOCALAPPDATA%\Sten\models`
- Linux: `$XDG_DATA_HOME/sten/models` (default `~/.local/share/sten/models`)

Set `STEN_MODEL_DIR` to reuse an existing model directory or isolate a test.
Disabling a host should stop its worker, not delete the shared files.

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

Use stable Rust, Bash and cargo-about 0.9.3. Build on the target OS. On
Windows use Git Bash with the x64 MSVC toolchain and C++ build tools.
On macOS install Swift 6.2 or newer. FFmpeg is only used to generate test inputs.

```sh
./scripts/build.sh
target/release/sten status
cargo test --locked
# Full integration test (downloads Ribbon if missing):
./scripts/fixtures.sh
STEN_MODEL_DIR=target/test-models ./scripts/build.sh --test
```

Rust owns the commands, pipes, audio decoding, resampling and model store.
The Mac build links a static Swift adapter to [FluidAudio](https://github.com/FluidInference/FluidAudio).
Cargo runs `scripts/bootstrap.sh` to pin and patch the decoder for Ribbon's
blank token (8198 instead of 8192). Windows and Linux link the static
sherpa-onnx CPU libraries. Use `scripts/build.sh` to verify the native archive
before linking and generate the license notices. No model ships in the binary.

The smoke test sends invalid audio, 48 kHz English PCM with a vocabulary
hint and fragmented Spanish AAC to a single worker. The fixtures come from
FluidAudio. Use a fresh model directory to exercise concurrent installation.

CPU inference uses more memory and can take longer than Core ML. Budget for
each running worker separately and test your host's timeout with long clips.
The two backends can differ in punctuation, word choice and hint strength.

## Releases

Run **Release** from GitHub Actions. By default it builds and tests a dry
run. Choose a version bump and enable `publish` on `main` to ship.
For example, to publish a minor release:

```sh
gh workflow run release.yml --ref main -f bump=minor -f publish=true
```

CI and releases test offline startup, check that two concurrent installs
share one download, then run the smoke test in an isolated store. Only the
executable and notices go in the archive. Ship fixes under a new version,
never by replacing files that hosts have pinned.

## Licenses

Sten code: MIT. FluidAudio and sherpa-onnx: Apache-2.0. ONNX Runtime: MIT.
No weights are bundled.
The separately downloaded Ribbon model is licensed under
[AGPL-3.0](https://huggingface.co/OpenWhispr/ribbon-1/blob/main/LICENSE).
See [NOTICE](NOTICE) and the model publisher's terms before distribution.
