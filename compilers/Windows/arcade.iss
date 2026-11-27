[Setup]
AppId=ARCAde
AppName=ARCAde
AppVersion={#BuildVersion}
DefaultDirName={localappdata}\Programs\ARCAde
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed={#AllowedArchitecture}
ArchitecturesInstallIn64BitMode={#AllowedArchitecture}
SetupIconFile={#AppIcon}
UninstallDisplayIcon={app}\arcade.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[Files]
Source: "{#BundleDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#RuntimeDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\ARCAde"; Filename: "{app}\arcade.exe"

[Run]
Filename: "{app}\arcade.exe"; Description: "{cm:LaunchProgram,ARCAde}"; Flags: nowait postinstall skipifsilent

[CustomMessages]
english.CloseARCAde=Close ARCAde and try uninstalling again.
spanish.CloseARCAde=Cerrá ARCAde y volvé a intentar la desinstalación.
english.CleanupFailed=Some local ARCAde data could not be removed. See the uninstall log for details.
spanish.CleanupFailed=No se pudieron eliminar todos los datos locales de ARCAde. Consultá el registro de desinstalación.

[Code]
function CredDelete(TargetName: String; CredentialType, Flags: Cardinal): Boolean;
  external 'CredDeleteW@advapi32.dll stdcall uninstallonly';

function InitializeUninstall(): Boolean;
begin
  Result := FindWindowByWindowName('ARCAde') = 0;
  if not Result then
    SuppressibleMsgBox(CustomMessage('CloseARCAde'), mbError, MB_OK, IDOK);
end;

function DeleteDataDirectory(Path: String): Boolean;
begin
  Result := not DirExists(Path) or DelTree(Path, True, True, True);
  if not Result then
    Log('Could not remove ARCAde data directory: ' + Path);
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Clean, Removed: Boolean;
  ErrorCode: Integer;
  TempRoot: String;
  Entry: TFindRec;
begin
  if CurUninstallStep <> usPostUninstall then
    Exit;

  // Both paths derive from CompanyName and ProductName in Runner.rc.
  Clean := DeleteDataDirectory(ExpandConstant('{userappdata}\com.example\ARCAde'));
  Removed := DeleteDataDirectory(ExpandConstant('{localappdata}\com.example\ARCAde'));
  Clean := Clean and Removed;

  // path_provider on Windows uses GetTempPath, which prefers TMP over TEMP.
  TempRoot := GetEnv('TMP');
  if TempRoot = '' then
    TempRoot := GetEnv('TEMP');
  if TempRoot = '' then
    TempRoot := ExpandConstant('{localappdata}\Temp');
  TempRoot := AddBackslash(TempRoot);
  if FindFirst(TempRoot + 'arcade-pdf-*', Entry) then
  begin
    try
      repeat
        if (Entry.Attributes and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
        begin
          Removed := DeleteDataDirectory(TempRoot + Entry.Name);
          Clean := Clean and Removed;
        end;
      until not FindNext(Entry);
    finally
      FindClose(Entry);
    end;
  end;

  // flutter_secure_storage_windows 4.2.2 stores the AES key as a generic credential.
  if not CredDelete('key_arcade_VGhpcyBpcyB0aGUgcHJlZml4IGZv_', 1, 0) then
  begin
    ErrorCode := DLLGetLastError;
    if ErrorCode <> 1168 then // ERROR_NOT_FOUND
    begin
      Log('Could not remove the ARCAde Credential Manager entry: ' + IntToStr(ErrorCode));
      Clean := False;
    end;
  end;

  if not Clean then
    SuppressibleMsgBox(CustomMessage('CleanupFailed'), mbError, MB_OK, IDOK);
end;
