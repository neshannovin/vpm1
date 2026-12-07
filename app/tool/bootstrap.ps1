# Generates the Flutter platform projects and applies Shavix patches (Windows).
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")
flutter create --org app --project-name shavix --platforms android,windows . | Out-Null
if ((Test-Path test/widget_test.dart) -and (Select-String -Path test/widget_test.dart -Pattern "MyApp" -Quiet)) {
  Remove-Item test/widget_test.dart
}
python tool/patch_platforms.py
python tool/fetch_fonts.py
flutter pub get
dart run flutter_launcher_icons
Write-Host "Shavix app bootstrapped."
