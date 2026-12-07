; Shavix Windows installer (Inno Setup 6)
#ifndef SourceDir
  #define SourceDir "..\app\build\windows\x64\runner\Release"
#endif
#ifndef OutDir
  #define OutDir "..\dist"
#endif

[Setup]
AppId={{6E1B7C52-3B5B-4C34-9E5F-5A4D0C7E2B11}
AppName=Shavix
AppVersion=1.0.0
AppPublisher=Shavix
DefaultDirName={autopf}\Shavix
DefaultGroupName=Shavix
OutputDir={#OutDir}
OutputBaseFilename=Shavix-windows-x64-setup
Compression=lzma2
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{group}\Shavix"; Filename: "{app}\shavix.exe"
Name: "{autodesktop}\Shavix"; Filename: "{app}\shavix.exe"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked

[Run]
Filename: "{app}\shavix.exe"; Description: "Launch Shavix"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{cmd}"; Parameters: "/C taskkill /IM shavix-core.exe /F"; Flags: runhidden; RunOnceId: "KillCore"
