#!/usr/bin/env bash
# Feed two fixed synthetic strings to the focused search field in the
# disposable installed test. Never forward arbitrary output to Android.
set -euo pipefail

serial=${1:?emulator serial required}
[[ $serial =~ ^emulator-[0-9]+$ ]]

stage=0
while IFS= read -r line || [[ -n $line ]]; do
  printf '%s\n' "$line"
  [[ $line == 'OSCC Activity keyboard request: '* ]] || continue
  case "$stage:$line" in
    '0:OSCC Activity keyboard request: initial')
      adb -s "$serial" shell input text elsewhere
      ;;
    '1:OSCC Activity keyboard request: replacement')
      adb -s "$serial" shell input text keyboardfixture
      ;;
    *)
      echo 'Unexpected Android Activity keyboard test marker' >&2
      exit 1
      ;;
  esac
  stage=$((stage + 1))
done

if [[ $stage -ne 2 ]]; then
  echo 'Flutter did not complete the Android Activity keyboard handshake' >&2
  exit 1
fi
