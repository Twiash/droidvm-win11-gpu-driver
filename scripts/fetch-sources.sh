#!/usr/bin/env bash
# Clone all driver sources into $SRC (default: ./src).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/versions.env"
SRC=${SRC:-$ROOT/src}
mkdir -p "$SRC" && cd "$SRC"

clone() { # url dir [branch]
  [ -d "$2/.git" ] && return
  if [ -d "$2" ]; then
    # dir pre-exists (e.g. restored build cache): clone aside and merge in
    git clone -q --depth 1 ${3:+-b "$3"} "$1" "$2.clone"
    cp -a "$2.clone/." "$2/" && rm -rf "$2.clone"
  else
    git clone -q --depth 1 ${3:+-b "$3"} "$1" "$2"
  fi
}
VPU_BRANCH=${VPU_BRANCH:-$DROIDVM_BRANCH}
for r in virtio-drivers-windows-rs virtio-d3d11; do
  clone "https://github.com/Droid-VM/$r" "$r" "$VPU_BRANCH"
done
for r in virtio-d3d12 vkd3d-proton mesa; do
  clone "https://github.com/Droid-VM/$r" "$r" "$DROIDVM_BRANCH"
done

# virtio-d3d11: its dxvk submodule commit only exists in the Droid-VM fork.
if [ ! -f virtio-d3d11/thirdparty/dxvk/meson.build ]; then
  rm -rf virtio-d3d11/thirdparty/dxvk
  git clone -q -b "$VPU_BRANCH" https://github.com/Droid-VM/dxvk virtio-d3d11/thirdparty/dxvk
  git -C virtio-d3d11/thirdparty/dxvk submodule update -q --init --recursive --depth 1
fi
for p in "$ROOT"/patches/dxbc-spirv/*.patch; do
  [ -f "$p" ] || continue
  DS=virtio-d3d11/thirdparty/dxvk/subprojects/dxbc-spirv
  if git -C "$DS" apply --check "$p" 2>/dev/null; then git -C "$DS" apply "$p"
  elif git -C "$DS" apply --reverse --check "$p" 2>/dev/null; then :
  else echo "ERROR: patch $p does not apply"; exit 1; fi
done

# vkd3d-proton: public submodules + dxil-spirv at a public commit with patch.
git -C vkd3d-proton submodule update -q --init --depth 1 khronos/SPIRV-Headers khronos/Vulkan-Headers
D=vkd3d-proton/subprojects/dxil-spirv
if [ ! -f "$D/meson.build" ]; then
  rm -rf "$D"
  git clone -q https://github.com/HansKristian-Work/dxil-spirv "$D"
  git -C "$D" checkout -q "$DXIL_SPIRV_COMMIT"
  git -C "$D" submodule update -q --init --recursive --depth 1
  for p in "$ROOT"/patches/dxil-spirv/*.patch; do git -C "$D" apply "$p"; done
fi

clone https://github.com/KhronosGroup/Vulkan-Headers Vulkan-Headers "$VULKAN_SDK_TAG"
clone https://github.com/KhronosGroup/Vulkan-Loader Vulkan-Loader "$VULKAN_SDK_TAG"

# Record exact revisions for the release notes.
{
  for d in virtio-drivers-windows-rs virtio-d3d11 virtio-d3d11/thirdparty/dxvk virtio-d3d12 \
           vkd3d-proton "$D" mesa Vulkan-Loader Vulkan-Headers; do
    echo "- $d: $(git -C "$d" remote get-url origin) @ $(git -C "$d" rev-parse --short=12 HEAD)"
  done
} > "$SRC/REVISIONS.md"
cat "$SRC/REVISIONS.md"
