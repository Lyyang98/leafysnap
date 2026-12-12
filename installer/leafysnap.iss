; ============================================================
;  leafysnap 安装器（Inno Setup 6）
;  编译：ISCC.exe /DStage=<payload> /DVersion=1.0.0 /DOutDir=<dist> leafysnap.iss
;  产物：leafysnap-<Version>-setup.exe
;
;  安装流程：
;    1. PrepareToInstall：按清单比对，先备份会被覆盖的旧配置
;    2. 复制配置树到用户目录（默认取小狼毫注册表里的目录）
;    3. 安装结束由 [Run] 单独拉起一个控制台窗口做部署
;       （部署器在安装器进程里有卡死的先例，拆开更稳）
; ============================================================

#ifndef AppName
  #define AppName "leafysnap"
#endif
#ifndef Version
  #define Version "1.0.0"
#endif
#ifndef Stage
  #error 缺少 /DStage=<打包暂存目录>
#endif
#ifndef OutDir
  #define OutDir "..\dist"
#endif

[Setup]
AppId={{9C4A7E31-2B68-4F0D-B5A7-6E3D1C8A94F2}
AppName={#AppName}
AppVersion={#Version}
AppVerName={#AppName} {#Version}
AppPublisher=Lyyang98
AppPublisherURL=https://github.com/Lyyang98/leafysnap
AppSupportURL=https://github.com/Lyyang98/leafysnap/issues
AppUpdatesURL=https://github.com/Lyyang98/leafysnap/releases
VersionInfoVersion={#Version}
DefaultDirName={code:GetDefaultDir}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
DisableDirPage=no
PrivilegesRequired=lowest
OutputDir={#OutDir}
OutputBaseFilename={#AppName}-{#Version}-setup
Compression=lzma2/max
SolidCompression=yes
LZMAUseSeparateProcess=yes
WizardStyle=modern
SetupLogging=yes
UninstallDisplayName={#AppName} 输入法配置（雾凇拼音 · 中英混输）
AllowNoIcons=yes
ShowLanguageDialog=no
CloseApplications=no
RestartApplications=no
DirExistsWarning=no

[Tasks]
Name: "installweasel"; Description: "没有安装小狼毫时自动安装（联网，可能弹一次 UAC）"; GroupDescription: "可选步骤："
Name: "grammar"; Description: "下载万象语法模型（约 366 MB，CC BY 4.0，可跳过）"; GroupDescription: "可选步骤："

[Files]
; ---- 配置树：与 %APPDATA%\Rime 同构，直接铺开 ----
Source: "{#Stage}\rime\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

; ---- 部署用的辅助文件：放 %LOCALAPPDATA%\leafysnap，不污染配置目录 ----
Source: "{#Stage}\installer\deploy.cmd";       DestDir: "{localappdata}\leafysnap"; Flags: ignoreversion
Source: "{#Stage}\installer\post-install.ps1"; DestDir: "{localappdata}\leafysnap"; Flags: ignoreversion
Source: "{#Stage}\installer\merge-local-dicts.ps1"; DestDir: "{localappdata}\leafysnap"; Flags: ignoreversion
Source: "{#Stage}\installer\merge-local-dicts.ps1"; DestDir: "{tmp}"; Flags: dontcopy
Source: "{#Stage}\installer\fetch-grammar.ps1"; DestDir: "{localappdata}\leafysnap"; Flags: ignoreversion
Source: "{#Stage}\installer\external.json"; DestDir: "{localappdata}\leafysnap\upstream"; Flags: ignoreversion
Source: "{#Stage}\installer\want-grammar.txt"; DestDir: "{tmp}"; Flags: dontcopy

; ---- 备份用的辅助文件：只在安装过程中解压到临时目录 ----
Source: "{#Stage}\installer\pre-install.ps1";   DestDir: "{tmp}"; Flags: dontcopy
Source: "{#Stage}\upstream\manifest.json";     DestDir: "{tmp}"; Flags: dontcopy

[Run]
Filename: "{localappdata}\leafysnap\deploy.cmd"; Description: "现在部署（打开控制台窗口，首次 1~3 分钟）"; Flags: postinstall nowait; StatusMsg: "正在启动部署窗口…"
Filename: "explorer.exe"; Parameters: """{app}"""; Description: "打开配置目录"; Flags: postinstall nowait skipifsilent unchecked

[Messages]
WelcomeLabel1=安装 {#AppName} 输入法配置
WelcomeLabel2=安装包会把配置和词库铺到下面这个目录（默认就是小狼毫的用户目录）。%n%n你的用户词库（.userdb）、sync、user.yaml 不会被覆盖；会被改动的旧配置在安装前会自动备份。
DirEditLabel=配置目录（小狼毫的用户目录）：
ReadyLabel1=准备就绪
ReadyLabel2a=点击「安装」开始。装完会自动打开一个窗口完成部署。
ConfirmUninstall=确定要卸载 {#AppName} 吗？%n%n只会删除本安装包装进去的配置与词库；你的用户词库（.userdb）、sync、user.yaml 会保留。
FinishedHeadingLabel=安装完成
ButtonNext=下一步(&N) >
ButtonInstall=安装(&I)
ButtonFinish=完成(&F)

[Code]
var
  BackupDir: string;
  TargetList: TStringList;

function PowerShellExe(): String;
begin
  Result := ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe');
end;

function RunPowerShell(ScriptPath, ExtraArgs: String; var ExitCode: Integer): Boolean;
var
  Params: String;
begin
  Params := '-NoProfile -ExecutionPolicy Bypass -File "' + ScriptPath + '" ' + ExtraArgs;
  Result := Exec(PowerShellExe(), Params, '', SW_HIDE, ewWaitUntilTerminated, ExitCode);
end;

{ 从日志里取 "KEY=value" 的值 }
function LogValue(LogFile, Key: String): String;
var
  Lines: TArrayOfString;
  i: Integer;
begin
  Result := '';
  if not FileExists(LogFile) then exit;
  if not LoadStringsFromFile(LogFile, Lines) then exit;
  for i := 0 to GetArrayLength(Lines) - 1 do
  begin
    if Pos(Key + '=', Lines[i]) = 1 then
      Result := Copy(Lines[i], Length(Key) + 2, MaxInt);
  end;
end;

{ 读小狼毫注册表里配置的用户目录 }
function RegisteredRimeUserDir(): String;
var
  Value: String;
begin
  Result := '';
  if RegQueryStringValue(HKCU, 'Software\Rime\Weasel', 'RimeUserDir', Value) then
    if Value <> '' then
    begin
      Result := Value;
      exit;
    end;
  if RegQueryStringValue(HKLM32, 'Software\Rime\Weasel', 'RimeUserDir', Value) then
    if Value <> '' then
    begin
      Result := Value;
      exit;
    end;
  if RegQueryStringValue(HKLM, 'Software\Rime\Weasel', 'RimeUserDir', Value) then
    if Value <> '' then
      Result := Value;
end;

{ DefaultDirName 的回调：优先用注册表里小狼毫真实的用户目录；/DIR 仍可覆盖 }
function GetDefaultDir(Param: String): String;
var
  RegDir: String;
begin
  RegDir := RegisteredRimeUserDir();
  if RegDir <> '' then
    Result := RegDir
  else
    Result := ExpandConstant('{userappdata}\Rime');
end;

{ 复制文件之前先备份（必须在旧版本被卸载之前，所以放在 PrepareToInstall）}
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  rc: Integer;
  target, logFile: String;
begin
  Result := '';
  try
    ExtractTemporaryFiles('*');
  except
    { 解压失败就跳过备份，不阻断安装 }
  end;

  target := ExpandConstant('{app}');
  logFile := ExpandConstant('{tmp}\leafysnap-pre.log');
  WizardForm.StatusLabel.Caption := '正在检查并备份现有配置…';
  WizardForm.Refresh;

  if not RunPowerShell(
       ExpandConstant('{tmp}\pre-install.ps1'),
       '-TargetDir "' + target + '" -Manifest "' + ExpandConstant('{tmp}\manifest.json') + '" -Log "' + logFile + '"',
       rc) then
  begin
    Log('pre-install.ps1 调用失败（不影响安装）');
    exit;
  end;
  if rc <> 0 then Log('备份脚本退出码 ' + IntToStr(rc) + '（继续安装）');
  BackupDir := LogValue(logFile, 'BACKUP');
  if BackupDir = '0' then BackupDir := '';
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  targetFile: String;
begin
  if CurStep = ssPostInstall then
  begin
    { 告诉 deploy.cmd：装到哪、要不要顺手装小狼毫 }
    TargetList := TStringList.Create;
    try
      TargetList.Add(ExpandConstant('{app}'));
      if WizardIsTaskSelected('installweasel') then
        TargetList.Add('1')
      else
        TargetList.Add('0');
      targetFile := ExpandConstant('{localappdata}\leafysnap\target.txt');
      TargetList.SaveToFile(targetFile);
    finally
      TargetList.Free;
    end;
    Log('已写 target.txt：' + targetFile);
  end;
end;

procedure CurPageChanged(CurPageID: Integer);
var
  text: String;
begin
  if CurPageID = wpFinished then
  begin
    text := '配置已经装好，并已自动打开一个控制台窗口完成部署。' + #13#10 +
            '首次编译词库需要 1~3 分钟，等它跑完再关窗口。' + #13#10 + #13#10 +
            '完成后按 Win+空格 切到小狼毫即可打字；' + #13#10 +
            'F4 或 Ctrl+` 打开方案选单（联想 / emoji / 简繁都在里面）。' + #13#10 + #13#10 +
            '如果那个窗口提示失败，直接在小狼毫托盘菜单点「重新部署」也一样。';
    if BackupDir <> '' then
      text := text + #13#10 + #13#10 + '旧配置已备份到：' + BackupDir;
    if WizardForm.FinishedLabel <> nil then
      WizardForm.FinishedLabel.Caption := text;
  end;
end;
