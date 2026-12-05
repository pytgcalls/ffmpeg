function patch_ffmpeg() {
  perl -pi -e 's/require_pkg_config libplacebo "libplacebo >= 7.351.0" libplacebo\/vulkan.h pl_vulkan_create/{ check_pkg_config_header_only libplacebo "libplacebo >= 7.351.0" libplacebo\/vulkan.h "defined PL_API_VER" || die "ERROR: libplacebo not found"; }/' configure
}
