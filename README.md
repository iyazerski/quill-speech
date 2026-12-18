# Sten

Sten turns audio files into text on your computer. It recognizes 25 European
languages automatically and works offline once you’ve downloaded the model.
Your recordings stay on your device.

## Try it

Download the archive for your computer from [Releases](https://github.com/iyazerski/sten/releases)
and unpack it. You don't need Python, a separate runtime or a GPU.

| Platform | Archive | Inference |
| --- | --- | --- |
| Apple silicon, macOS 14+ | `sten-macos-arm64.tar.gz` | Core ML |
| Windows x64 | `sten-windows-x64.zip` | CPU |
| Linux x64 (built on Ubuntu 24.04) | `sten-linux-x64.tar.gz` | CPU |

Open a terminal in the extracted folder. Replace `recording.wav` with the path
to your audio file. In PowerShell, use `.\sten.exe` instead of `./sten`.

```sh
./sten install
./sten transcribe recording.wav
```

The first command downloads [Ribbon 1 Clean](https://huggingface.co/OpenWhispr/ribbon-1)
once (about 556 MB on Mac or 508 MB on Windows and Linux). The second prints
your transcript.

Want to help Sten spell project names or coding terms? Add them after the file:

```sh
./sten transcribe recording.wav Piron WebSocket
```

See the [developer guide](DEVELOPMENT.md) to embed Sten in your app or build it from source.

Sten is [MIT licensed](LICENSE). The model is a separate download under
[AGPL-3.0](https://huggingface.co/OpenWhispr/ribbon-1/blob/main/LICENSE).
See [NOTICE](NOTICE) for third-party credits.
