; Inno Setup 6 — HasiShot für Windows
; Aufruf: iscc windows\installer\HasiShot.iss  (nach dotnet publish nach windows\publish)
#define MyAppName "HasiShot"
#define MyAppVersion "1.12.0"
#define MyAppPublisher "Hasi Elektronic"
#define MyAppURL "https://hasi-elektronic.de"
#define MyAppExeName "HasiShot.exe"
; Muss mit Taskbar.AppUserModelId in HasiShot.App/Taskbar.cs übereinstimmen (Taskleisten-Symbol, Jump List)
#define MyAppUserModelId "HasiElektronic.HasiShot"

[Setup]
AppId={{7C1E4A52-8B3D-4F2A-9E61-HASISHOT0001}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=..\..\dist
OutputBaseFilename=HasiShot-Setup-{#MyAppVersion}
SetupIconFile=..\HasiShot.App\Assets\hasishot.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
#ifdef SIGN
; Setup und Deinstallationsprogramm signieren (ISCC /DSIGN "/Shasi=…", siehe .github/workflows/release.yml)
SignTool=hasi
SignedUninstaller=yes
#endif

[Languages]
Name: "german"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "autostart"; Description: "HasiShot beim Anmelden automatisch starten"; GroupDescription: "Weitere Aufgaben:"
Name: "desktopicon"; Description: "Symbol auf dem Desktop anlegen"; GroupDescription: "Weitere Aufgaben:"; Flags: unchecked

[Files]
Source: "..\publish\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
; Start-Menü und Desktop starten direkt eine Bereichsaufnahme; von hier heftet der Benutzer HasiShot an die Taskleiste.
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Parameters: "--region"; Comment: "Bereich aufnehmen"; AppUserModelID: "{#MyAppUserModelId}"
Name: "{group}\{#MyAppName} deinstallieren"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Parameters: "--region"; Comment: "Bereich aufnehmen"; AppUserModelID: "{#MyAppUserModelId}"; Tasks: desktopicon
; Autostart ohne Argument: nur still im Infobereich starten.
Name: "{autostartup}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; AppUserModelID: "{#MyAppUserModelId}"; Tasks: autostart

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "HasiShot jetzt starten"; Flags: nowait postinstall skipifsilent
