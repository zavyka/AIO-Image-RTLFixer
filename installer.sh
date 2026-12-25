
#!/bin/sh

# AIO Image RTLFixer - Online Installer
# Supported receivers: Dreambox ONE / TWO (ARM64)

REPO="zavyka/AIO-Image-RTLFixer"
PACKAGE="enigma2-plugin-extensions-aio-image-rtlfixer"
TMP_DIR="/tmp/aio-rtlfixer-installer.$$"

log() {
    echo "[AIO RTLFixer] $1"
}

fail() {
    log "ERROR: $1"
    rm -rf "$TMP_DIR"
    exit 1
}

cleanup() {
    rm -rf "$TMP_DIR"
}

trap cleanup EXIT INT TERM

# --------------------------------------------------
# Receiver compatibility
# --------------------------------------------------

MODEL="$(cat /proc/stb/info/model 2>/dev/null)"
ARCH="$(uname -m)"

case "$MODEL" in
    one|two)
        ;;
    *)
        fail "Unsupported receiver: $MODEL"
        ;;
esac

[ "$ARCH" = "aarch64" ] || fail "Unsupported architecture: $ARCH"

command -v dpkg >/dev/null 2>&1 || fail "dpkg is not available"
command -v dpkg-deb >/dev/null 2>&1 || fail "dpkg-deb is not available"

log "Receiver: Dreambox $MODEL"
log "Architecture: ARM64"

# --------------------------------------------------
# Download helper with strict timeouts
# --------------------------------------------------

download() {
    URL="$1"
    OUTPUT="$2"

    rm -f "$OUTPUT"

    if command -v curl >/dev/null 2>&1; then
        curl -fLsS \
            --connect-timeout 5 \
            --max-time 12 \
            --retry 0 \
            -A "AIO-RTLFixer-Installer" \
            "$URL" -o "$OUTPUT" 2>/dev/null && return 0
    fi

    if command -v wget >/dev/null 2>&1; then
        wget -q \
            -T 10 \
            -t 1 \
            -U "AIO-RTLFixer-Installer" \
            -O "$OUTPUT" "$URL" 2>/dev/null && return 0
    fi

    return 1
}

mkdir -p "$TMP_DIR" || fail "Cannot create temporary directory"

# --------------------------------------------------
# Find latest stable GitHub release
# --------------------------------------------------

log "Checking latest GitHub release..."

API_URL="https://api.github.com/repos/$REPO/releases/latest"
API_FILE="$TMP_DIR/release.json"
PACKAGE_URL=""

if download "$API_URL" "$API_FILE"; then

    # Ignore draft/prerelease releases (the API latest endpoint
    # already returns the latest non-draft, non-prerelease release).
    PACKAGE_URL="$(sed -n \
        's/.*"browser_download_url":[[:space:]]*"\([^"]*arm64\.deb\)".*/\1/p' \
        "$API_FILE" | grep "/$PACKAGE" | head -n 1)"

fi

# --------------------------------------------------
# GitHub webpage fallback
# --------------------------------------------------

if [ -z "$PACKAGE_URL" ]; then
    log "GitHub API unavailable; trying Releases webpage..."

    RELEASE_PAGE="$TMP_DIR/releases.html"

    if download "https://github.com/$REPO/releases/latest" "$RELEASE_PAGE"; then

        RELATIVE_URL="$(grep -oE \
            "href=\"/$REPO/releases/download/[^\"]+${PACKAGE}_[^\"]*arm64\.deb\"" \
            "$RELEASE_PAGE" | head -n 1 | sed 's/^href="//;s/"$//')"

        [ -n "$RELATIVE_URL" ] && PACKAGE_URL="https://github.com$RELATIVE_URL"
    fi
fi

[ -n "$PACKAGE_URL" ] || fail "Cannot access a downloadable stable release."

log "Latest package found:"
log "$PACKAGE_URL"

# --------------------------------------------------
# Download package
# --------------------------------------------------

DEB_FILE="$TMP_DIR/package.deb"

log "Downloading package..."

download "$PACKAGE_URL" "$DEB_FILE" || fail "Package download failed."

[ -s "$DEB_FILE" ] || fail "Downloaded package is empty."

# --------------------------------------------------
# Validate downloaded package
# --------------------------------------------------

DEB_NAME="$(dpkg-deb -f "$DEB_FILE" Package 2>/dev/null)"
DEB_ARCH="$(dpkg-deb -f "$DEB_FILE" Architecture 2>/dev/null)"
DEB_VERSION="$(dpkg-deb -f "$DEB_FILE" Version 2>/dev/null)"

[ "$DEB_NAME" = "$PACKAGE" ] || fail "Invalid package name."
[ "$DEB_ARCH" = "arm64" ] || fail "Invalid package architecture."

log "Package version: $DEB_VERSION"

# --------------------------------------------------
# Install
# --------------------------------------------------

log "Installing package..."

if dpkg -i "$DEB_FILE"; then
    log "Installation completed successfully."
else
    log "Trying to resolve package dependencies..."

    apt-get \
        -o Acquire::Retries=0 \
        -o Acquire::http::Timeout=8 \
        -o Acquire::https::Timeout=8 \
        install -f -y

    [ $? -eq 0 ] || fail "Installation or dependency resolution failed."

    dpkg -i "$DEB_FILE" || fail "Package installation failed."
fi

log "AIO Image RTLFixer installed successfully."
log "Restarting Enigma2..."


if command -v systemctl >/dev/null 2>&1; then
    systemctl restart enigma2
else
    killall -9 enigma2
fi

exit 0
