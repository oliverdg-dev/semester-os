#!/usr/bin/env bash
# Runs the integration journey on a device or emulator: tool/test_integration.sh <device-id>
# Warning: it installs a test build over SemesterOS and removes it afterwards, with its
# data. Use a dedicated simulator or emulator, never one that holds real or demo data.
source "$(dirname "$0")/_common.sh"
if [ $# -lt 1 ]; then
  echo "Usage: tool/test_integration.sh <device-id>   (list devices with: flutter devices)" >&2
  exit 2
fi
if [ ! -d integration_test ]; then
  echo "No integration_test/ directory in this checkout." >&2
  exit 1
fi
echo "Warning: this replaces the installed SemesterOS on $1 and deletes its data." >&2
echo "Use a dedicated simulator or emulator. Press Ctrl-C now to stop." >&2
sleep 5
"${FLUTTER[@]}" test integration_test -d "$1"
