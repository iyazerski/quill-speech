#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
target=$(rustc -vV | awk '/^host:/ {print $2}')
out=target/release
mkdir -p "$out"

# Use verified static libraries instead of the binding's automatic download.
case "$target" in
    aarch64-apple-darwin) ;;
    x86_64-unknown-linux-gnu)
        flavor=linux-x64-static
        digest=26b2dcc7d07885bf3d0662c656bd6f8bdd24f83dad024fead68b1571aba052ed ;;
    x86_64-pc-windows-msvc)
        flavor=win-x64-static-MT-Release
        digest=e20324f24f74efd6977b7b17bd21f0304e019c49f57f03fc81b40302c29a2be3 ;;
    *) echo "Unsupported target: $target" >&2; exit 1 ;;
esac
if [[ -n ${flavor:-} ]]; then
    name=sherpa-onnx-v2.0.4-$flavor-lib
    archive=target/$name.tar.bz2
    if [[ ! -f "$archive" ]]; then
        curl -fsSL --retry 3 "https://github.com/k2-fsa/sherpa-onnx/releases/download/v2.0.4/$name.tar.bz2" -o "$archive.part"
        mv "$archive.part" "$archive"
    fi
    echo "$digest  $archive" | sha256sum -c -
    tar -xjf "$archive" -C target
    export SHERPA_ONNX_LIB_DIR="$PWD/target/$name/lib"
    if [[ "$target" == *windows* ]]; then
        SHERPA_ONNX_LIB_DIR=$(cygpath -m "$SHERPA_ONNX_LIB_DIR")
    fi
fi

cargo build --release --locked
if [[ ${1:-} == --test ]]; then
    cargo clippy --release --locked --all-targets -- -D warnings
    cargo test --release --locked -- --include-ignored
fi

cargo about generate --target "$target" -o "$out/rust-licenses.txt" scripts/licenses.hbs
cat LICENSE NOTICE "$out/rust-licenses.txt" > "$out/NOTICES.txt"
if [[ "$target" == *apple* ]]; then
    strip -x "$out/sten"
    codesign --force --sign - "$out/sten"
    dir=.build/FluidAudio
    cat "$dir/LICENSE" "$dir/ThirdPartyLicenses/fastcluster-LICENSE.md" \
        "$dir/ThirdPartyLicenses/vbx-LICENSE.md" >> "$out/NOTICES.txt"
else
    for file in LICENSE ThirdPartyNotices.txt; do
        curl -fsSL --retry 3 "https://raw.githubusercontent.com/microsoft/onnxruntime/v1.28.2/$file" >> "$out/NOTICES.txt"
    done
fi
