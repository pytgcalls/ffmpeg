source /dev/stdin <<< "$(curl -s https://raw.githubusercontent.com/pytgcalls/build-toolkit/refs/heads/master/build-toolkit.sh)"

require msvc
require xcode
require venv
require ndk

if is_windows; then
  require clang-23
fi

import patch-opus.sh
import patch-glslang.sh
import patch-ffmpeg.sh
import setup-libcxx.sh
import libraries.properties
import libraries.properties from "github.com/pytgcalls/mesa"
import meson from python3
import ninja from python3

sysroot_dir="$BUILD_KIT_DIR/usr"

if is_linux; then
  build_and_install "libva" meson --prefix="$sysroot_dir" -Dwith_x11=no -Dwith_glx=no -Dwith_wayland=no
  build_and_install "libvdpau" meson --prefix="$sysroot_dir"
fi

if is_linux || is_windows; then
  build_and_install "nv-codec-headers" make --prefix="$sysroot_dir"
  amf_version="$(dependency_version "AMF")"
  mkdir -p "$sysroot_dir/include"
  curl -sfL "https://github.com/GPUOpen-LibrariesAndSDKs/AMF/releases/download/$amf_version/AMF-headers-$amf_version.tar.gz" | tar xz -C "$sysroot_dir/include" --strip-components=1
fi

if is_windows; then
  build_and_install "zlib" cmake -G "Visual Studio 17 2022" -A x64 -DCMAKE_INSTALL_PREFIX="$sysroot_dir" -DZLIB_BUILD_EXAMPLES=OFF
  cp "$sysroot_dir/lib/zlibstatic.lib" "$sysroot_dir/lib/z.lib"
  sed -i 's/^#ifdef HAVE_UNISTD_H/#if HAVE_UNISTD_H/' "$sysroot_dir/include/zconf.h"
fi

if is_linux || is_windows; then
  build_and_install "libcxx" clone
  build_and_install "buildtools" clone
  cp "$DEFAULT_BUILD_FOLDER/buildtools/third_party/libc++/__config_site" "$DEFAULT_BUILD_FOLDER/libcxx/include/"
  cp "$DEFAULT_BUILD_FOLDER/buildtools/third_party/libc++/__assertion_handler" "$DEFAULT_BUILD_FOLDER/libcxx/include/"

  build_and_install "glslang" cmake-static \
    --setup-commands="patch_glslang" \
    -DCMAKE_INSTALL_PREFIX="$sysroot_dir" \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
    -DENABLE_OPT=OFF \
    -DGLSLANG_TESTS=OFF \
    -DENABLE_GLSLANG_BINARIES=OFF \
    -DENABLE_HLSL=OFF \
    -DENABLE_SPVREMAPPER=OFF \
    -DGLSLANG_ENABLE_INSTALL=ON \
    --linux="-DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ \
        -DCMAKE_CXX_FLAGS='$(libcxx_flags) -fvisibility=hidden -ffunction-sections -fdata-sections'" \
    --windows="-G 'NMake Makefiles' -DCMAKE_C_COMPILER=clang-cl -DCMAKE_CXX_COMPILER=clang-cl \
        -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded \
        -DCMAKE_CXX_FLAGS='$(libcxx_flags_win)'"

  if is_windows; then
    msvc_cross_file="$MESON_CROSS_FILE"
    MESON_CROSS_FILE="$BUILD_KIT_DIR/clang-cl.ini"
    sed -e "s|^c = .*|c = '$(mixed_path "$CLANG_BIN/clang-cl.exe")'|" \
        -e "s|^cpp = .*|cpp = '$(mixed_path "$CLANG_BIN/clang-cl.exe")'\\nwindres = '$(mixed_path "$WINDOWS_KITS_BASE_PATH/bin/$WINDOWS_KITS_VERSION/x64/rc.exe")'|" \
        "$msvc_cross_file" > "$MESON_CROSS_FILE"
  else
    default_ldflags="$LDFLAGS"
    export CC=clang CXX=clang++ LDFLAGS="${LDFLAGS//-static-libstdc++/}"
  fi
  build_and_install "libplacebo" meson-static \
    --update-submodules \
    --prefix="$sysroot_dir" \
    -Db_staticpic=true \
    -Dvulkan-sdk="$(to_windows "$sysroot_dir")" \
    -Dvulkan=enabled \
    -Dvk-proc-addr=disabled \
    -Dglslang=enabled \
    -Dshaderc=disabled \
    -Dopengl=disabled \
    -Dd3d11=disabled \
    -Dlcms=disabled \
    -Ddovi=disabled \
    -Dlibdovi=disabled \
    -Dunwind=disabled \
    -Dxxhash=disabled \
    -Ddemos=false \
    -Dtests=false \
    --linux="-Dprefer_static=true \
        -Dc_args='-I$sysroot_dir/include -fvisibility=hidden -ffunction-sections -fdata-sections' \
        -Dcpp_args='$(libcxx_flags) -I$sysroot_dir/include -fvisibility=hidden -ffunction-sections -fdata-sections' \
        -Dcpp_link_args=-nostdlib++" \
    --windows="-Db_vscrt=mt \
        -Dc_args='-I$(mixed_path "$sysroot_dir/include")' \
        -Dcpp_args='$(libcxx_flags_win) -I$(mixed_path "$sysroot_dir/include")'"
  if is_windows; then
    MESON_CROSS_FILE="$msvc_cross_file"
  else
    unset CC CXX
    export LDFLAGS="$default_ldflags"
  fi
fi

arch_builds=("default")

if is_android; then
  arch_builds=(
    "x86_64"
    "x86"
    "arm64-v8a"
    "armv7-a"
  )
elif is_ios; then
  arch_builds=(
    "arm64"
    "arm64-simulator"
  )
fi

for arch in "${arch_builds[@]}"; do
  if is_windows; then
    build_and_install "opus" cmake -G "Visual Studio 17 2022" -A x64 -DCMAKE_INSTALL_PREFIX="$sysroot_dir"
  elif is_android; then
    build_and_install "opus" cmake -DCMAKE_TOOLCHAIN_FILE="$(android_tool toolchain)" \
        -DANDROID_ABI="$(normalize_arch "$arch" "fancy")" --setup-commands="patch_opus" --prefix="$sysroot_dir" \
        -DCMAKE_C_FLAGS="-O2 -fvisibility=hidden -ffunction-sections -fdata-sections -g -fno-omit-frame-pointer"
  elif is_ios; then
    build_and_install "opus" cmake -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_SYSTEM_PROCESSOR=arm64 \
        -DCMAKE_OSX_SYSROOT="$(ios_tool sdk "$arch")" -DCMAKE_OSX_ARCHITECTURES=arm64 \
        -DCMAKE_OSX_DEPLOYMENT_TARGET="$IOS_DEPLOYMENT_TARGET" --prefix="$sysroot_dir" \
        -DCMAKE_C_FLAGS="-O2 -fvisibility=hidden -ffunction-sections -fdata-sections"
  else
    build_and_install "opus" configure --prefix="$sysroot_dir"
  fi
  build_and_install "FFmpeg" configure-static \
    --setup-commands="patch_ffmpeg" \
    --linux="--target-os=linux \
        --enable-vaapi \
        --enable-vdpau \
        --enable-libdrm \
        --enable-hwaccel=h264_vaapi \
        --enable-hwaccel=h264_vdpau \
        --enable-hwaccel=hevc_vaapi \
        --enable-hwaccel=hevc_vdpau \
        --enable-hwaccel=mpeg2_vaapi \
        --enable-hwaccel=mpeg2_vdpau \
        --enable-hwaccel=mpeg4_vaapi \
        --enable-hwaccel=mpeg4_vdpau \
        --disable-xlib \
        --disable-bzlib \
        --extra-ldflags=-pthread" \
    --windows="--target-os=win64 \
        --toolchain=msvc \
        --enable-d3d12va" \
    --macos="--target-os=darwin \
        --enable-videotoolbox \
        --enable-hwaccel=h264_videotoolbox \
        --enable-hwaccel=hevc_videotoolbox \
        --extra-ldflags='-pthread -lbz2 -lz'" \
    --android="--target-os=android \
        --enable-cross-compile \
        --cc=$(android_tool cc "$arch") \
        --cxx=$(android_tool cxx "$arch") \
        --ar=$(android_tool ar) \
        --nm=$(android_tool nm) \
        --ranlib=$(android_tool ranlib) \
        --strip=$(android_tool strip) \
        --sysroot=$(android_tool sysroot) \
        --arch=$(normalize_arch "$arch") \
        --cpu=$(normalize_arch "$arch" "cpu") \
        --extra-ldflags='$(android_tool builtins "$arch") -nostdlib -lc -lm -ldl -pthread' \
        --disable-x86asm \
        $(if [[ "$arch" == "x86" || "$arch" == "x86_64" ]]; then echo "--disable-asm"; fi) \
        $(if [[ "$arch" == "arm64-v8a" || "$arch" == "armv7-a" ]]; then echo "--enable-neon"; fi)" \
    --ios="--target-os=darwin \
        --enable-cross-compile \
        --arch=aarch64 \
        --cc='$(ios_tool cc "$arch") -target $(ios_tool target "$arch")' \
        --cxx='$(ios_tool cxx "$arch") -target $(ios_tool target "$arch")' \
        --ar=$(ios_tool ar "$arch") \
        --nm=$(ios_tool nm "$arch") \
        --ranlib=$(ios_tool ranlib "$arch") \
        --strip=$(ios_tool strip "$arch") \
        --sysroot=$(ios_tool sysroot "$arch") \
        --enable-videotoolbox \
        --enable-hwaccel=h264_videotoolbox \
        --enable-hwaccel=hevc_videotoolbox \
        --extra-ldflags='-lbz2 -lz'" \
    --linux-windows="--enable-ffnvcodec \
        --enable-nvdec \
        --enable-cuvid \
        --enable-hwaccel=h264_nvdec \
        --enable-hwaccel=hevc_nvdec \
        --enable-hwaccel=mpeg2_nvdec \
        --enable-hwaccel=mpeg4_nvdec \
        --enable-nvenc \
        --enable-cuda-llvm \
        --enable-amf \
        --enable-vulkan \
        --enable-libplacebo \
        --extra-cflags=-I$(mixed_path "$DEFAULT_BUILD_FOLDER/libplacebo/3rdparty/Vulkan-Headers/include")" \
    --linux-macos-android-ios="--extra-cflags='-fvisibility=hidden -ffunction-sections -fdata-sections -O2 -fomit-frame-pointer $(if is_apple; then echo -fno-common; fi)'" \
    --disable-programs --disable-doc \
    --enable-network --disable-everything \
    --disable-schannel \
    --enable-runtime-cpudetect --enable-protocol=file \
    --enable-protocol=tcp \
    --enable-protocol=udp \
    --enable-protocol=rtp \
    --enable-protocol=rtmp \
    --enable-protocol=rtmpt \
    --enable-hwaccels --disable-dxva2 \
    --enable-libopus \
    --enable-decoder=h264 \
    --enable-decoder=mp3 \
    --enable-decoder=mp3adu \
    --enable-decoder=mp3adufloat \
    --enable-decoder=mp3float \
    --enable-decoder=mp3on4 \
    --enable-decoder=mp3on4float \
    --enable-decoder=mp1 \
    --enable-decoder=mp1float \
    --enable-decoder=mp2 \
    --enable-decoder=mp2float \
    --enable-decoder=mpeg4 \
    --enable-decoder=hevc \
    --enable-decoder=h264_amf \
    --enable-decoder=hevc_amf \
    --enable-decoder=av1_amf \
    --enable-decoder=vp9_amf \
    --enable-decoder=msmpeg4v2 \
    --enable-decoder=msmpeg4v3 \
    --enable-decoder=opus \
    --enable-decoder=flac \
    --enable-decoder=alac \
    --enable-decoder=vorbis \
    --enable-decoder=pcm_alaw \
    --enable-decoder=pcm_f32be \
    --enable-decoder=pcm_f32le \
    --enable-decoder=pcm_f64be \
    --enable-decoder=pcm_f64le \
    --enable-decoder=pcm_lxf \
    --enable-decoder=pcm_mulaw \
    --enable-decoder=pcm_s16be \
    --enable-decoder=pcm_s16be_planar \
    --enable-decoder=pcm_s16le \
    --enable-decoder=pcm_s16le_planar \
    --enable-decoder=pcm_s24be \
    --enable-decoder=pcm_s24daud \
    --enable-decoder=pcm_s24le \
    --enable-decoder=pcm_s24le_planar \
    --enable-decoder=pcm_s32be \
    --enable-decoder=pcm_s32le \
    --enable-decoder=pcm_s32le_planar \
    --enable-decoder=pcm_s64be \
    --enable-decoder=pcm_s64le \
    --enable-decoder=pcm_s8 \
    --enable-decoder=pcm_s8_planar \
    --enable-decoder=pcm_u16be \
    --enable-decoder=pcm_u16le \
    --enable-decoder=pcm_u24be \
    --enable-decoder=pcm_u24le \
    --enable-decoder=pcm_u32be \
    --enable-decoder=pcm_u32le \
    --enable-decoder=pcm_u8 \
    --enable-decoder=wavpack \
    --enable-decoder=aac \
    --enable-decoder=aac_fixed \
    --enable-decoder=aac_latm \
    --enable-encoder=libopus \
    --enable-encoder=h264_nvenc \
    --enable-encoder=h264_amf \
    --enable-encoder=h264_vaapi \
    --enable-encoder=h264_d3d12va \
    --enable-encoder=h264_videotoolbox \
    --enable-encoder=hevc_nvenc \
    --enable-encoder=hevc_amf \
    --enable-encoder=hevc_vaapi \
    --enable-encoder=hevc_d3d12va \
    --enable-encoder=hevc_videotoolbox \
    --enable-encoder=av1_nvenc \
    --enable-encoder=av1_amf \
    --enable-encoder=av1_vaapi \
    --enable-encoder=av1_d3d12va \
    --enable-encoder=vp8_vaapi \
    --enable-encoder=vp9_vaapi \
    --enable-encoder=flac \
    --enable-encoder=aac \
    --enable-demuxer=h264 \
    --enable-demuxer=hevc \
    --enable-demuxer=matroska \
    --enable-demuxer=m4v \
    --enable-demuxer=mov \
    --enable-demuxer=mp3 \
    --enable-demuxer=ogg \
    --enable-demuxer=wav \
    --enable-demuxer=aac \
    --enable-demuxer=flac \
    --enable-demuxer=aiff \
    --enable-demuxer=avi \
    --enable-demuxer=flv \
    --enable-demuxer=live_flv \
    --enable-demuxer=mpegts \
    --enable-demuxer=rtsp \
    --enable-demuxer=rtp \
    --enable-demuxer=sdp \
    --enable-demuxer=image2 \
    --enable-demuxer=image_png_pipe \
    --enable-demuxer=image_jpeg_pipe \
    --enable-demuxer=image_webp_pipe \
    --enable-demuxer=image_bmp_pipe \
    --enable-demuxer=gif \
    --enable-demuxer=apng \
    --enable-decoder=png \
    --enable-decoder=apng \
    --enable-decoder=mjpeg \
    --enable-decoder=webp \
    --enable-decoder=bmp \
    --enable-decoder=gif \
    --enable-parser=png \
    --enable-parser=mjpeg \
    --enable-parser=webp \
    --enable-parser=bmp \
    --enable-parser=gif \
    --enable-decoder=vp8 \
    --enable-decoder=vp9 \
    --enable-decoder=av1 \
    --enable-filter=aformat \
    --enable-filter=format \
    --enable-filter=volume \
    --enable-filter=atempo \
    --enable-filter=asetrate \
    --enable-filter=aresample \
    --enable-filter=bass \
    --enable-filter=treble \
    --enable-filter=dynaudnorm \
    --enable-filter=afade \
    --enable-filter=hflip \
    --enable-filter=vflip \
    --enable-filter=transpose \
    --enable-filter=lutyuv \
    --enable-filter=hue \
    --enable-filter=crop \
    --enable-filter=setpts \
    --enable-filter=scale_vaapi \
    --enable-filter=scale_cuda \
    --enable-filter=scale_d3d11 \
    --enable-filter=scale_d3d12 \
    --enable-filter=vpp_amf \
    --enable-filter=scale_vt \
    --enable-filter=libplacebo \
    --enable-muxer=ogg \
    --enable-muxer=opus \
    --enable-muxer=mp4 \
    --enable-muxer=matroska \
    --enable-muxer=webm \
    --enable-muxer=wav \
    --enable-muxer=flac \
    --enable-parser=h264 \
    --enable-parser=hevc \
    --enable-parser=mpegaudio \
    --enable-parser=mpeg4video \
    --enable-parser=opus \
    --enable-parser=flac \
    --enable-parser=vorbis \
    --enable-parser=aac \
    --enable-parser=aac_latm

  if is_linux; then
    convert_to_static "libva" "libva" "libva-drm" --compiler="clang"
    copy_libs "libva" "artifacts" "libva" "libva-drm"
    convert_to_static "libvdpau" --compiler="clang"
    copy_libs "libvdpau" "artifacts"
  fi

  copy_libs "FFmpeg" "artifacts" "avcodec" "avfilter" "avformat" "avutil" "swresample" "swscale" --arch="$arch"
  if is_linux || is_windows; then
    copy_libs "libplacebo" "artifacts" "placebo"
    copy_libs "glslang" "artifacts" "glslang" "glslang-default-resource-limits" "SPIRV" "MachineIndependent" "OSDependent" "GenericCodeGen"
  fi
  if is_windows; then
    cp "$sysroot_dir/lib/z.lib" "artifacts/lib/z.lib"
  fi
done