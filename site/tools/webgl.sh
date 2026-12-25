#!/bin/sh
# Writes the shader out for browsers without WebGPU, from the one the site was last built with, into web/webgl/. It
# needs Rust, for naga, and is only run when the shader has changed: build.sh says when that is.
set -eu
cd "$(dirname "$0")/.."
mkdir -p ../.build web/webgl
node tools/shader.mjs site/b/*/surface.wasm > ../.build/shader.wgsl
CARGO_TARGET_DIR="$PWD/../.build/webgl" cargo run --quiet --release --manifest-path tools/webgl/Cargo.toml -- ../.build/shader.wgsl web/webgl
shasum < ../.build/shader.wgsl | cut -c1-10 > web/webgl/of
