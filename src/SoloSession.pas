
unit SoloSession;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, Process, LocalWorld;

type
  TPhase = (Idle, Downloading, Checking, Extracting, Permissions, Starting,
    Registering, Playing, Online, Stopping);
  TAskPlayer = function(var UserName: string; out Password: string; out Level: Integer): Boolean of object;
  TNotifyStatus = procedure(const MessageText: string) of object;

  TSoloSession = class
  private
    FWorld: TWorld;
    FJob, FMaster, FClient: TProcess;
    FPhase: TPhase;
    FStage, FOutput, FPassword, FEditName: string;
    FLevel, FStep: Integer;
    FStarted, FBound: QWord;
    FConfigured, FAddPlayer, FDuplicate, FRegistered, FCancelled, FQuickExit: Boolean;
    procedure Change(NewPhase: TPhase; const MessageText: string);
    procedure InstallNext;
    procedure StartServer;
    procedure StartGame;
    procedure ReadOutput(P: TProcess);
    procedure HandlePrompts;
    procedure Send(const Value: string);
    procedure Finish;
    procedure TickServer;
  public
    OnPlayer: TAskPlayer;
    OnStatus, OnEvent: TNotifyStatus;
    constructor Create(World: TWorld);
    destructor Destroy; override;
    procedure BeginPlay(AddPlayer: Boolean = False; const EditName: string = '');
    procedure Tick;
    procedure Stop;
    procedure Recover;
    procedure ForceStop;
    function Stalled: Boolean;
    property QuickExit: Boolean read FQuickExit;
    property Phase: TPhase read FPhase;
  end;

implementation

uses LauncherPlatform, PlayerStore, FileUtil;

constructor TSoloSession.Create(World: TWorld);
begin
  inherited Create;
  FWorld := World;
end;

destructor TSoloSession.Destroy;
begin
  FClient.Free;
  FMaster.Free;
  FJob.Free;
  inherited Destroy;
end;

procedure TSoloSession.Change(NewPhase: TPhase; const MessageText: string);
begin
  FPhase := NewPhase;
  FStarted := GetTickCount64;
  FOutput := '';
  OnStatus(MessageText);
end;

procedure TSoloSession.BeginPlay(AddPlayer: Boolean; const EditName: string);
var
  ID: TGUID;
begin
  if FPhase = Online then
  begin
    StartGame;
    Exit;
  end;
  if FPhase <> Idle then Exit;
  FAddPlayer := AddPlayer;
  FEditName := EditName;
  FQuickExit := False;
  FCancelled := False;
  FDuplicate := False;
  FRegistered := False;
  {$IFDEF UNIX}
  if not AddPlayer then ToolPath(FWorld.Wine);
  {$ENDIF}
  if AuthPortBusy then raise Exception.Create('UDP port 1001 is unavailable. Close any running server first.');
  if DirectoryExists(FWorld.Server) then
  begin
    try
      if not AddPlayer then FWorld.AutomaticBackup;
    except
      on E: Exception do OnEvent('Automatic backup failed: ' + E.Message);
    end;
    StartServer;
    Exit;
  end;
  CreateGUID(ID);
  FStage := FWorld.Root + '.solo-' + GUIDToString(ID) + PathDelim;
  if not CreateDir(ExcludeTrailingPathDelimiter(FStage)) then
    raise Exception.Create('Choose a writable game folder outside protected system directories.');
  Change(Downloading, 'Downloading Darkflame ' + ReleaseTag + ' for ' + PlatformName);
  FJob := Launch(FStage, ToolPath('curl'), ['-q', '--fail', '--location', '--silent',
    '--show-error', '--proto', '=https', '--retry', '2', '--connect-timeout', '20',
    '--max-time', '600', '--output', 'release.zip', DownloadURL]);
end;

procedure TSoloSession.InstallNext;
var
  Code: Integer;
  Hash: string;
begin
  Code := FJob.ExitStatus;
  FreeAndNil(FJob);
  if FCancelled then
  begin
    Finish;
    Exit;
  end;
  if Code <> 0 then raise Exception.CreateFmt('Setup failed (%d). %s', [Code, Trim(FOutput)]);
  case FPhase of
    Downloading:
      begin
        Change(Checking, 'Verifying the server download');
        {$IFDEF WINDOWS}
        FJob := Launch(FStage, ToolPath('certutil'), ['-hashfile', 'release.zip', 'SHA256']);
        {$ELSE}
        {$IFDEF DARWIN}
        FJob := Launch(FStage, ToolPath('shasum'), ['-a', '256', 'release.zip']);
        {$ELSE}
        FJob := Launch(FStage, ToolPath('sha256sum'), ['release.zip']);
        {$ENDIF}
        {$ENDIF}
      end;
    Checking:
      begin
        Hash := StringReplace(LowerCase(FOutput), ' ', '', [rfReplaceAll]);
        if Pos(Digest, Hash) = 0 then
          raise Exception.Create('Download checksum mismatch. Press Play to download again.');
        Change(Extracting, 'Installing the verified server');
        {$IFDEF WINDOWS}
        FJob := Launch(FStage, ToolPath('tar'), ['-xf', 'release.zip']);
        {$ELSE}
        FJob := Launch(FStage, ToolPath('unzip'), ['-q', 'release.zip']);
        {$ENDIF}
      end;
    Extracting:
      begin
        if not DeleteFile(FStage + 'release.zip') then RaiseLastOSError;
        FWorld.PublishServer(FStage);
        {$IFDEF UNIX}
        Change(Permissions, 'Preparing native server programs');
        FJob := Launch(FWorld.Server, ToolPath('chmod'),
          ['u+x', 'MasterServer', 'WorldServer', 'AuthServer', 'ChatServer']);
        {$ELSE}
        StartServer;
        {$ENDIF}
      end;
    Permissions: StartServer;
  end;
end;

procedure TSoloSession.StartServer;
var
  ProgramName: string;
  Args: array of string;
begin
  if FStage <> '' then
  begin
    if DirectoryExists(FStage) then DeleteDirectory(FStage, False, False);
    FStage := '';
  end;
  FWorld.Configure;
  FConfigured := True;
  FStep := 0;
  FBound := 0;
  Change(Starting, 'Starting server');
  Args := nil;
  ProgramName := FWorld.Server + 'MasterServer' + ServerExt;
  {$IFDEF LINUX}
  SetLength(Args, 4);
  Args[0] := '-qef';
  Args[1] := '-c';
  Args[2] := 'exec ./MasterServer';
  if FAddPlayer then Args[2] := Args[2] + ' --account';
  Args[3] := '/dev/null';
  ProgramName := ToolPath('script');
  {$ELSE}
  if FAddPlayer then
  begin
    SetLength(Args, Length(Args) + 1);
    Args[High(Args)] := '--account';
  end;
  {$ENDIF}
  FMaster := Launch(FWorld.Server, ProgramName, Args, True, True);
end;

procedure TSoloSession.StartGame;
var
  Game: string;
begin
  Game := FWorld.Root + 'legouniverse.exe';
  FQuickExit := False;
  try
    RememberPlayer(FWorld.GameSettings, FWorld.Player);
  except
    on E: Exception do OnEvent('Could not fill in the player name: ' + E.Message);
  end;
  {$IFDEF WINDOWS}
  FClient := Launch(FWorld.Root, Game, [], False);
  {$ELSE}
  FClient := Launch(FWorld.Root, ToolPath(FWorld.Wine), [Game], False);
  {$ENDIF}
  Change(Playing, 'Playing as ' + FWorld.Player);
end;

procedure TSoloSession.ReadOutput(P: TProcess);
var
  Buf: array[0..4095] of Char;
  N, Count: Integer;
  Part: string;
begin
  for Count := 1 to 32 do
  begin
    N := P.Output.NumBytesAvailable;
    if N <= 0 then Break;
    if N > SizeOf(Buf) then N := SizeOf(Buf);
    N := P.Output.Read(Buf, N);
    if N <= 0 then Break;
    SetString(Part, Buf, N);
    FOutput := FOutput + Part;
    if Length(FOutput) > 32768 then Delete(FOutput, 1, Length(FOutput) - 32768);
  end;
end;

procedure TSoloSession.Send(const Value: string);
var
  Line: string;
begin
  Line := Value + LineEnding;
  FMaster.Input.WriteBuffer(Line[1], Length(Line));
end;

procedure TSoloSession.HandlePrompts;
var
  UserName: string;
begin
  if (FStep = 0) and (Pos('Enter a username:', FOutput) > 0) then
  begin
    if FEditName = '' then Change(Registering, 'Creating a local player')
    else Change(Registering, 'Changing the password of ' + FEditName);
    UserName := FEditName;
    if not OnPlayer(UserName, FPassword, FLevel) then
    begin
      FCancelled := True;
      Stop;
      Exit;
    end;
    FStarted := GetTickCount64;
    FStep := 1;
    Send(UserName);
  end;
  if FStep = 1 then
  begin
    if (FEditName <> '') and (Pos('change the password', FOutput) > 0) then
    begin
      Send('y');
      FStep := 4;
    end
    else if Pos('change the password', FOutput) > 0 then
    begin
      FDuplicate := True;
      FPassword := '';
      Send('n');
      Send('n');
      FStep := 3;
    end
    else if Pos('Enter a password:', FOutput) > 0 then
    begin
      Send(FPassword);
      FPassword := '';
      FStep := 2;
    end;
  end;
  if (FStep = 4) and (Pos('Enter a password:', FOutput) > 0) then
  begin
    Send(FPassword);
    FPassword := '';
    FStep := 5;
  end;
  if (FStep = 5) and (Pos('Update admin privileges', FOutput) > 0) then
  begin
    Send('n');
    FStep := 3;
  end;
  if (FStep = 2) and (Pos('What level of privilege', FOutput) > 0) then
  begin
    Send(IntToStr(FLevel));
    FStep := 3;
  end;
end;

procedure TSoloSession.TickServer;
var
  Code: Integer;
begin
  ReadOutput(FMaster);
  if not FMaster.Running then
  begin
    ReadOutput(FMaster);
    Code := FMaster.ExitStatus;
    FreeAndNil(FMaster);
    if FPhase = Stopping then
    begin
      Finish;
      Exit;
    end;
    if FDuplicate then raise Exception.Create('That player already exists. Choose a different name.');
    if (FPhase = Registering) and (FStep = 3) and
      ((Pos('Account created successfully!', FOutput) > 0) or
      ((FEditName <> '') and (Pos('password updated successfully', FOutput) > 0))) then
      FRegistered := True;
    if FRegistered then
    begin
      FRegistered := False;
      if FAddPlayer then Finish else StartServer;
      Exit;
    end;
    raise Exception.CreateFmt('MasterServer exited (%d). Check the server logs in DarkflameSolo.', [Code]);
  end;
  if not (FPhase in [Starting, Registering]) then Exit;
  HandlePrompts;
  if FPhase = Starting then
  begin
    if AuthPortBusy then
    begin
      if FBound = 0 then FBound := GetTickCount64;
      if GetTickCount64 - FBound >= 2500 then StartGame;
    end
    else FBound := 0;
  end;
  if (FPhase in [Starting, Registering]) and (GetTickCount64 - FStarted > 180000) then
    raise Exception.Create('Startup timed out. Check server logs, client resources and system permissions.');
end;

procedure TSoloSession.Tick;
begin
  if Assigned(FJob) then
  begin
    ReadOutput(FJob);
    if not FJob.Running then
    begin
      ReadOutput(FJob);
      InstallNext;
    end;
    Exit;
  end;
  if Assigned(FMaster) then TickServer;
  if Assigned(FClient) and not FClient.Running then
  begin
    FreeAndNil(FClient);
    FQuickExit := GetTickCount64 - FStarted < 15000;
    if not Assigned(FMaster) then Finish
    else if FWorld.AutoStop then Stop
    else Change(Online, 'Server running');
  end;
end;

procedure TSoloSession.Stop;
begin
  if Assigned(FJob) then
  begin
    FCancelled := True;
    if FJob.Running then FJob.Terminate(1);
  end
  else if Assigned(FMaster) and not Assigned(FClient) then
  begin
    Change(Stopping, 'Stopping server');
    if FCancelled and (FStep = 0) then
      FMaster.Terminate(1)
    else RequestStop(FMaster);
  end;
end;

function TSoloSession.Stalled: Boolean;
begin
  Result := (FPhase = Stopping) and Assigned(FMaster) and (GetTickCount64 - FStarted > 60000);
end;

procedure TSoloSession.ForceStop;
begin
  if not Stalled then Exit;
  CloseServers(FWorld.Server, 0);
  if FMaster.Running then FMaster.Terminate(1);
end;

procedure TSoloSession.Finish;
begin
  FPassword := '';
  if FStage <> '' then DeleteDirectory(FStage, False, False);
  FStage := '';
  Change(Idle, 'Ready to play');
  if FConfigured then
  begin
    FConfigured := False;
    FWorld.RestoreBoot;
  end;
end;

procedure TSoloSession.Recover;
begin
  if Assigned(FClient) then Change(Playing, 'Close the game to finish')
  else if Assigned(FMaster) then Stop
  else if Assigned(FJob) then Stop
  else Finish;
end;

end.
