#!/usr/bin/env bash
# Build the HTTP transport in the private build directory. Never install into Theos.
set -euo pipefail
cd "$(dirname "$0")/.."
project=$PWD
work="${OC9_BUILD:-$PWD/build}/transport"
mkdir -p "$work/downloads"
cd "$work"
tool="${THEOS:-$HOME/theos}/toolchain/linux/iphone/bin"
sdk="${THEOS:-$HOME/theos}/sdks/iPhoneOS10.3.sdk"
jobs=${JOBS:-1}
export PATH="$tool:$PATH"
curl_src=curl-8.24.0
tls_src=mbedtls-3.6.8
ca=cacert-2026-12-03.pem

get_source() {
    local url="$1" digest="$2" file="downloads/${1##*/}"
    if [[ ! -e "$file" ]]; then
        curl --fail --location --proto '=https' --retry 2 -o "$file.part" "$url"
        printf '%s  %s\n' "$digest" "$file.part" | sha256sum --check
        mv "$file.part" "$file"
    else
        printf '%s  %s\n' "$digest" "$file" | sha256sum --check
    fi
}

get_source "https://curl.se/download/$curl_src.tar.xz" fc2186817a3966cc99567da5d7284bcd5ed0538d654a634f666ebeeeebe4b174
get_source "https://github.com/Mbed-TLS/mbedtls/releases/download/$tls_src/$tls_src.tar.bz2" bc54b818e87f49c0b3281dd85d24adaede0e63b4e822e3fbd49c005a38b9595b
get_source "https://curl.se/ca/$ca" e356a5219f234da64b8589947e3a6f1ed9fc0906358c8d354d804bf3c0ff2f12
key=$(sha256sum "$project/Tools/transport.sh" | cut -d' ' -f1)
base="$PWD/$key"
tls="$base/$tls_src"
if [[ ! -f "$base/ready" ]]; then
    mkdir -p "$base"
    tar -xf "downloads/$tls_src.tar.bz2" -C "$base"
    tar -xf "downloads/$curl_src.tar.xz" -C "$base"
    flags="-miphoneos-version-min=6.0 -fno-modules -Os -DMBEDTLS_PLATFORM_MS_TIME_ALT -DMBEDTLS_THREADING_C -DMBEDTLS_THREADING_PTHREAD"
    make -C "$tls" -j"$jobs" lib CC="$tool/clang" AR="$tool/llvm-ar" \
        CFLAGS="-target armv7-apple-ios6.0 -isysroot $sdk $flags -DNDEBUG"
    disabled=()
    for feature in DICT DOH FILE FTP GOPHER IMAP IPFS LDAP LDAPS MQTT POP3 RTSP SMTP TELNET TFTP WEBSOCKETS ALTSVC COOKIES HSTS NETRC PROXY; do
        disabled+=("-DCURL_DISABLE_$feature=ON")
    done
    cmake -S "$base/$curl_src" -B "$base/curl-build" -GNinja \
        -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_SYSTEM_PROCESSOR=armv7 -DCMAKE_C_COMPILER="$tool/clang" \
        -DCMAKE_C_COMPILER_TARGET=armv7-apple-ios6.0 -DCMAKE_OSX_ARCHITECTURES=armv7 \
        -DCMAKE_OSX_SYSROOT="$sdk" -DCMAKE_SYSROOT="$sdk" -DCMAKE_C_FLAGS="$flags -B$tool" \
        -DCMAKE_AR="$tool/llvm-ar" -DCMAKE_RANLIB="$tool/llvm-ranlib" -DCMAKE_FIND_ROOT_PATH="$sdk" \
        -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY \
        -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY -DCMAKE_BUILD_TYPE=MinSizeRel \
        -DBUILD_CURL_EXE=OFF -DBUILD_TESTING=OFF -DBUILD_SHARED_LIBS=OFF -DBUILD_STATIC_LIBS=ON \
        -DBUILD_EXAMPLES=OFF -DCURL_USE_PKGCONFIG=OFF -DCURL_USE_CMAKECONFIG=OFF \
        -DCURL_USE_MBEDTLS=ON -DCURL_USE_OPENSSL=OFF -DMBEDTLS_INCLUDE_DIR="$tls/include" \
        -DMBEDTLS_LIBRARY="$tls/library/libmbedtls.a" -DMBEDX509_LIBRARY="$tls/library/libmbedx509.a" \
        -DMBEDCRYPTO_LIBRARY="$tls/library/libmbedcrypto.a" -DCURL_USE_LIBPSL=OFF -DCURL_USE_LIBSSH2=OFF \
        -DUSE_LIBIDN2=OFF -DUSE_NGHTTP2=OFF -DCURL_ZLIB=OFF -DCURL_ZSTD=OFF -DCURL_BROTLI=OFF \
        -DCURL_CA_BUNDLE=none -DCURL_CA_PATH=none -DHAVE_CLOCK_GETTIME_MONOTONIC=0 -DHAVE_BUILTIN_AVAILABLE=0 "${disabled[@]}"
    cmake --build "$base/curl-build" -j"$jobs"
    touch "$base/ready"
fi
mkdir -p include lib
cp -a "$base/$curl_src/include/curl" "$tls/include/mbedtls" "$tls/include/psa" include/
cp -p "$base/curl-build/lib/libcurl.a" "$tls"/library/libmbed{tls,x509,crypto}.a lib/
cp -p "downloads/$ca" "$project/Resources/cacert.generated.pem"
{
    cat "$base/$curl_src/COPYING" "$tls/LICENSE"
    printf '\nMozilla root certificates, %s. MPL-2.0.\nhttps://curl.se/ca/%s\nhttps://mozilla.org/MPL/2.0/\n' "$ca" "$ca"
} > "$project/Resources/Transport.generated.txt"
