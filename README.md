# Sten

Sten turns audio files into text on your Mac. It recognizes 25 European
languages automatically and works offline once you’ve downloaded the model.
Your recordings stay on your Mac.

## Try it

You’ll need an Apple silicon Mac running macOS 14 or later.

1. Download `sten-macos-arm64.tar.gz` from [Releases](https://github.com/iyazerski/sten/releases) and unpack it.
   If the archive isn't available yet, [build from source](DEVELOPMENT.md#build-and-test) and use `.build/release` instead.
2. Open the folder containing `sten` in Terminal.
3. Run these commands, replacing `recording.wav` with the path to your audio file:

```sh
./sten install
./sten transcribe recording.wav
```

The first command downloads [Ribbon 1 Clean](https://huggingface.co/OpenWhispr/ribbon-1)
once (about 556 MB). The second prints your transcript.

Want to help Sten spell project names or coding terms? Add them after the file:

```sh
./sten transcribe recording.wav Piron WebSocket
```

See the [developer guide](DEVELOPMENT.md) to embed Sten in your app or build it from source.

Sten is [MIT licensed](LICENSE). The model is a separate download under
[AGPL-3.0](https://huggingface.co/OpenWhispr/ribbon-1/blob/main/LICENSE).
See [NOTICE](NOTICE) for third-party credits.
