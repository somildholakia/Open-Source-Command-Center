#!/usr/bin/env bash
# Prepare one named, disposable API 34 AVD on this GitHub-hosted runner.
set -euo pipefail
test -c /dev/kvm
sudo chmod a+rw /dev/kvm
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"
tools="$sdk/cmdline-tools/latest/bin"
if [[ ! -x "$tools/sdkmanager" ]]; then
  versioned=( "$sdk"/cmdline-tools/*/bin/sdkmanager )
  if [[ ! -x "${versioned[0]}" ]]; then
    echo "::error::Android command-line tools are missing from $sdk"
    exit 1
  fi
  tools="$(dirname "${versioned[0]}")"
fi
# avdmanager and the emulator must use the same directory.
export ANDROID_USER_HOME="$RUNNER_TEMP/oscc-android"
export ANDROID_AVD_HOME="$ANDROID_USER_HOME/avd"
mkdir -p "$ANDROID_AVD_HOME"
{
  echo "ANDROID_HOME=$sdk"
  echo "ANDROID_USER_HOME=$ANDROID_USER_HOME"
  echo "ANDROID_AVD_HOME=$ANDROID_AVD_HOME"
} >> "$GITHUB_ENV"
echo "$sdk/platform-tools" >> "$GITHUB_PATH"
image='system-images;android-34;google_apis;x86_64'
"$tools/sdkmanager" --sdk_root="$sdk" --install 'platform-tools' 'emulator' "$image"
echo no | "$tools/avdmanager" create avd --force --name oscc-preview --package "$image"
"$sdk/emulator/emulator" -list-avds | grep -Fx oscc-preview
