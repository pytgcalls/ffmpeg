function libcxx_flags() {
    local flags="-D_LIBCPP_ABI_NAMESPACE=Cr -D_LIBCPP_ABI_VERSION=2 -D_LIBCPP_DISABLE_AVAILABILITY -D_LIBCPP_HARDENING_MODE=_LIBCPP_HARDENING_MODE_EXTENSIVE -nostdinc++ -isystem$DEFAULT_BUILD_FOLDER/libcxx/include"
    if is_musl; then
        flags="$flags -D_LIBCPP_PROVIDES_DEFAULT_RUNE_TABLE"
    fi
    echo "$flags"
}

function mixed_path() {
    if is_windows; then
        cygpath -m "$1"
    else
        echo "$1"
    fi
}

function libcxx_flags_win() {
    echo "-D_LIBCPP_ABI_NAMESPACE=Cr -D_LIBCPP_ABI_VERSION=2 -D_LIBCPP_DISABLE_AVAILABILITY -D_LIBCPP_DISABLE_VISIBILITY_ANNOTATIONS -D_LIBCPP_HARDENING_MODE=_LIBCPP_HARDENING_MODE_EXTENSIVE -I$(mixed_path "$DEFAULT_BUILD_FOLDER/libcxx/include")"
}
