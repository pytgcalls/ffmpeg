function patch_ffmpeg() {
  perl -pi -e 's/require_pkg_config libplacebo "libplacebo >= 7.351.0" libplacebo\/vulkan.h pl_vulkan_create/{ test_pkg_config_cpp libplacebo "libplacebo >= 7.351.0" libplacebo\/vulkan.h "defined PL_API_VER" && add_cflags \$libplacebo_cflags || die "ERROR: libplacebo not found"; }/' configure
}
