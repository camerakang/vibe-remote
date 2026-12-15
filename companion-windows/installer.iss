[Setup]
AppId={{8D7B2B85-6D3D-4A9E-9A71-4B8F7C6F1E01}
AppName=Vibe Remote Companion
AppVersion=2.0.0
AppPublisher=Vibe Coding Open Hardware
DefaultDirName={autopf}\Vibe Remote
DefaultGroupName=Vibe Remote
OutputDir=dist
OutputBaseFilename=Vibe-Remote-2.0.0-win64-setup
Compression=lzma2/ultra64
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
UninstallDisplayIcon={app}\VibeRemote.exe

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加选项:"
Name: "autostart"; Description: "开机自动在系统托盘启动 Vibe Remote"; GroupDescription: "附加选项:"

[Files]
Source: "src-tauri\target\release\VibeRemote.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "src-tauri\target\release\*.dll"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\Vibe Remote Companion"; Filename: "{app}\VibeRemote.exe"
Name: "{group}\卸载 Vibe Remote Companion"; Filename: "{uninstallexe}"
Name: "{autodesktop}\Vibe Remote Companion"; Filename: "{app}\VibeRemote.exe"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "VibeRemoteCompanion"; ValueData: """{app}\VibeRemote.exe"" --background"; Flags: uninsdeletevalue; Tasks: autostart

[Run]
Filename: "{app}\VibeRemote.exe"; Description: "立即启动 Vibe Remote Companion"; Flags: nowait postinstall skipifsilent
