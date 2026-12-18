#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/bootstrap.sh
swift build -c release --product quill-speech

out=.build/release
strip -x "$out/quill-speech"
codesign --force --sign - "$out/quill-speech"

dir=.build/FluidAudio
cat LICENSE NOTICE "$dir/LICENSE" "$dir/ThirdPartyLicenses/fastcluster-LICENSE.md" \
    "$dir/ThirdPartyLicenses/vbx-LICENSE.md" > "$out/NOTICES.txt"
