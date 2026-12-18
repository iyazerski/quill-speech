#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/bootstrap.sh
src=.build/FluidAudio/Tests/FluidAudioTests/ASR/Parakeet/SlidingWindow/Fixtures
mkdir -p .build/fixtures
ffmpeg -loglevel error -y -i "$src/01-validation-request-21.4s.wav" -ar 48000 -ac 1 \
    -f s16le .build/fixtures/english.pcm
ffmpeg -loglevel error -y -i "$src/dral-es-002-3.34-3s-16k-mono.wav" -ar 48000 -ac 2 \
    -c:a aac -movflags +empty_moov+default_base_moof -frag_duration 1000000 .build/fixtures/spanish.mp4
