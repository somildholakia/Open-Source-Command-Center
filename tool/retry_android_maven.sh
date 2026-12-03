#!/usr/bin/env bash
# Keep Flutter output live for the Android test drivers while allowing a
# single bounded backoff for Maven Central throttling during Gradle setup.
set -euo pipefail

if [[ ${1:-} != flutter ]] ||
  ! { [[ ${2:-} == test ]] || [[ ${2:-} == build && ${3:-} == apk ]]; }; then
  printf '%s\n' 'Usage: retry_android_maven.sh flutter {test|build apk} [args...]' >&2
  exit 2
fi

log=$(mktemp)
trap 'rm -f -- "$log"' EXIT
set +e
"$@" 2>&1 | tee "$log"
statuses=("${PIPESTATUS[@]}")
set -e
if (( statuses[1] != 0 )); then
  exit "${statuses[1]}"
fi
if (( statuses[0] == 0 )); then
  exit 0
fi

# Match the actual Gradle dependency error. A printed 429 by itself is not
# enough. Once Flutter has built or started installing an APK (or reported
# a test exception), do not retry: real test/installation failures stay red.
if ! grep -Eq 'Could not (GET|HEAD) .*https://repo\.maven\.apache\.org/maven2/.*Received status code 429 from server: Too Many Requests' "$log" ||
  ! grep -Eq 'Gradle task assembleDebug failed with exit code [0-9]+' "$log" ||
  grep -Eq '(^|[[:space:]])(Installing|Built)[[:space:]].*\.apk|EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK' "$log"; then
  exit "${statuses[0]}"
fi

printf '%s\n' 'Maven Central rate-limited Gradle before APK installation. Retrying once after 45 seconds.' >&2
sleep 45
# Stream the second attempt unchanged and do not loop or swallow its result.
"$@" 2>&1
