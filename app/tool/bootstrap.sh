#!/usr/bin/env bash
# Generates the Flutter platform projects and applies Shavix patches.
set -euo pipefail
cd "$(dirname "$0")/.."
flutter create --org app --project-name shavix --platforms android,windows . >/dev/null
# the template test references a MyApp class that Shavix does not have
if grep -q "MyApp" test/widget_test.dart 2>/dev/null; then rm -f test/widget_test.dart; fi
python3 tool/patch_platforms.py
python3 tool/fetch_fonts.py
flutter pub get
dart run flutter_launcher_icons
echo "Shavix app bootstrapped."
