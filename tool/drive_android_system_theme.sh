#!/usr/bin/env bash
# Stream Flutter's native test output. Only ordered, fixed appearance changes
# are allowed, and only on the selected disposable Android emulator.
set -euo pipefail

serial=${1:?emulator serial required}
[[ $serial =~ ^emulator-[0-9]+$ ]]

steps=(initial-light switch-dark return-light)
stage=0
while IFS= read -r line || [[ -n $line ]]; do
  printf '%s\n' "$line"
  [[ $line == 'OSCC theme request: '* ]] || continue
  if [[ $stage -ge ${#steps[@]} || $line != "OSCC theme request: ${steps[$stage]}" ]]; then
    echo 'Unexpected Android theme test marker' >&2
    exit 1
  fi

  case ${steps[$stage]} in
    initial-light|return-light) adb -s "$serial" shell cmd uimode night no ;;
    switch-dark) adb -s "$serial" shell cmd uimode night yes ;;
  esac
  stage=$((stage + 1))
done

if [[ $stage -ne ${#steps[@]} ]]; then
  echo 'Flutter did not complete the Android theme test handshake' >&2
  exit 1
fi
