
unit PlayerStore;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils;

type
  TPlayer = record
    ID: Int64;
    Name, Characters: string;
    Level: Integer;
    LastPlayed: TDateTime;
  end;
  TPlayers = array of TPlayer;

function LoadPlayers(const DatabaseFile: string): TPlayers;
procedure SetPlayerLevel(const DatabaseFile: string; ID: Int64; Level: Integer);
procedure DeletePlayer(const DatabaseFile: string; ID: Int64);

function RememberedPlayer(const SettingsFile: string): string;
procedure RememberPlayer(const SettingsFile, Name: string);

implementation

uses DateUtils, sqlite3dyn, LauncherPlatform;

type
  TDatabase = class
  private
    FHandle: psqlite3;
    procedure Fail;
  public
    constructor Create(const FileName: string);
    destructor Destroy; override;
    function Query(const SQL: string): psqlite3_stmt;
    function Next(Statement: psqlite3_stmt): Boolean;
    procedure Run(const SQL: string);
  end;

var
  LibraryReady: Boolean = False;

constructor TDatabase.Create(const FileName: string);
begin
  inherited Create;
  if not LibraryReady then
  begin
    if TryInitializeSqlite(UnicodeString(SQLiteLibrary)) <= 0 then
      raise Exception.Create('Player management needs SQLite, which could not be loaded.');
    LibraryReady := True;
  end;
  if sqlite3_open_v2(PAnsiChar(FileName), @FHandle, SQLITE_OPEN_READWRITE, nil) <> SQLITE_OK then Fail;
  sqlite3_busy_timeout(FHandle, 2000);
  Run('PRAGMA foreign_keys = ON');
end;

destructor TDatabase.Destroy;
begin
  if Assigned(FHandle) then sqlite3_close(FHandle);
  inherited Destroy;
end;

procedure TDatabase.Fail;
begin
  raise Exception.Create('Player database: ' + string(sqlite3_errmsg(FHandle)));
end;

function TDatabase.Query(const SQL: string): psqlite3_stmt;
begin
  Result := nil;
  if sqlite3_prepare_v2(FHandle, PAnsiChar(SQL), -1, @Result, nil) <> SQLITE_OK then Fail;
end;

function TDatabase.Next(Statement: psqlite3_stmt): Boolean;
var
  Code: Integer;
begin
  Code := sqlite3_step(Statement);
  if (Code <> SQLITE_ROW) and (Code <> SQLITE_DONE) then
  begin
    sqlite3_finalize(Statement);
    Fail;
  end;
  Result := Code = SQLITE_ROW;
  if not Result then sqlite3_finalize(Statement);
end;

procedure TDatabase.Run(const SQL: string);
var
  Statement: psqlite3_stmt;
begin
  Statement := Query(SQL);
  while Next(Statement) do ;
end;

function LoadPlayers(const DatabaseFile: string): TPlayers;
var
  Data: TDatabase;
  Row: psqlite3_stmt;
  Count: Integer;
  Seconds: Int64;
begin
  Result := nil;
  Data := TDatabase.Create(DatabaseFile);
  try
    Row := Data.Query('SELECT a.id, a.name, a.gm_level, ' +
      'COALESCE((SELECT group_concat(c.name, '', '') FROM charinfo c WHERE c.account_id = a.id), ''''), ' +
      'COALESCE((SELECT max(c.last_login) FROM charinfo c WHERE c.account_id = a.id), 0) ' +
      'FROM accounts a ORDER BY a.name COLLATE NOCASE');
    while Data.Next(Row) do
    begin
      Count := Length(Result);
      SetLength(Result, Count + 1);
      Result[Count].ID := sqlite3_column_int64(Row, 0);
      Result[Count].Name := string(PAnsiChar(sqlite3_column_text(Row, 1)));
      Result[Count].Level := sqlite3_column_int(Row, 2);
      Result[Count].Characters := string(PAnsiChar(sqlite3_column_text(Row, 3)));
      Seconds := sqlite3_column_int64(Row, 4);
      Result[Count].LastPlayed := 0;
      if Seconds > 0 then Result[Count].LastPlayed := UnixToDateTime(Seconds, False);
    end;
  finally
    Data.Free;
  end;
end;

procedure SetPlayerLevel(const DatabaseFile: string; ID: Int64; Level: Integer);
var
  Data: TDatabase;
begin
  Data := TDatabase.Create(DatabaseFile);
  try
    Data.Run(Format('UPDATE accounts SET gm_level = %d WHERE id = %d', [Level, ID]));
  finally
    Data.Free;
  end;
end;

procedure DeletePlayer(const DatabaseFile: string; ID: Int64);
const
  Steps: array[0..13] of string = (
    'properties_contents WHERE property_id IN (SELECT id FROM properties WHERE owner_id IN (%s))',
    'properties_contents WHERE ugc_id IN (SELECT id FROM ugc WHERE character_id IN (%s))',
    'properties WHERE owner_id IN (%s)',
    'ugc WHERE character_id IN (%s)',
    'friends WHERE player_id IN (%s)',
    'friends WHERE friend_id IN (%s)',
    'leaderboard WHERE character_id IN (%s)',
    'mail WHERE receiver_id IN (%s)',
    'command_log WHERE character_id IN (%s)',
    'activity_log WHERE character_id IN (%s)',
    'behaviors WHERE character_id IN (%s)',
    'charxml WHERE id IN (%s)',
    'charinfo WHERE id IN (%s)',
    'player_cheat_detections WHERE account_id = %s');
var
  Data: TDatabase;
  Characters, Step: string;
begin
  Characters := Format('SELECT id FROM charinfo WHERE account_id = %d', [ID]);
  Data := TDatabase.Create(DatabaseFile);
  try
    Data.Run('BEGIN IMMEDIATE');
    try
      for Step in Steps do
        if Step = Steps[High(Steps)] then Data.Run('DELETE FROM ' + Format(Step, [IntToStr(ID)]))
        else Data.Run('DELETE FROM ' + Format(Step, [Characters]));
      Data.Run(Format('DELETE FROM accounts WHERE id = %d', [ID]));
      Data.Run('COMMIT');
    except
      sqlite3_exec(Data.FHandle, 'ROLLBACK', nil, nil, nil);
      raise;
    end;
  finally
    Data.Free;
  end;
end;

function FindValue(const Text, Option: string; out First, Count: Integer): Boolean;
var
  Start, Stop: Integer;
begin
  Result := False;
  Start := Pos('name="' + Option + '"', Text);
  if Start = 0 then Exit;
  Stop := Pos('</ConfigurableOption>', Text, Start);
  First := Pos('<Value>', Text, Start);
  if (First = 0) or (First > Stop) then Exit;
  Inc(First, Length('<Value>'));
  Count := Pos('</Value>', Text, First) - First;
  Result := (Count >= 0) and (First + Count < Stop);
end;

function ReadAll(const FileName: string): string;
begin
  with TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone) do
  try
    SetLength(Result, Size);
    if Result <> '' then ReadBuffer(Result[1], Length(Result));
  finally
    Free;
  end;
end;

function RememberedPlayer(const SettingsFile: string): string;
var
  Text: string;
  First, Count: Integer;
begin
  Result := '';
  if not FileExists(SettingsFile) then Exit;
  Text := ReadAll(SettingsFile);
  if not FindValue(Text, 'LOGIN_NAME', First, Count) then Exit;
  Result := Copy(Text, First, Count);
  Result := StringReplace(Result, '&lt;', '<', [rfReplaceAll]);
  Result := StringReplace(Result, '&gt;', '>', [rfReplaceAll]);
  Result := StringReplace(Result, '&quot;', '"', [rfReplaceAll]);
  Result := StringReplace(Result, '&apos;', '''', [rfReplaceAll]);
  Result := StringReplace(Result, '&amp;', '&', [rfReplaceAll]);
end;

procedure RememberPlayer(const SettingsFile, Name: string);
var
  Text, Before: string;
  Output: TFileStream;

  procedure SetValue(const Option, Kind, Value: string);
  var
    First, Count: Integer;
  begin
    if FindValue(Text, Option, First, Count) then
      Text := Copy(Text, 1, First - 1) + Value + Copy(Text, First + Count, MaxInt)
    else
    begin
      First := Pos('</ConfigurableOptions>', Text);
      if (First = 0) or (Pos('name="' + Option + '"', Text) > 0) then Exit;
      Insert('<ConfigurableOption name="' + Option + '" type="' + Kind + '"><ValueSet><Value>' +
        Value + '</Value></ValueSet></ConfigurableOption>' + LineEnding, Text, First);
    end;
  end;

begin
  if (Name = '') or not FileExists(SettingsFile) then Exit;
  Text := ReadAll(SettingsFile);
  Before := Text;
  SetValue('LOGIN_NAME', '0', StringReplace(StringReplace(StringReplace(StringReplace(Name,
    '&', '&amp;', [rfReplaceAll]), '<', '&lt;', [rfReplaceAll]), '>', '&gt;', [rfReplaceAll]),
    '"', '&quot;', [rfReplaceAll]));
  SetValue('REMEMBER_LOGIN', '7', '1');
  if Text = Before then Exit;
  Output := TFileStream.Create(SettingsFile + '.new', fmCreate);
  try
    Output.WriteBuffer(Text[1], Length(Text));
  finally
    Output.Free;
  end;
  if FileExists(SettingsFile + '.prev') then DeleteFile(SettingsFile + '.prev');
  if not RenameFile(SettingsFile, SettingsFile + '.prev') then RaiseLastOSError;
  if not RenameFile(SettingsFile + '.new', SettingsFile) then
  begin
    RenameFile(SettingsFile + '.prev', SettingsFile);
    raise Exception.Create('Could not update the player name in the game settings.');
  end;
end;

end.
