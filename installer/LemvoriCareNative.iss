[Setup]
AppId={{B1E6976A-106F-46F6-B1F6-16824606B229}
AppName=Lemvori Care
AppVersion=3.13.0+182050
AppPublisher=LemvoriLab
DefaultDirName={autopf}\LemvoriLab\Lemvori Care
DefaultGroupName=Lemvori Care
PrivilegesRequired=admin
OutputDir=..\out\native-installer
OutputBaseFilename=Lemvori-Care-3.13.0-build-182050-Windows-Setup
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
Compression=lzma2/max
SolidCompression=yes
SetupIconFile=..\native\linux\brand.ico
UninstallDisplayIcon={app}\Lemvori Care Reception.exe

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Types]
Name: "workplace"; Description: "Lemvori Care Reception"
Name: "adminonly"; Description: "Lemvori Care Admin"
Name: "clinicalonly"; Description: "Lemvori Care Clinical"
Name: "administration"; Description: "All workspaces"
Name: "custom"; Description: "Choose workspaces"; Flags: iscustom

[Components]
Name: "reception"; Description: "Lemvori Care Reception"; Types: workplace administration
Name: "admin"; Description: "Lemvori Care Admin"; Types: adminonly administration
Name: "clinical"; Description: "Lemvori Care Clinical"; Types: clinicalonly administration

[Files]
Source: "..\out\lemvori-care-native\*"; Excludes: "Lemvori Care Reception.exe,Lemvori Care Admin.exe,Lemvori Care Clinical.exe"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\out\lemvori-care-native\Lemvori Care Reception.exe"; DestDir: "{app}"; Flags: ignoreversion; Components: reception
Source: "..\out\lemvori-care-native\Lemvori Care Admin.exe"; DestDir: "{app}"; Flags: ignoreversion; Components: admin
Source: "..\out\lemvori-care-native\Lemvori Care Clinical.exe"; DestDir: "{app}"; Flags: ignoreversion; Components: clinical
Source: "..\out\native-prerequisites\vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall

[Icons]
Name: "{group}\Lemvori Care Reception"; Filename: "{app}\Lemvori Care Reception.exe"; Components: reception
Name: "{group}\Lemvori Care Admin"; Filename: "{app}\Lemvori Care Admin.exe"; Components: admin
Name: "{group}\Lemvori Care Clinical"; Filename: "{app}\Lemvori Care Clinical.exe"; Components: clinical

[Code]
procedure CurStepChanged(CurStep: TSetupStep);
var
  ResultCode: Integer;
begin
  if CurStep <> ssPostInstall then
    Exit;
  if not Exec(ExpandConstant('{tmp}\vc_redist.x64.exe'), '/install /quiet /norestart', '',
      SW_HIDE, ewWaitUntilTerminated, ResultCode) then
    RaiseException('Microsoft Visual C++ runtime could not be started.');
  if (ResultCode <> 0) and (ResultCode <> 1638) and (ResultCode <> 3010) then
    RaiseException(Format('Microsoft Visual C++ runtime setup failed (%d).', [ResultCode]));
end;
