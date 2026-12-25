
unit LauncherPlatform;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, Process;

const
  ReleaseTag = 'v3.4.0';
  {$IFDEF WINDOWS}
  PlatformName = 'windows';
  ServerExt = '.exe';
  Digest = '238460a0a28606392231c7bde8aa628a41e2402fd7d058cad364d2f335378965';
  {$ELSE}
  ServerExt = '';
  {$IFDEF DARWIN}
  PlatformName = 'macos';
  Digest = 'fd9851f75858c8e1636ca9d449e2ea7a0d33c6469d7ca73f2fea24f8567d8cb5';
  {$ELSE}
  {$IFNDEF LINUX}{$ERROR Unsupported platform}{$ENDIF}
  PlatformName = 'linux';
  Digest = 'f2eac2eb1a0929f2fb3858a67b31b8d56c3309e8b2ce916f02817a2dc869a09a';
  {$ENDIF}
  {$ENDIF}
  DownloadURL = 'https://github.com/DarkflameUniverse/DarkflameServer/releases/download/'
    + ReleaseTag + '/darkflame-universe-' + PlatformName + '.zip';

function ToolPath(const Name: string): string;
function Launch(const Folder, ProgramName: string; const Args: array of string;
  Capture: Boolean = True; Server: Boolean = False): TProcess;
procedure RequestStop(P: TProcess);
function AuthPortBusy: Boolean;
function SQLiteLibrary: string;
function GameDataFolder: string;
function LeftoverServers(const Folder: string): Boolean;
procedure CloseServers(const Folder: string; Grace: Integer);

implementation

uses Sockets, FileUtil, {$IFDEF WINDOWS}Windows, JwaTlHelp32{$ELSE}BaseUnix{$ENDIF};

function ToolPath(const Name: string): string;
begin
  {$IFDEF WINDOWS}
  Result := SysUtils.GetEnvironmentVariable('SystemRoot') + '\System32\' + Name + '.exe';
  {$ELSE}
  if ExtractFilePath(Name) <> '' then Result := ExpandFileName(Name)
  else Result := FindDefaultExecutablePath(Name);
  {$ENDIF}
  if not FileExists(Result) then
    raise Exception.CreateFmt('Could not find %s. Install it or check its path.', [Name]);
end;

function Launch(const Folder, ProgramName: string; const Args: array of string;
  Capture, Server: Boolean): TProcess;
var
  Arg: string;
begin
  Result := TProcess.Create(nil);
  try
    Result.CurrentDirectory := Folder;
    Result.Executable := ProgramName;
    for Arg in Args do Result.Parameters.Add(Arg);
    if Capture then Result.Options := [poUsePipes, poStderrToOutPut];
    {$IFDEF WINDOWS}
    if Server then
    begin
      Result.Options := Result.Options + [poNewConsole];
      SetConsoleCtrlHandler(nil, False);
    end;
    if Capture or Server then Result.ShowWindow := swoHide;
    {$ENDIF}
    Result.Execute;
  except
    Result.Free;
    raise;
  end;
end;

{$IFDEF WINDOWS}
function JoinConsole(Pid: DWORD): BOOL; stdcall; external 'kernel32.dll' name 'AttachConsole';
function QueryFullProcessImageNameW(Process: HANDLE; Flags: DWORD; Name: PWideChar;
  var Size: DWORD): BOOL; stdcall; external 'kernel32.dll';

procedure InterruptConsole(Pid: DWORD);
begin
  if not JoinConsole(Pid) then RaiseLastOSError;
  try
    if not SetConsoleCtrlHandler(nil, True) then RaiseLastOSError;
    if not GenerateConsoleCtrlEvent(CTRL_C_EVENT, 0) then RaiseLastOSError;
    Sleep(100);
  finally
    FreeConsole;
  end;
end;
{$ENDIF}

procedure RequestStop(P: TProcess);
begin
  if not P.Running then Exit;
  {$IFDEF WINDOWS}
  InterruptConsole(P.ProcessID);
  {$ELSE}
  {$IFDEF LINUX}
  P.Input.WriteByte(3);
  {$ELSE}
  if fpKill(P.ProcessID, SIGINT) <> 0 then RaiseLastOSError;
  {$ENDIF}
  {$ENDIF}
end;

function AuthPortBusy: Boolean;
var
  S: TSocket;
  Addr: TInetSockAddr;
begin
  S := fpSocket(AF_INET, SOCK_DGRAM, 0);
  if S = TSocket(-1) then raise Exception.Create('Cannot open a local UDP socket.');
  try
    FillChar(Addr, SizeOf(Addr), 0);
    Addr.sin_family := AF_INET;
    Addr.sin_port := htons(1001);
    Result := fpBind(S, @Addr, SizeOf(Addr)) <> 0;
  finally
    CloseSocket(S);
  end;
end;

function SQLiteLibrary: string;
begin
  {$IFDEF WINDOWS}
  Result := SysUtils.GetEnvironmentVariable('SystemRoot') + '\System32\winsqlite3.dll';
  {$ELSE}
  {$IFDEF DARWIN}Result := 'libsqlite3.dylib';{$ELSE}Result := 'libsqlite3.so.0';{$ENDIF}
  {$ENDIF}
end;

function GameDataFolder: string;
{$IFNDEF WINDOWS}
var
  Prefix: string;
{$ENDIF}
begin
  {$IFDEF WINDOWS}
  Result := SysUtils.GetEnvironmentVariable('LOCALAPPDATA');
  {$ELSE}
  Prefix := SysUtils.GetEnvironmentVariable('WINEPREFIX');
  if Prefix = '' then Prefix := GetUserDir + '.wine';
  Result := IncludeTrailingPathDelimiter(Prefix) + 'drive_c/users/' +
    SysUtils.GetEnvironmentVariable('USER') + '/AppData/Local';
  {$ENDIF}
  Result := IncludeTrailingPathDelimiter(Result) + 'LEGO Software' + PathDelim +
    'LEGO Universe' + PathDelim;
end;

{$IFDEF WINDOWS}
type
  TServerProcess = record
    Pid: DWORD;
    Master: Boolean;
  end;
  TServerProcesses = array of TServerProcess;

function FindServers(const Folder: string): TServerProcesses;
const
  Names: array[0..3] of string = ('masterserver.exe', 'authserver.exe', 'chatserver.exe', 'worldserver.exe');
var
  Snapshot, Process: HANDLE;
  Entry: TProcessEntry32W;
  Buffer: array[0..32767] of WideChar;
  Size: DWORD;
  Name, Path: string;
  I: Integer;
begin
  Result := nil;
  Snapshot := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if Snapshot = INVALID_HANDLE_VALUE then Exit;
  try
    Entry := Default(TProcessEntry32W);
    Entry.dwSize := SizeOf(Entry);
    if not Process32FirstW(Snapshot, Entry) then Exit;
    repeat
      Name := LowerCase(UTF8Encode(UnicodeString(PWideChar(@Entry.szExeFile[0]))));
      for I := 0 to High(Names) do
      begin
        if Name <> Names[I] then Continue;
        Process := OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, Entry.th32ProcessID);
        if Process = 0 then Continue;
        Size := Length(Buffer);
        if QueryFullProcessImageNameW(Process, 0, @Buffer[0], Size) then
        begin
          Path := UTF8Encode(UnicodeString(PWideChar(@Buffer[0])));
          if SameFileName(ExtractFilePath(Path), IncludeTrailingPathDelimiter(Folder)) then
          begin
            SetLength(Result, Length(Result) + 1);
            Result[High(Result)].Pid := Entry.th32ProcessID;
            Result[High(Result)].Master := I = 0;
          end;
        end;
        CloseHandle(Process);
      end;
    until not Process32NextW(Snapshot, Entry);
  finally
    CloseHandle(Snapshot);
  end;
end;
{$ENDIF}

function LeftoverServers(const Folder: string): Boolean;
begin
  {$IFDEF WINDOWS}
  Result := Length(FindServers(Folder)) > 0;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

procedure CloseServers(const Folder: string; Grace: Integer);
{$IFDEF WINDOWS}
var
  Pass: Integer;
  Item: TServerProcess;
  Process: HANDLE;
  Deadline: QWord;
{$ENDIF}
begin
  {$IFDEF WINDOWS}
  if Grace > 0 then
  begin
    for Item in FindServers(Folder) do
      if Item.Master then
      try
        InterruptConsole(Item.Pid);
      except
      end;
    Deadline := GetTickCount64 + QWord(Grace);
    while LeftoverServers(Folder) and (GetTickCount64 < Deadline) do Sleep(200);
  end;
  for Pass := 0 to 1 do
    for Item in FindServers(Folder) do
    begin
      if (Pass = 0) and not Item.Master then Continue;
      Process := OpenProcess(PROCESS_TERMINATE or SYNCHRONIZE, False, Item.Pid);
      if Process = 0 then Continue;
      TerminateProcess(Process, 1);
      WaitForSingleObject(Process, 3000);
      CloseHandle(Process);
    end;
  if LeftoverServers(Folder) then raise Exception.Create('Some server programs could not be closed.');
  {$ENDIF}
end;

end.
