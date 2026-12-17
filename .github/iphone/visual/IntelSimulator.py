"""Apply x86_64 simulator toolchain overrides in a disposable Actions checkout.
This script may only be called for the simulator. No application code is changed.
"""
from pathlib import Path
import platform
import sys

def replace(file, *changes):
    path = Path(file)
    text = path.read_text()
    for old, new in changes:
        if old not in text:
            raise RuntimeError(f"Unexpected {file}: {old[:40]} not found")
        text = text.replace(old, new)
    path.write_text(text)


if sys.platform != "darwin" or platform.machine() != "x86_64":
    raise RuntimeError("Intel macOS required")

replace("build-system/Make/Make.py", ("--ios_multi_cpus=sim_arm64", "--ios_multi_cpus=x86_64"))
for package in ["third-party/td", "third-party/dav1d", "submodules/ffmpeg"]:
    replace(f"{package}/BUILD", ("ios_sim_arm64", "ios_x86_64"))

# Keep existing simulator toolchain paths; change only the target architecture.
replace("third-party/dav1d/arm64-iPhoneSimulator.meson", ("'arm64'", "'x86_64'"))
replace("third-party/dav1d/build-dav1d-bazel.sh", ("-Denable_tests=false", "-Denable_tests=false -Denable_asm=false"))
replace("third-party/td/build-td-bazel.sh",
        ("-arch arm64 --target=arm64-apple-ios13.0-simulator", "-arch x86_64 --target=x86_64-apple-ios13.0-simulator"),
        ("PROCESSOR aarch64", "PROCESSOR x86_64"))
for package in ["webp", "libjxl", "mozjpeg"]:
    replace(f"third-party/{package}/BUILD", ('BUILD_ARCH="x86_64"', 'BUILD_ARCH="sim_arm64"'))
    replace(f"third-party/{package}/build-{package}-bazel.sh",
            ("-arch arm64 --target=arm64-apple-ios13.0-simulator", "-arch x86_64 --target=x86_64-apple-ios13.0-simulator"),
            ("PROCESSOR aarch64", "PROCESSOR x86_64"))
replace("third-party/mozjpeg/build-mozjpeg-bazel.sh", ("-DPNG_SUPPORTED=FALSE", "-DPNG_SUPPORTED=FALSE -DWITH_SIMD=0"))
replace("third-party/opus/build-opus-bazel.sh", ('EXTRA_CFLAGS="-arch ${ARCH}"', 'EXTRA_CFLAGS="-arch x86_64 --target=x86_64-apple-ios$MINIOSVERSION-simulator"'),
        ("-miphoneos-version-min=", "-mios-simulator-version-min="))
replace("submodules/ffmpeg/Sources/FFMpeg/build-ffmpeg-bazel.sh",
        ('if [ "$RAW_ARCH" == "sim_arm64" ]; then\n\t\t\tARCH="arm64"', 'if [ "$RAW_ARCH" == "sim_arm64" ]; then\n\t\t\tARCH="x86_64"'),
        ("--target=arm64-apple-ios$DEPLOYMENT_TARGET-simulator", "--target=x86_64-apple-ios$DEPLOYMENT_TARGET-simulator"),
        ('AS="$GAS_PREPROCESSOR_PATH -arch aarch64 -- $CC"', 'AS="$CC"'),
        ("--target-os=darwin", "--target-os=darwin --disable-x86asm"))

# WebRTC no longer lists its x86 sources in the iOS BUILD. Compile SIMD-specific
# sources using the per-file features from their upstream GN build definitions.
sources = [
    "common_audio/signal_processing/complex_bit_reverse.c",
    "common_audio/signal_processing/filter_ar_fast_q12.c",
    "common_audio/third_party/ooura/fft_size_128/ooura_fft_sse2.cc",
    "common_audio/fir_filter_sse.cc", "common_audio/fir_filter_sse.h",
    "common_audio/fir_filter_avx2.cc", "common_audio/fir_filter_avx2.h",
    "common_audio/resampler/sinc_resampler_sse.cc", "common_audio/resampler/sinc_resampler_avx2.cc",
    "modules/audio_processing/agc2/rnn_vad/vector_math_avx2.cc",
] + [f"modules/audio_processing/aec3/{name}_avx2.cc" for name in
     ["adaptive_fir_filter", "adaptive_fir_filter_erl", "fft_data", "matched_filter", "vector_math"]]
assert all((Path("third-party/webrtc/webrtc") / source).is_file() for source in sources)
intel = '"@build_bazel_rules_apple//apple:ios_x86_64"'
replace("third-party/webrtc/BUILD",
        ("arch_specific_sources = select({", "arch_specific_sources = select({\n    " + intel + ": " + repr(["webrtc/" + s for s in sources]) + ","),
        ("arch_specific_cflags = select({", "arch_specific_cflags = select({\n    " + intel + ": platform_shared_flags + apple_specific_flags,"))
replace("third-party/webrtc/libsrtp/BUILD",
        ("arch_specific_cflags = select({", "arch_specific_cflags = select({\n    " + intel + ": common_flags,"))
replace("third-party/webrtc/crc32c/BUILD", ('"//conditions:default": [],', intel + ': ["third_party/crc32c/src/crc32c_sse42.cc"],\n    "//conditions:default": [],'))
with Path(".bazelrc").open("a") as out:
    out.write("\nbuild --per_file_copt=.*_avx2.cc@-mavx2,-mfma\n")
    out.write("build --per_file_copt=.*crc32c_sse42.cc@-msse4.2\n")

# The vendored interpreter has separate native-call stubs for each ABI. The
# Darwin symbol prefix in the Intel stub is selected by the C preprocessor.
stub = Path("third-party/wamr/core/iwasm/common/arch/invokeNative_em64.s")
stub.with_name("invokeNative_intel.S").write_bytes(stub.read_bytes())
replace("third-party/wamr/BUILD", ("AARCH64", "X86_64"),
        ("invokeNative_aarch64.s", "invokeNative_intel.S"))

# The sprite muxer has complete scalar tail loops. Use those from the start
# of each span on Intel, where Clang cannot use the ARM NEON bulk operations.
mux = Path("third-party/subcodec/src/mbs_mux_common.cpp")
text = mux.read_text().replace("#include <arm_neon.h>", "")
for first, last in [
    ("int8x16_t rshift", "/* Sync partial with last processed byte"),
    ("uint8x16_t vzero", "/* Scalar tail */"),
    ("/* Set up NEON shift vectors", "/* Sync partial with last source byte"),
]:
    start = text.index(first)
    end = text.index(last, start)
    text = text[:start] + text[end:]
mux.write_text(text)

# os_unfair_lock is available since iOS 10 on both simulator architectures.
replace("submodules/AsyncDisplayKit/Source/PublicHeaders/AsyncDisplayKit/ASRecursiveUnfairLock.h",
        ("#if defined(__aarch64__)", "#if defined(__aarch64__) || defined(__x86_64__)"))

# The upstream release_sim_arm64 case passes common_debug_args even in opt mode.
# Match the device build's whole-module, size-optimised release configuration.
replace("build-system/Make/Make.py", (
    "] + self.common_debug_args\n        elif configuration == 'release_arm64':",
    "] + self.common_release_args\n        elif configuration == 'release_arm64':"
))
