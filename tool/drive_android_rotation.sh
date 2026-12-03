#!/usr/bin/env bash
# Stream Flutter output. A fixed, ordered test handshake allows only
# display-setting changes on the selected disposable Android emulator.
set -euo pipefail

serial=${1:?emulator serial required}
verify=${2:?rotation mode required}
original_size=${3:?initial display size required}
[[ $serial =~ ^emulator-[0-9]+$ ]]
[[ $original_size =~ ^[0-9]+x[0-9]+$ ]]
[[ $verify == true || $verify == false ]]

steps=(standard-portrait standard-landscape return-portrait restore-compact)
stage=0
while IFS= read -r line || [[ -n $line ]]; do
  printf '%s\n' "$line"
  [[ $line == 'OSCC rotation request: '* ]] || continue
  if [[ $verify != true || $stage -ge ${#steps[@]} || $line != "OSCC rotation request: ${steps[$stage]}" ]]; then
    echo 'Unexpected emulator rotation test marker' >&2
    exit 1
  fi

  case ${steps[$stage]} in
    standard-portrait)
      adb -s "$serial" shell wm user-rotation lock 0
      adb -s "$serial" shell wm size 880x1920
      ;;
    standard-landscape) adb -s "$serial" shell wm user-rotation lock 1 ;;
    return-portrait) adb -s "$serial" shell wm user-rotation lock 0 ;;
    restore-compact)
      adb -s "$serial" shell wm size "$original_size"
      adb -s "$serial" shell wm user-rotation free
      ;;
  esac
  stage=$((stage + 1))
done

if [[ $verify == true && $stage -ne ${#steps[@]} ]]; then
  echo 'Flutter did not complete the emulator rotation test handshake' >&2
  exit 1
fi
