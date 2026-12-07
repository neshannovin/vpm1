#!/usr/bin/env python3
"""Shavix: patch the Flutter-generated android/ and windows/ projects.

Run after `flutter create --org app --project-name shavix --platforms android,windows .`
Idempotent: safe to run multiple times.
"""
import pathlib
import re
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent


def patch_android() -> None:
    android = ROOT / "android"
    if not android.exists():
        print("android/ missing - skipped")
        return
    # 1) copy native sources/resources (overwrites the template MainActivity)
    overlay = ROOT / "android_overlay"
    for src in overlay.rglob("*"):
        if src.is_file():
            dst = android / src.relative_to(overlay)
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
    # remove template MainActivity in other packages (if any)
    for kt in (android / "app/src/main/kotlin").rglob("MainActivity.kt"):
        if kt.parent != android / "app/src/main/kotlin/app/shavix":
            kt.unlink()
    for java in (android / "app/src/main/java").rglob("MainActivity.java") if (android / "app/src/main/java").exists() else []:
        java.unlink()

    # 2) manifest
    manifest = android / "app/src/main/AndroidManifest.xml"
    m = manifest.read_text(encoding="utf-8")
    if "BIND_VPN_SERVICE" not in m:
        perms = """
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_SPECIAL_USE" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
    <uses-permission android:name="android.permission.QUERY_ALL_PACKAGES" />
"""
        m = re.sub(r"(<manifest[^>]*>)", r"\1" + perms, m, count=1)
        services = """
        <service
            android:name=".ShavixVpnService"
            android:exported="false"
            android:foregroundServiceType="specialUse"
            android:permission="android.permission.BIND_VPN_SERVICE">
            <intent-filter>
                <action android:name="android.net.VpnService" />
            </intent-filter>
            <property
                android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"
                android:value="vpn" />
        </service>
        <service
            android:name=".ShavixTileService"
            android:exported="true"
            android:icon="@drawable/ic_shavix_tile"
            android:label="Shavix"
            android:permission="android.permission.BIND_QUICK_SETTINGS_TILE">
            <intent-filter>
                <action android:name="android.service.quicksettings.action.QS_TILE" />
            </intent-filter>
        </service>
"""
        m = m.replace("</application>", services + "    </application>", 1)
        deeplink = """
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="shavix" />
            </intent-filter>
"""
        m = re.sub(r'(<category android:name="android.intent.category.LAUNCHER"\s*/>\s*</intent-filter>)',
                   r"\1" + deeplink, m, count=1)
    m = re.sub(r'android:label="[^"]*"', 'android:label="Shavix"', m, count=1)
    manifest.write_text(m, encoding="utf-8")

    # 3) gradle: link the gomobile AAR, raise minSdk
    gradle_kts = android / "app/build.gradle.kts"
    gradle_groovy = android / "app/build.gradle"
    if gradle_kts.exists():
        g = gradle_kts.read_text(encoding="utf-8")
        g = re.sub(r"minSdk\s*=\s*[^\n]+", "minSdk = 24", g, count=1)
        if "shavix.aar" not in g:
            g += '\ndependencies {\n    implementation(files("libs/shavix.aar"))\n}\n'
        if "jniLibs" not in g:
            g = g.replace("android {", "android {\n    packaging {\n        jniLibs {\n            useLegacyPackaging = true\n        }\n    }", 1)
        gradle_kts.write_text(g, encoding="utf-8")
    elif gradle_groovy.exists():
        g = gradle_groovy.read_text(encoding="utf-8")
        g = re.sub(r"minSdk(Version)?\s*=?\s*[^\n]+", "minSdkVersion 24", g, count=1)
        if "shavix.aar" not in g:
            g += "\ndependencies {\n    implementation files('libs/shavix.aar')\n}\n"
        gradle_groovy.write_text(g, encoding="utf-8")
    else:
        sys.exit("no app/build.gradle(.kts) found")
    (android / "app/libs").mkdir(parents=True, exist_ok=True)
    print("android patched")


def patch_windows() -> None:
    main_cpp = ROOT / "windows/runner/main.cpp"
    if not main_cpp.exists():
        print("windows/ missing - skipped")
        return
    c = main_cpp.read_text(encoding="utf-8")
    c = re.sub(r'window\.Create\(L"[^"]*"', 'window.Create(L"Shavix"', c)
    c = re.sub(r"Win32Window::Size size\(\d+, \d+\);", "Win32Window::Size size(1220, 800);", c)
    main_cpp.write_text(c, encoding="utf-8")
    rc = ROOT / "windows/runner/Runner.rc"
    if rc.exists():
        r = rc.read_text(encoding="utf-8", errors="ignore")
        r = r.replace('"FileDescription", "shavix"', '"FileDescription", "Shavix"')
        r = r.replace('"ProductName", "shavix"', '"ProductName", "Shavix"')
        rc.write_text(r, encoding="utf-8")
    print("windows patched")


if __name__ == "__main__":
    patch_android()
    patch_windows()
