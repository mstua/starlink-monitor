; Інсталятор Starlink Monitor для Windows (Inno Setup 6)
; Встановлює без прав адміністратора — у теку користувача.

#define AppName "Starlink Monitor"
#ifndef AppVersion
  #define AppVersion "1.1.0"
#endif

[Setup]
AppId={{6F1C2A4E-7B3D-4E59-9C1A-5A7E3B2D8F10}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=mstua
AppPublisherURL=https://github.com/mstua/starlink-monitor
DefaultDirName={localappdata}\Programs\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=.
OutputBaseFilename=Starlink-Monitor-Windows-Setup
SetupIconFile=assets\icon.ico
UninstallDisplayIcon={app}\{#AppName}.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
VersionInfoVersion={#AppVersion}
VersionInfoDescription=Інсталятор {#AppName}
VersionInfoProductName={#AppName}
VersionInfoProductVersion={#AppVersion}
VersionInfoProductTextVersion={#AppVersion}
VersionInfoCompany=mstua

[Languages]
Name: "uk"; MessagesFile: "compiler:Languages\Ukrainian.isl"

[Tasks]
Name: "desktopicon"; Description: "Ярлик на робочому столі"; GroupDescription: "Додатково:"
Name: "autostart"; Description: "Запускати разом з Windows"; GroupDescription: "Додатково:"

[Files]
Source: "dist\{#AppName}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppName}.exe"
Name: "{group}\Видалити {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppName}.exe"; Tasks: desktopicon
Name: "{userstartup}\{#AppName}"; Filename: "{app}\{#AppName}.exe"; Tasks: autostart

[Run]
Filename: "{app}\{#AppName}.exe"; Description: "Запустити {#AppName}"; Flags: nowait postinstall skipifsilent
