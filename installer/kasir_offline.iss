; Inno Setup script for Kasir Offline.
; Build first:  flutter build windows --release
; Then compile this file with Inno Setup (ISCC installer\kasir_offline.iss).
; The installer lands in installer\output\KasirOffline-Setup.exe.
;
; User data (the SQLite database) lives in the user's Documents folder, not in
; the install folder, and there is no [UninstallDelete] entry for it, so
; uninstalling or upgrading never removes sales data.

#define AppName "Kasir Offline"
#define AppExe "kasir_offline.exe"
#define AppVersion "1.0.0"
#define ReleaseDir "..\build\windows\x64\runner\Release"

[Setup]
AppId={{B6E3F0A2-5C47-4D1E-9A8B-2F7C61D0E4A9}
AppName={#AppName}
AppVersion={#AppVersion}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
OutputDir=output
OutputBaseFilename=KasirOffline-Setup
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
UninstallDisplayIcon={app}\{#AppExe}
WizardStyle=modern

[Languages]
Name: "indonesian"; MessagesFile: "compiler:Languages\Indonesian.isl"

[Tasks]
Name: "desktopicon"; Description: "Buat pintasan di Desktop"; GroupDescription: "Pintasan:"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion
; App-local Visual C++ runtime so a clean Windows without the redistributable
; still starts the app. Skipped silently if the build machine lacks them.
Source: "C:\Windows\System32\msvcp140.dll"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "C:\Windows\System32\vcruntime140.dll"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "C:\Windows\System32\vcruntime140_1.dll"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "Jalankan {#AppName}"; Flags: nowait postinstall skipifsilent
