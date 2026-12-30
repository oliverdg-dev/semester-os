#!/usr/bin/env bash
# Everything CI runs: version pin, format, analyze, app tests, scheduler tests.
# CI passes --no-app-tests here and runs the app tests in parallel jobs.
source "$(dirname "$0")/_common.sh"

check_flutter_version
"${DART[@]}" format --output=none --set-exit-if-changed lib test packages/semester_scheduler/lib packages/semester_scheduler/test
"${FLUTTER[@]}" analyze
(cd packages/semester_scheduler && "${DART[@]}" analyze)
if [ "${1:-}" != "--no-app-tests" ]; then
  "${FLUTTER[@]}" test --exclude-tags golden
fi
(cd packages/semester_scheduler && TZ=America/New_York "${DART[@]}" test)
echo "All checks passed."
