
unit AccountDialog;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, Forms, Controls, ExtCtrls, StdCtrls, Dialogs;

type
  TPlayerDialog = class(TForm)
    AdminCheck: TCheckBox;
    Buttons, Fields: TPanel;
    CancelButton: TButton;
    CreateButton: TButton;
    NameLabel: TLabel;
    PassEdit: TEdit;
    PassLabel: TLabel;
    RepeatEdit: TEdit;
    RepeatLabel: TLabel;
    UserEdit: TEdit;
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure EditPassword(const Player: string);
  end;

implementation

{$R *.lfm}

procedure TPlayerDialog.EditPassword(const Player: string);
begin
  Caption := 'Change password';
  UserEdit.Text := Player;
  UserEdit.ReadOnly := True;
  UserEdit.TabStop := False;
  AdminCheck.Visible := False;
  CreateButton.Caption := 'Save password';
  ActiveControl := PassEdit;
end;

procedure TPlayerDialog.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
var
  C: Char;
begin
  if ModalResult <> mrOK then Exit;
  CanClose := False;
  if UserEdit.Text = '' then
  begin
    ShowMessage('Enter a player name.');
    Exit;
  end;
  for C in UserEdit.Text do
    if not (C in ['!'..'~']) then
    begin
      ShowMessage('Use English letters, numbers and symbols without spaces in the player name.');
      Exit;
    end;
  if (PassEdit.Text = '') or (PassEdit.Text <> RepeatEdit.Text) then
  begin
    ShowMessage('Enter the same password twice. It cannot be empty.');
    Exit;
  end;
  for C in PassEdit.Text do
    if not (C in ['!'..'~']) then
    begin
      ShowMessage('Use English letters, numbers and symbols without spaces in the password.');
      Exit;
    end;
  CanClose := True;
end;

end.
