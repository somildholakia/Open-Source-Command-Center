#!/usr/bin/env bash
# Checks Android Gradle's real signing variants without building a release.
set -euo pipefail
root="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root/android"
scratch="$(mktemp -d)"
chmod 700 "$scratch"
trap 'rm -rf -- "$scratch"' EXIT
unset OSCC_ANDROID_RELEASE_STORE_FILE OSCC_ANDROID_RELEASE_STORE_PASSWORD \
    OSCC_ANDROID_RELEASE_KEY_ALIAS OSCC_ANDROID_RELEASE_KEY_PASSWORD

report() {
    bash ./gradlew --offline --console=plain --quiet :app:signingReport > "$1" 2>&1
}

variant_has() {
    local file="$1" variant="$2" expected="$3"
    # Only check one Gradle variant block. Do not expose even fixture reports.
    awk -v variant="$variant" -v expected="$expected" '
        /^Variant: / { active = $0 == "Variant: " variant }
        active && $0 == expected { found = 1 }
        END { exit !found }
    ' "$file"
}

report "$scratch/default.txt"
variant_has "$scratch/default.txt" debug 'Config: debug'
variant_has "$scratch/default.txt" release 'Config: null'

if OSCC_ANDROID_RELEASE_KEY_ALIAS=oscc-fixture report "$scratch/partial.txt"; then
    echo 'Gradle unexpectedly accepted incomplete release signing configuration.' >&2
    exit 1
fi
grep -Fq 'Provide all four OSCC_ANDROID_RELEASE_* signing variables' "$scratch/partial.txt"

# This private, throwaway signingReport fixture is never uploaded or used to
# build a release. It is distinct from the ordinary Android debug keystore.
fixture_password='ephemeral-local-test'
keystore="$scratch/fixture.p12"
keytool -genkeypair -keystore "$keystore" -storetype PKCS12 \
    -storepass "$fixture_password" -keypass "$fixture_password" \
    -alias oscc-fixture -dname 'CN=Local signing policy fixture' \
    -keyalg RSA -keysize 2048 -validity 1 >/dev/null 2>&1
export OSCC_ANDROID_RELEASE_STORE_FILE="$keystore"
export OSCC_ANDROID_RELEASE_STORE_PASSWORD="$fixture_password"
export OSCC_ANDROID_RELEASE_KEY_PASSWORD="$fixture_password"
export OSCC_ANDROID_RELEASE_KEY_ALIAS=oscc-fixture
report "$scratch/configured.txt"
variant_has "$scratch/configured.txt" release 'Config: osccRelease'
variant_has "$scratch/configured.txt" release 'Alias: oscc-fixture'
variant_has "$scratch/configured.txt" debug 'Config: debug'

if OSCC_ANDROID_RELEASE_KEY_ALIAS=androiddebugkey report "$scratch/debug-alias.txt"; then
    echo 'Gradle unexpectedly accepted the Android debug signing alias.' >&2
    exit 1
fi
grep -Fq 'The Android debug key cannot be used as the release signing alias.' "$scratch/debug-alias.txt"
echo 'Release signing policy passed: unsigned default, partial/debug alias rejected, configured fixture mapped.'
