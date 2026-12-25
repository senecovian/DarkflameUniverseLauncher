
unit ServerEditor;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, Forms, Controls, Dialogs, ExtCtrls, StdCtrls;

type
  TConfigForm = class(TForm)
    Buttons: TPanel;
    Files: TComboBox;
    Contents: TMemo;
    Note: TLabel;
    SaveButton: TButton;
    CloseButton: TButton;
    procedure ContentsChanged(Sender: TObject);
    procedure FileChanged(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
  private
    FDirectory: string;
    FIndex: Integer;
    function CanDiscard: Boolean;
  public
    procedure EditDirectory(const Directory: string);
  end;

implementation

uses FileUtil;

{$R *.lfm}

procedure TConfigForm.EditDirectory(const Directory: string);
var
  Paths: TStringList;
  Path: string;
begin
  FDirectory := IncludeTrailingPathDelimiter(Directory);
  Paths := FindAllFiles(FDirectory, '*.ini', False);
  try
    Paths.Sort;
    for Path in Paths do Files.Items.Add(ExtractFileName(Path));
  finally
    Paths.Free;
  end;
  if Files.Items.Count = 0 then raise Exception.Create('No configuration files found.');
  FIndex := -1;
  SaveButton.Enabled := False;
  Files.ItemIndex := Files.Items.IndexOf('sharedconfig.ini');
  if Files.ItemIndex < 0 then Files.ItemIndex := 0;
  FileChanged(Self);
  ShowModal;
end;

function TConfigForm.CanDiscard: Boolean;
begin
  Result := not SaveButton.Enabled or
    (MessageDlg('Discard unsaved changes?', mtConfirmation, [mbYes, mbNo], 0) = mrYes);
end;

procedure TConfigForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := CanDiscard;
end;

procedure TConfigForm.FileChanged(Sender: TObject);
var
  Data: TStringList;
begin
  if Files.ItemIndex = FIndex then Exit;
  if not CanDiscard then
  begin
    Files.ItemIndex := FIndex;
    Exit;
  end;
  Data := TStringList.Create;
  try
    try
      Data.LoadFromFile(FDirectory + Files.Text);
      Contents.Lines.Assign(Data);
      FIndex := Files.ItemIndex;
      SaveButton.Enabled := False;
    except
      Files.ItemIndex := FIndex;
      raise;
    end;
  finally
    Data.Free;
  end;
end;

procedure TConfigForm.ContentsChanged(Sender: TObject);
begin
  SaveButton.Enabled := True;
end;

procedure TConfigForm.SaveClick(Sender: TObject);
var
  Path, BackupPath: string;
begin
  Path := FDirectory + Files.Items[FIndex];
  BackupPath := Path + '.before-edit';
  Contents.Lines.SaveToFile(Path + '.pending');
  if FileExists(BackupPath) and not DeleteFile(BackupPath) then RaiseLastOSError;
  if not RenameFile(Path, BackupPath) then RaiseLastOSError;
  if not RenameFile(Path + '.pending', Path) then
  begin
    RenameFile(BackupPath, Path);
    raise Exception.Create('Cannot replace the configuration. Check folder permissions.');
  end;
  SaveButton.Enabled := False;
end;

end.
