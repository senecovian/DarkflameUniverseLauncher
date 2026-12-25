
unit LocalWorld;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils;

type
  TWorld = class
  private
    FRoot: string;
    function ServerDir: string;
    function Database: string;
    function LocalBoot: string;
  public
    Wine: string;
    AutoStop, AlternateClient, DebugLog, AutoBackup: Boolean;
    Player: string;
    MTU: Integer;
    constructor Create;
    procedure SelectClient(const Folder: string);
    procedure Save;
    procedure Configure;
    procedure PublishServer(const Stage: string);
    function Backup(const Kind: string = ''): string;
    procedure AutomaticBackup;
    function Backups: TStringList;
    procedure RestoreSaves(const Name: string);
    function GameSettings: string;
    procedure RestoreBoot;
    property Root: string read FRoot;
    property Server: string read ServerDir;
    property SaveFile: string read Database;
  end;

implementation

uses IniFiles, FileUtil, LauncherPlatform, PlayerStore;

const
  SettingsName = 'single-player.ini';
  SaveParts: array[0..3] of string = ('', '-wal', '-shm', '-journal');
  AutoSuffix = '-auto';
  KeepAutomatic = 10;

function SettingsFile: string;
begin
  Result := GetAppConfigDir(False) + SettingsName;
end;

constructor TWorld.Create;
var
  Folder: string;
begin
  inherited Create;
  with TIniFile.Create(SettingsFile) do
  try
    Folder := ReadString('Game', 'Folder', ExtractFilePath(ParamStr(0)));
    Wine := ReadString('Game', 'Wine', 'wine');
    AutoStop := ReadBool('Game', 'AutoStop', True);
    AlternateClient := ReadBool('Game', 'AlternateClient', False);
    DebugLog := ReadBool('Game', 'Debug', False);
    AutoBackup := ReadBool('Game', 'AutoBackup', True);
    Player := ReadString('Game', 'Player', '');
    MTU := ReadInteger('Game', 'MTU', 1228);
  finally
    Free;
  end;
  if FileExists(IncludeTrailingPathDelimiter(Folder) + 'legouniverse.exe') then
    SelectClient(Folder);
end;

procedure TWorld.Save;
begin
  if not ForceDirectories(ExtractFileDir(SettingsFile)) then
    raise Exception.Create('Cannot create the preferences folder.');
  with TIniFile.Create(SettingsFile) do
  try
    WriteString('Game', 'Folder', Root);
    WriteString('Game', 'Wine', Wine);
    WriteBool('Game', 'AutoStop', AutoStop);
    WriteBool('Game', 'AlternateClient', AlternateClient);
    WriteBool('Game', 'Debug', DebugLog);
    WriteBool('Game', 'AutoBackup', AutoBackup);
    WriteString('Game', 'Player', Player);
    WriteInteger('Game', 'MTU', MTU);
  finally
    Free;
  end;
end;

procedure TWorld.SelectClient(const Folder: string);
var
  Path: string;
begin
  Path := IncludeTrailingPathDelimiter(ExpandFileName(Folder));
  if not FileExists(Path + 'legouniverse.exe') then
    Path := Path + 'client' + PathDelim;
  if not FileExists(Path + 'legouniverse.exe') or not DirectoryExists(Path + 'res') then
    raise Exception.Create('Choose the folder containing legouniverse.exe and the res folder.');
  FRoot := Path;
end;

function TWorld.ServerDir: string;
begin
  Result := Root + 'DarkflameSolo' + PathDelim;
end;

function TWorld.Database: string;
begin
  Result := Server + 'resServer' + PathDelim + 'dlu.sqlite';
end;

procedure TWorld.PublishServer(const Stage: string);
const
  Names: array[0..3] of string = ('MasterServer', 'WorldServer', 'ChatServer', 'AuthServer');
var
  Path, Name: string;
  Items: TStrings;
begin
  Items := FindAllFiles(Stage, 'MasterServer' + ServerExt, True);
  try
    if Items.Count <> 1 then raise Exception.Create('Unexpected server archive layout.');
    Path := ExtractFilePath(Items[0]);
    for Name in Names do
      if not FileExists(Path + Name + ServerExt) then
        raise Exception.Create('Archive missing ' + Name);
    if not FileExists(Path + 'sharedconfig.ini') then
      raise Exception.Create('Archive missing sharedconfig.ini.');
    if DirectoryExists(Server) or not RenameFile(ExcludeTrailingPathDelimiter(Path),
      ExcludeTrailingPathDelimiter(Server)) then
      raise Exception.Create('Cannot install DarkflameSolo. Check folder permissions and existing files.');
  finally
    Items.Free;
  end;
end;

function ReadText(const FileName: string): string;
begin
  with TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite) do
  try
    SetLength(Result, Size);
    if Result <> '' then ReadBuffer(Result[1], Length(Result));
  finally
    Free;
  end;
end;

procedure WriteText(const FileName, Text: string);
begin
  with TFileStream.Create(FileName, fmCreate) do
  try
    if Text <> '' then WriteBuffer(Text[1], Length(Text));
  finally
    Free;
  end;
end;

function TWorld.LocalBoot: string;
var
  Text: string;
  procedure SetOption(const Key, Value: string);
  var
    First, Last: Integer;
  begin
    First := Pos(',' + Key + '=', StringReplace(',' + Text, #10, ',', [rfReplaceAll]));
    if First = 0 then
    begin
      Text := Key + '=' + Value + ',' + Text;
      Exit;
    end;
    Last := First;
    while (Last <= Length(Text)) and not (Text[Last] in [',', #13, #10]) do Inc(Last);
    Text := Copy(Text, 1, First - 1) + Key + '=' + Value + Copy(Text, Last, MaxInt);
  end;
begin
  Text := ReadText(Root + 'boot.cfg.solo-backup');
  SetOption('AUTHSERVERIP', '0:localhost');
  SetOption('UGCUSE3DSERVICES', '7:0');
  Result := Text;
end;

procedure TWorld.Configure;
var
  Config, Boot: string;
  Lines: TStringList;
  procedure SetOption(const Key, Value: string);
  var
    I: Integer;
  begin
    I := Lines.IndexOfName(Key);
    if I < 0 then Lines.Add(Key + '=' + Value)
    else Lines[I] := Key + '=' + Value;
  end;
begin
  Config := Server + 'sharedconfig.ini';
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(Config);
    if not SameText(Lines.Values['database_type'], 'sqlite') or
       (Lines.Values['sqlite_database_path'] <> 'resServer/dlu.sqlite') then
      raise Exception.Create('This launcher requires the default SQLite database in DarkflameSolo.');
    SetOption('client_location', '..');
    SetOption('external_ip', 'localhost');
    SetOption('skip_account_creation', '0');
    SetOption('maximum_mtu_size', IntToStr(MTU));
    SetOption('client_net_version', IntToStr(171022 + Ord(AlternateClient)));
    SetOption('log_debug_statements', IntToStr(Ord(DebugLog)));
    Lines.SaveToFile(Config + '.new');
    if FileExists(Config + '.prev') and not DeleteFile(Config + '.prev') then
      raise Exception.Create('Cannot rotate the previous configuration.');
    if not RenameFile(Config, Config + '.prev') then RaiseLastOSError;
    if not RenameFile(Config + '.new', Config) then
    begin
      RenameFile(Config + '.prev', Config);
      raise Exception.Create('Could not save sharedconfig.ini.');
    end;
  finally
    Lines.Free;
  end;
  RestoreBoot;
  Boot := Root + 'boot.cfg';
  if FileExists(Boot) then
  begin
    if not RenameFile(Boot, Boot + '.solo-backup') then
      raise Exception.Create('Cannot park boot.cfg. Check folder permissions.');
    WriteText(Boot, LocalBoot);
  end;
end;

procedure TWorld.RestoreBoot;
var
  Boot: string;
begin
  Boot := Root + 'boot.cfg';
  if not FileExists(Boot + '.solo-backup') then Exit;
  if FileExists(Boot) and (ReadText(Boot) = LocalBoot) then DeleteFile(Boot);
  if FileExists(Boot) or not RenameFile(Boot + '.solo-backup', Boot) then
    raise Exception.Create('Restore boot.cfg.solo-backup manually. No files were overwritten.');
end;

function TWorld.Backup(const Kind: string): string;
var
  Suffix: string;
begin
  if not FileExists(SaveFile) then raise Exception.Create('Create a player first.');
  Result := Root + 'SoloBackups' + PathDelim + FormatDateTime('yyyymmdd-hhnnss', Now) + Kind;
  if DirectoryExists(Result) or not ForceDirectories(Result) then
    raise Exception.Create('Cannot create a new backup folder. Try again in a moment.');
  for Suffix in SaveParts do
    if FileExists(SaveFile + Suffix) then
      if not CopyFile(SaveFile + Suffix, Result + PathDelim + 'dlu.sqlite' + Suffix) then
        raise Exception.Create('Backup incomplete. Check free space and permissions.');
end;

function TWorld.Backups: TStringList;
var
  Folder: string;
  Item: TSearchRec;
  I: Integer;
  Found: TStringList;
begin
  Result := TStringList.Create;
  Folder := Root + 'SoloBackups' + PathDelim;
  Found := TStringList.Create;
  try
    if FindFirst(Folder + '*', faDirectory, Item) = 0 then
    try
      repeat
        if (Item.Attr and faDirectory <> 0) and (Item.Name <> '.') and (Item.Name <> '..') and
          FileExists(Folder + Item.Name + PathDelim + 'dlu.sqlite') then Found.Add(Item.Name);
      until FindNext(Item) <> 0;
    finally
      FindClose(Item);
    end;
    Found.Sort;
    for I := Found.Count - 1 downto 0 do Result.Add(Found[I]);
  finally
    Found.Free;
  end;
end;

procedure TWorld.AutomaticBackup;
var
  Name: string;
  Existing: TStringList;
  Count: Integer;
begin
  if not AutoBackup or not FileExists(SaveFile) then Exit;
  Backup(AutoSuffix);
  Count := 0;
  Existing := Backups;
  try
    for Name in Existing do
      if (Length(Name) = Length('yyyymmdd-hhnnss' + AutoSuffix)) and Name.EndsWith(AutoSuffix) then
      begin
        Inc(Count);
        if Count > KeepAutomatic then DeleteDirectory(Root + 'SoloBackups' + PathDelim + Name, False, False);
      end;
  finally
    Existing.Free;
  end;
end;

procedure TWorld.RestoreSaves(const Name: string);
var
  Source, Safety: string;

  procedure Replace(const Folder: string);
  var
    Suffix: string;
  begin
    for Suffix in SaveParts do
      if FileExists(SaveFile + Suffix) and not DeleteFile(SaveFile + Suffix) then
        raise Exception.Create('Cannot replace the current save. Close anything using it.');
    for Suffix in SaveParts do
      if FileExists(Folder + 'dlu.sqlite' + Suffix) then
        if not CopyFile(Folder + 'dlu.sqlite' + Suffix, SaveFile + Suffix) then
          raise Exception.Create('Cannot copy the backup. Check free space and permissions.');
  end;

begin
  Source := Root + 'SoloBackups' + PathDelim + Name + PathDelim;
  if not FileExists(Source + 'dlu.sqlite') then raise Exception.Create('That backup has no save.');
  Safety := '';
  if FileExists(SaveFile) then Safety := Backup('-before-restore') + PathDelim;
  try
    Replace(Source);
    LoadPlayers(SaveFile);
  except
    on E: Exception do
    begin
      if Safety = '' then raise;
      Replace(Safety);
      raise Exception.Create('Backup not restored. Your current save is unchanged. ' + E.Message);
    end;
  end;
end;

function TWorld.GameSettings: string;
begin
  Result := GameDataFolder + 'lwo.xml';
end;

end.
