; RE4 Access installer (Inno Setup 6). Built by scripts\package.ps1, which
; passes AppVersion, StageDir (the files in game-folder layout) and OutDir.
; Installs into the game folder; REFramework's dinput8.dll only when the
; folder has none, and it is kept on uninstall (other mods may use it).

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef StageDir
  #define StageDir "..\dist\stage"
#endif
#ifndef OutDir
  #define OutDir "..\dist"
#endif

[Setup]
AppId={{6F0B7A52-3C1E-4D8B-9E7A-2B5D4C1A9E30}
AppName=RE4 Access
AppVersion={#AppVersion}
AppVerName=RE4 Access {#AppVersion}
AppPublisher=RE4 Access contributors
AppPublisherURL=https://github.com/gvendony/resident-evil-4-remake-access
AppSupportURL=https://github.com/gvendony/resident-evil-4-remake-access/issues
DefaultDirName={code:GameDir}
AppendDefaultDirName=no
DirExistsWarning=no
DisableProgramGroupPage=yes
DisableWelcomePage=no
UsePreviousAppDir=yes
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=commandline
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutDir}
OutputBaseFilename=RE4Access-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
LicenseFile={#StageDir}\RE4Access\LICENSE.txt
UninstallDisplayName=RE4 Access {#AppVersion}
UninstallFilesDir={app}\RE4Access\uninstall

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "hu"; MessagesFile: "compiler:Languages\Hungarian.isl"

[CustomMessages]
en.NoGame=re4.exe was not found in this folder. Choose the Resident Evil 4 folder (the one that contains re4.exe).%n%nInstall here anyway?
hu.NoGame=Ebben a mappában nincs re4.exe. A Resident Evil 4 mappáját válaszd (amelyikben az re4.exe van).%n%nMégis ide telepítsem?
en.GameRunning=Resident Evil 4 is running. Close the game, then try again.
hu.GameRunning=A Resident Evil 4 fut. Zárd be a játékot, majd próbáld újra.
en.OpenGuide=Open the user guide
hu.OpenGuide=A használati útmutató megnyitása

[Files]
Source: "{#StageDir}\dinput8.dll"; DestDir: "{app}"; Flags: onlyifdoesntexist uninsneveruninstall
Source: "{#StageDir}\reframework\*"; DestDir: "{app}\reframework"; Flags: recursesubdirs ignoreversion
Source: "{#StageDir}\RE4Access\*"; DestDir: "{app}\RE4Access"; Flags: recursesubdirs ignoreversion

[UninstallDelete]
Type: files; Name: "{app}\reframework\data\re4access_*"
Type: filesandordirs; Name: "{app}\reframework\data\re4access_nav"
Type: filesandordirs; Name: "{app}\reframework\data\re4access_routes"
Type: filesandordirs; Name: "{app}\reframework\data\re4access_sounds"
Type: dirifempty; Name: "{app}\reframework\autorun\re4access"
Type: dirifempty; Name: "{app}\RE4Access"

[Run]
Filename: "{app}\RE4Access\USER_GUIDE.html"; Description: "{cm:OpenGuide}"; Flags: postinstall shellexec skipifsilent unchecked; Languages: en
Filename: "{app}\RE4Access\USER_GUIDE.hu.html"; Description: "{cm:OpenGuide}"; Flags: postinstall shellexec skipifsilent unchecked; Languages: hu

[Code]
const
  SteamAppKey = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Steam App 2050650';

function GameDir(Param: String): String;
var
  Dir: String;
begin
  if RegQueryStringValue(HKLM64, SteamAppKey, 'InstallLocation', Dir) and DirExists(Dir) then
    Result := Dir
  else if RegQueryStringValue(HKLM32, SteamAppKey, 'InstallLocation', Dir) and DirExists(Dir) then
    Result := Dir
  else
    Result := ExpandConstant('{commonpf32}\Steam\steamapps\common\RESIDENT EVIL 4  BIOHAZARD RE4');
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if CurPageID = wpSelectDir then
    if not FileExists(AddBackslash(WizardDirValue) + 're4.exe') then
      Result := MsgBox(CustomMessage('NoGame'), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES;
end;

function GameRunning(): Boolean;
var
  Code: Integer;
begin
  // tasklist exits 0 either way; find decides by the image name.
  Result := Exec(ExpandConstant('{cmd}'), '/C tasklist /FI "IMAGENAME eq re4.exe" /NH | find /I "re4.exe" >NUL',
    '', SW_HIDE, ewWaitUntilTerminated, Code) and (Code = 0);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if GameRunning() then Result := CustomMessage('GameRunning');
end;

function InitializeUninstall(): Boolean;
begin
  Result := True;
  if GameRunning() then
  begin
    MsgBox(CustomMessage('GameRunning'), mbError, MB_OK);
    Result := False;
  end;
end;
