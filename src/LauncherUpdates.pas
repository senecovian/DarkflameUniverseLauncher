
unit LauncherUpdates;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, Process;

const
  LauncherVersion = '1.0.0';
  ReleasesURL = 'https://github.com/Senecovian/DarkflameUniverseLauncher/releases';

type
  TUpdateCheck = class
  private
    FRequest: TProcess;
  public
    constructor Create;
    destructor Destroy; override;
    function Finished: Boolean;
    function Report: string;
  end;

implementation

uses LauncherPlatform;

type
  TVersion = array[0..2] of Integer;

function ParseVersion(const Tag: string; out Parts: TVersion): Boolean;
var
  Fields: TStringArray;
  I: Integer;
begin
  Result := False;
  Fields := Tag.Split(['.']);
  if Length(Fields) <> 3 then Exit;
  for I := 0 to 2 do
    if not TryStrToInt(Fields[I], Parts[I]) or (Parts[I] < 0) or
      (IntToStr(Parts[I]) <> Fields[I]) then Exit;
  Result := True;
end;

function VersionReport(const Tag: string): string;
var
  Current, Latest: TVersion;
  I: Integer;
begin
  if not ParseVersion(Tag, Latest) or not ParseVersion(LauncherVersion, Current) then
    Exit('The latest release has an unexpected tag. Open View releases to check it.');
  for I := 0 to 2 do
  begin
    if Latest[I] > Current[I] then
      Exit('Version ' + Tag + ' is available. Select View releases to download it.');
    if Latest[I] < Current[I] then
      Exit('Your version is newer than the latest release (' + Tag + ').');
  end;
  Result := 'You have the latest version.';
end;

constructor TUpdateCheck.Create;
begin
  inherited Create;
  FRequest := Launch(ExtractFilePath(ParamStr(0)), ToolPath('curl'),
    ['-q', '--silent', '--fail', '--location', '--head', '--max-time', '15',
    '--proto', '=https', '--output', {$IFDEF WINDOWS}'NUL'{$ELSE}'/dev/null'{$ENDIF},
    '--write-out', '%{url_effective}', ReleasesURL + '/latest']);
end;

destructor TUpdateCheck.Destroy;
begin
  if Assigned(FRequest) and FRequest.Running then FRequest.Terminate(1);
  FRequest.Free;
  inherited Destroy;
end;

function TUpdateCheck.Finished: Boolean;
begin
  Result := not FRequest.Running;
end;

function TUpdateCheck.Report: string;
const
  Prefix = ReleasesURL + '/tag/';
var
  Address: string;
  Count: Integer;
begin
  Result := 'No published release found. Check your connection.';
  if FRequest.ExitStatus <> 0 then Exit;
  Count := FRequest.Output.NumBytesAvailable;
  if Count <= Length(Prefix) then Exit;
  SetLength(Address, Count);
  FRequest.Output.ReadBuffer(Address[1], Count);
  if SameText(Copy(Address, 1, Length(Prefix)), Prefix) then
    Result := VersionReport(Copy(Address, Length(Prefix) + 1, MaxInt));
end;

end.
