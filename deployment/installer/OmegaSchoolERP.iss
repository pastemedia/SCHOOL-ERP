; Omega School ERP — Single Offline-Capable Windows Installer (Inno Setup 6)
; License: Apache-2.0
; Build on Windows:
;   ISCC.exe deployment\installer\OmegaSchoolERP.iss
#define MyAppName "Omega School ERP"
#define MyAppVersion "1.11.0"
#define MyAppPublisher "Omega"
#define MyAppExeName "omega_school_app.exe"

[Setup]
AppId={{8F9E2B6C-5D4A-4C1B-9A77-2E1A00C0DE01}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\Omega\SchoolERP
DefaultGroupName={#MyAppName}
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=Output
OutputBaseFilename=OmegaSchoolERP_Setup
Compression=lzma2/normal
SolidCompression=yes
WizardStyle=modern
DisableProgramGroupPage=yes
UninstallDisplayName={#MyAppName}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Types]
Name: "server"; Description: "Set up this PC as school server (recommended for main office PC)"
Name: "client"; Description: "Connect to existing school (client-only, no database installed)"

[Components]
Name: "client"; Description: "Omega School ERP Desktop Client"; Types: server client; Flags: fixed
Name: "server"; Description: "Authoritative School Server, Dedicated PostgreSQL & Local Manager"; Types: server

[Files]
Source: "staged\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "staged\THIRD_PARTY_NOTICES.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "staged\client\*"; DestDir: "{app}\client"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: client
Source: "staged\api\*"; DestDir: "{app}\api"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: server
Source: "staged\worker\*"; DestDir: "{app}\worker"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: server
Source: "scripts\Connect-SchoolTunnel.ps1"; DestDir: "{app}\helper"; Flags: ignoreversion; Components: server
Source: "staged\helper\*"; DestDir: "{app}\helper"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: server
Source: "staged\manager\*"; DestDir: "{app}\manager"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: server
Source: "staged\updater\*"; DestDir: "{app}\updater"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: server
Source: "staged\recovery\*"; DestDir: "{app}\recovery"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: server
Source: "staged\report_templates\*"; DestDir: "{app}\report_templates"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: server
Source: "staged\pgsql\*"; DestDir: "{app}\pgsql"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: server
Source: "staged\chromium\*"; DestDir: "{app}\chromium"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: server

[Dirs]
Name: "{commonappdata}\Omega\SchoolERP\config"; Components: server
Name: "{commonappdata}\Omega\SchoolERP\db"; Components: server; Flags: uninsneveruninstall
Name: "{commonappdata}\Omega\SchoolERP\files"; Components: server; Flags: uninsneveruninstall
Name: "{commonappdata}\Omega\SchoolERP\logs"; Components: server
Name: "{commonappdata}\Omega\SchoolERP\staging"; Components: server

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\client\{#MyAppExeName}"
Name: "{autoprograms}\Omega Server Manager"; Filename: "{app}\manager\OmegaSchool.ServerManager.exe"; Components: server
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\client\{#MyAppExeName}"

Name: "{autoprograms}\Omega School Setup Token"; Filename: "{app}\helper\OmegaSchool.InstallerHelper.exe"; Parameters: "show-token --data-root ""{commonappdata}\Omega\SchoolERP"" --install-root ""{app}"""; Components: server

[Run]
Filename: "{app}\client\{#MyAppExeName}"; Description: "Launch {#MyAppName}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{app}\helper\OmegaSchool.InstallerHelper.exe"; Parameters: "remove-host --install-root ""{app}"" --data-root ""{commonappdata}\Omega\SchoolERP"""; Flags: runhidden waituntilterminated skipifdoesntexist

[UninstallDelete]
Type: files; Name: "{app}\client\school-server.pin"

[Code]
function RunHostHelper(Command: String): Boolean;
var
  ExitCode: Integer;
begin
  Result := Exec(ExpandConstant('{app}\helper\OmegaSchool.InstallerHelper.exe'),
    Command + ExpandConstant(' --install-root "{app}" --data-root "{commonappdata}\Omega\SchoolERP"'),
    '', SW_HIDE, ewWaitUntilTerminated, ExitCode) and (ExitCode = 0);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if WizardIsComponentSelected('server') and FileExists(ExpandConstant('{app}\helper\OmegaSchool.InstallerHelper.exe')) then
    if not RunHostHelper('stop-host') then
      Result := 'Could not safely stop the existing school services. Check the installation path.';
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if (CurStep = ssPostInstall) and WizardIsComponentSelected('server') then
    if not RunHostHelper('install-host') then
      RaiseException('School server startup failed. Check PostgreSQL, ports 54800 and 54832 and the Windows service logs. Existing school data was preserved.');
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
  begin
    MsgBox('Omega School ERP binaries were removed. Your encrypted school database and files under ProgramData\Omega\SchoolERP have been preserved safely.', mbInformation, MB_OK);
  end;
end;
