#!/bin/sh
set -eu

repo_root="$(CDPATH= cd -- "${SRCROOT}/.." && pwd)"
manifest="${repo_root}/core/Cargo.toml"
output_dir="${BUILT_PRODUCTS_DIR}/rust"

mkdir -p "${output_dir}"

build_target() {
    target="$1"
    cargo build --manifest-path "${manifest}" --release --target "${target}"
}

targets=""
for arch in ${ARCHS:-arm64}; do
    case "${PLATFORM_NAME}:${arch}" in
        iphoneos:arm64)
            target="aarch64-apple-ios"
            ;;
        iphonesimulator:arm64)
            target="aarch64-apple-ios-sim"
            ;;
        iphonesimulator:x86_64)
            target="x86_64-apple-ios"
            ;;
        *)
            echo "Unsupported Rust iOS architecture: ${PLATFORM_NAME}:${arch}" >&2
            exit 1
            ;;
    esac
    build_target "${target}"
    targets="${targets} ${target}"
done

set -- ${targets}
if [ "$#" -eq 1 ]; then
    cp "${repo_root}/core/target/$1/release/libkoino_core.a" "${output_dir}/libkoino_core.a"
else
    lipo -create \
        "${repo_root}/core/target/$1/release/libkoino_core.a" \
        "${repo_root}/core/target/$2/release/libkoino_core.a" \
        -output "${output_dir}/libkoino_core.a"
fi
