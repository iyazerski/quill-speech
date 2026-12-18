#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dir=.build/FluidAudio
rev=a4a2679591e9c9c2fa73c417f60c5cdc1930bdfb # 0.18.7
if [[ ! -d "$dir/.git" ]]; then
    git init -q "$dir"
fi
if ! git -C "$dir" cat-file -e "$rev^{commit}" 2>/dev/null; then
    git -C "$dir" fetch --depth 1 https://github.com/FluidInference/FluidAudio.git "$rev"
fi
# Reapplying the patch changes timestamps and forces Swift to rebuild FluidAudio.
if ! git -C "$dir" diff --no-ext-diff --abbrev=7 "$rev" | cmp -s - ribbon.patch; then
    git -C "$dir" checkout -qf --detach "$rev"
    # Ribbon adds six tokens. Keep its blank ID instead of Parakeet's 8192.
    git -C "$dir" apply < ribbon.patch
fi
swift build -c release --product quill-speech
out=.build/release
strip -x "$out/quill-speech"
codesign --force --sign - "$out/quill-speech"
cat LICENSE NOTICE "$dir/LICENSE" "$dir/ThirdPartyLicenses/fastcluster-LICENSE.md" "$dir/ThirdPartyLicenses/vbx-LICENSE.md" > "$out/NOTICES.txt"
