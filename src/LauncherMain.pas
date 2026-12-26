
unit LauncherMain;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, Forms, Controls, Graphics, Dialogs, ExtCtrls, StdCtrls,
  ComCtrls, Spin, LazDarkComponent, LocalWorld, SoloSession, PlayerStore, LauncherUpdates;

type
  TMainForm = class(TForm)
    EditPanel, FolderPanel, LogPanel, MTUPanel, PlayPanel, VersionPanel,
      SavesPanel, ServerPanel, WinePanel: TPanel;
    HelpTab, HomeTab, SavesTab, SettingsTab: TTabSheet;
    AccountButton, AdminButton, BackupButton, BackupsFolderButton, BrowseButton,
      ConfigButton, DeleteButton, GameLogsButton, HelpButton, LogsButton,
      PasswordButton, PlayButton, ReleasesButton, RestoreButton, SavesButton,
      ServerButton, StopButton, UpdateButton: TButton;
    AutoCheck, BackupCheck, DebugCheck, VersionCheck: TCheckBox;
    BackupList, PlayerList: TListView;
    ConnectionGroup, GameGroup, ServerGroup: TGroupBox;
    Guide, MTULabel, MTUTip, NoticeLabel,
      VersionLabel, WineLabel: TLabel;
    FolderDialog: TSelectDirectoryDialog;
    FolderEdit, WineEdit: TEdit;
    History: TMemo;
    LazDark1: TLazDark;
    MTUEdit: TSpinEdit;
    Pages: TPageControl;
    Progress: TProgressBar;
    Pulse, UpdateTimer: TTimer;
    StatusBar: TStatusBar;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure UpdateClick(Sender: TObject);
    procedure ReleasesClick(Sender: TObject);
    procedure UpdateTimerTimer(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure PulseTimer(Sender: TObject);
    procedure PlayClick(Sender: TObject);
    procedure StopClick(Sender: TObject);
    procedure AccountClick(Sender: TObject);
    procedure BackupClick(Sender: TObject);
    procedure RestoreClick(Sender: TObject);
    procedure ServerClick(Sender: TObject);
    procedure LogsClick(Sender: TObject);
    procedure HelpClick(Sender: TObject);
    procedure ConfigClick(Sender: TObject);
    procedure BrowseClick(Sender: TObject);
    procedure PlayerListClick(Sender: TObject);
    procedure PlayerListSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure BackupListSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure BackupsFolderClick(Sender: TObject);
    procedure PasswordClick(Sender: TObject);
    procedure AdminClick(Sender: TObject);
    procedure DeleteClick(Sender: TObject);
    procedure SavesClick(Sender: TObject);
    procedure GameLogsClick(Sender: TObject);
  private
    FPlayers: TPlayers;
    FBackups: TStringList;
    FRefreshing: Boolean;
    FWorld: TWorld;
    FUpdate: TUpdateCheck;
    FSession: TSoloSession;
    FClosing: Boolean;
    FEditPlayer: string;
    procedure UpdateControls;
    procedure SavePreferences;
    procedure ShowStatus(const MessageText: string);
    procedure LogEvent(const MessageText: string);
    procedure RefreshBackups;
    procedure SelectCurrentPlayer;
    procedure HandleFailure(const Reason: string);
    function AskPlayer(var UserName: string; out Password: string; out Level: Integer): Boolean;
    procedure RefreshPlayers;
    procedure UpdatePlayerButtons;
    procedure RequireOffline;
    function SelectedPlayer: Integer;
    function ClearLeftovers: Boolean;
  end;

var
  MainForm: TMainForm;

implementation

uses ServerEditor, AccountDialog, LauncherPlatform, LCLIntf, FileUtil;

{$R *.lfm}

procedure TMainForm.FormCreate(Sender: TObject);
begin
  Icon.Assign(Application.Icon);
  VersionLabel.Caption := 'Version ' + LauncherVersion;
  FWorld := TWorld.Create;
  FBackups := TStringList.Create;
  FSession := TSoloSession.Create(FWorld);
  FSession.OnPlayer := @AskPlayer;
  FSession.OnStatus := @ShowStatus;
  FSession.OnEvent := @LogEvent;
  Pages.ActivePage := HomeTab;
  AutoCheck.Checked := FWorld.AutoStop;
  VersionCheck.Checked := FWorld.AlternateClient;
  DebugCheck.Checked := FWorld.DebugLog;
  BackupCheck.Checked := FWorld.AutoBackup;
  MTUEdit.Value := FWorld.MTU;
  WineEdit.Text := FWorld.Wine;
  {$IFDEF WINDOWS}
  WinePanel.Visible := False;
  {$ENDIF}
  RefreshPlayers;
  RefreshBackups;
  UpdateControls;
  if FWorld.Root = '' then ShowStatus('No game folder selected')
  else ShowStatus('Ready to play');
end;

procedure TMainForm.FormShow(Sender: TObject);
begin
  SelectCurrentPlayer;
  UpdatePlayerButtons;
end;

procedure TMainForm.FormDestroy(Sender: TObject);
begin
  FUpdate.Free;
  FSession.Free;
  FBackups.Free;
  FWorld.Free;
end;

procedure TMainForm.UpdateClick(Sender: TObject);
begin
  try
    FUpdate := TUpdateCheck.Create;
    VersionLabel.Caption := 'Checking for updates...';
    UpdateButton.Enabled := False;
    UpdateTimer.Enabled := True;
  except
    on E: Exception do VersionLabel.Caption := E.Message;
  end;
end;

procedure TMainForm.UpdateTimerTimer(Sender: TObject);
begin
  if not FUpdate.Finished then Exit;
  UpdateTimer.Enabled := False;
  try
    VersionLabel.Caption := FUpdate.Report;
  finally
    FreeAndNil(FUpdate);
    UpdateButton.Enabled := True;
  end;
end;

procedure TMainForm.ReleasesClick(Sender: TObject);
begin
  OpenURL(ReleasesURL);
end;

procedure TMainForm.SavePreferences;
begin
  FWorld.AutoStop := AutoCheck.Checked;
  FWorld.AlternateClient := VersionCheck.Checked;
  FWorld.DebugLog := DebugCheck.Checked;
  FWorld.AutoBackup := BackupCheck.Checked;
  FWorld.MTU := MTUEdit.Value;
  FWorld.Wine := Trim(WineEdit.Text);
  FWorld.Save;
end;

procedure TMainForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := FSession.Phase = Idle;
  if CanClose then
    SavePreferences
  else if FSession.Phase = Playing then
    ShowMessage('Close LEGO Universe first so your world can save.')
  else
  begin
    FClosing := True;
    if (FSession.Phase <> Stopping) or FSession.Stalled then StopClick(Sender);
  end;
end;

procedure TMainForm.UpdateControls;
var
  State: TPhase;
  Installed: Boolean;
  Advice: string;
begin
  State := FSession.Phase;
  Installed := (FWorld.Root <> '') and DirectoryExists(FWorld.Server);
  FolderEdit.Text := FWorld.Root;
  SettingsTab.Enabled := State = Idle;
  if (State <> Idle) and (SelectedPlayer >= 0) and
    (FPlayers[SelectedPlayer].Name <> FWorld.Player) then SelectCurrentPlayer;
  UpdatePlayerButtons;
  BackupCheck.Enabled := State = Idle;
  BackupButton.Enabled := (State = Idle) and Installed and FileExists(FWorld.SaveFile);
  SavesButton.Enabled := (State = Idle) and Installed and (BackupList.ItemIndex >= 0);
  BackupsFolderButton.Enabled := FBackups.Count > 0;
  ConfigButton.Enabled := Installed;
  ServerButton.Enabled := Installed;
  LogsButton.Enabled := Installed;
  RestoreButton.Enabled := (FWorld.Root <> '') and FileExists(FWorld.Root + 'boot.cfg.solo-backup');
  PlayButton.Enabled := State in [Idle, Online];
  StopButton.Visible := State in [Downloading, Checking, Extracting, Starting, Online, Stopping];
  StopButton.Enabled := (State <> Stopping) or FSession.Stalled;
  if FSession.Stalled then StopButton.Caption := 'Force stop'
  else if State in [Downloading, Checking, Extracting] then StopButton.Caption := 'Cancel setup'
  else StopButton.Caption := 'Stop server';
  Progress.Visible := not (State in [Idle, Playing, Online]);

  Advice := '';
  case State of
    Idle:
      if FWorld.Root = '' then Advice := 'Choose the folder that contains legouniverse.exe.'
      else if not Installed then Advice := 'Play downloads the Darkflame server the first time.'
      else if FSession.QuickExit then
        Advice := 'The game closed right after starting. The game logs on the Help tab may show why.'
      else if Length(FPlayers) = 0 then Advice := 'Press Play to create your first player.';
    Starting: if Length(FPlayers) = 0 then Advice := 'The first start can take a few minutes.';
    Playing: Advice := 'Keep the launcher open while you play.';
    Stopping: Advice := 'Saving your world. This can take a minute.';
  end;
  Guide.Caption := Advice;
  Guide.Visible := Advice <> '';
  Pulse.Enabled := State <> Idle;
end;

procedure TMainForm.ShowStatus(const MessageText: string);
begin
  StatusBar.SimpleText := MessageText;
  LogEvent(MessageText);
end;

procedure TMainForm.LogEvent(const MessageText: string);
begin
  History.Lines.Add(FormatDateTime('hh:nn:ss', Now) + '   ' + MessageText);
end;

function TMainForm.AskPlayer(var UserName: string; out Password: string; out Level: Integer): Boolean;
var
  Player: TPlayerDialog;
begin
  Player := TPlayerDialog.Create(Self);
  try
    if UserName <> '' then Player.EditPassword(UserName);
    Result := Player.ShowModal = mrOK;
    if Result then
    begin
      UserName := Player.UserEdit.Text;
      FWorld.Player := UserName;
      Password := Player.PassEdit.Text;
      Level := Ord(Player.AdminCheck.Checked) * 9;
    end;
  finally
    Player.Free;
  end;
end;

procedure TMainForm.HandleFailure(const Reason: string);
var
  Details: string;
begin
  Pulse.Enabled := False;
  FClosing := False;
  Details := Reason;
  try
    FSession.Recover;
  except
    on E: Exception do Details := Details + LineEnding + E.Message;
  end;
  LogEvent('Error: ' + Details);
  MessageDlg('Darkflame Universe Launcher', Details, mtError, [mbOK], 0);
  if FSession.Phase = Idle then
  begin
    RefreshPlayers;
    RefreshBackups;
  end;
  UpdateControls;
end;

procedure TMainForm.PulseTimer(Sender: TObject);
var
  WasPlaying: Boolean;
begin
  Pulse.Enabled := False;
  try
    WasPlaying := FSession.Phase = Playing;
    FSession.Tick;
    if WasPlaying and (FSession.Phase <> Playing) and
      (RememberedPlayer(FWorld.GameSettings) <> '') then
      FWorld.Player := RememberedPlayer(FWorld.GameSettings);
    if FSession.Phase = Idle then
    begin
      RefreshPlayers;
      RefreshBackups;
    end;
    UpdateControls;
    Visible := FSession.Phase <> Playing;
    if FClosing and (FSession.Phase = Idle) then Close;
  except
    on E: Exception do HandleFailure(E.Message);
  end;
end;

procedure TMainForm.BrowseClick(Sender: TObject);
begin
  FolderDialog.InitialDir := FWorld.Root;
  if not FolderDialog.Execute then Exit;
  FWorld.SelectClient(FolderDialog.FileName);
  SavePreferences;
  RefreshPlayers;
  RefreshBackups;
  ShowStatus('Ready to play');
  UpdateControls;
end;

procedure TMainForm.PlayClick(Sender: TObject);
begin
  if FWorld.Root = '' then BrowseClick(Sender);
  if FWorld.Root = '' then Exit;
  Pages.ActivePage := HomeTab;
  try
    SavePreferences;
    if (FSession.Phase = Idle) and not ClearLeftovers then Exit;
    if Sender = PasswordButton then FSession.BeginPlay(True, FEditPlayer)
    else FSession.BeginPlay(Sender = AccountButton);
    UpdateControls;
  except
    on E: Exception do HandleFailure(E.Message);
  end;
end;

procedure TMainForm.AccountClick(Sender: TObject);
begin
  PlayClick(AccountButton);
end;

procedure TMainForm.StopClick(Sender: TObject);
begin
  try
    if FSession.Stalled then
    begin
      if MessageDlg('The server has not finished stopping. Force it to close? Progress since the last save may be lost.',
        mtWarning, [mbYes, mbNo], 0, mbNo) = mrYes then FSession.ForceStop;
    end
    else if FSession.Phase <> Stopping then FSession.Stop;
    UpdateControls;
  except
    on E: Exception do HandleFailure(E.Message);
  end;
end;

procedure TMainForm.BackupClick(Sender: TObject);
begin
  RequireOffline;
  LogEvent('Backup saved in ' + FWorld.Backup);
  RefreshBackups;
  UpdateControls;
end;

procedure TMainForm.RestoreClick(Sender: TObject);
begin
  FWorld.RestoreBoot;
  UpdateControls;
  LogEvent('Original boot.cfg restored');
end;

function TMainForm.ClearLeftovers: Boolean;
begin
  Result := True;
  if not DirectoryExists(FWorld.Server) or not LeftoverServers(FWorld.Server) then Exit;
  Result := MessageDlg('A server from an earlier session is still running. Close it and continue?',
    mtConfirmation, [mbYes, mbNo], 0) = mrYes;
  if not Result then Exit;
  Screen.Cursor := crHourGlass;
  try
    CloseServers(FWorld.Server, 8000);
  finally
    Screen.Cursor := crDefault;
  end;
  LogEvent('Closed the earlier server');
end;

procedure TMainForm.RequireOffline;
begin
  if (FSession.Phase <> Idle) or AuthPortBusy or LeftoverServers(FWorld.Server) then
    raise Exception.Create('Stop the local server first.');
end;

procedure TMainForm.RefreshPlayers;
var
  Player: TPlayer;
  Row: TListItem;
begin
  FPlayers := nil;
  try
    if (FWorld.Root <> '') and FileExists(FWorld.SaveFile) then FPlayers := LoadPlayers(FWorld.SaveFile);
  except
    on E: Exception do LogEvent('Could not list players: ' + E.Message);
  end;
  if FWorld.Player = '' then FWorld.Player := RememberedPlayer(FWorld.GameSettings);
  FRefreshing := True;
  PlayerList.Items.BeginUpdate;
  try
    PlayerList.Items.Clear;
    for Player in FPlayers do
    begin
      Row := PlayerList.Items.Add;
      Row.Caption := Player.Name;
      if Player.Characters = '' then Row.SubItems.Add('None yet') else Row.SubItems.Add(Player.Characters);
      if Player.LastPlayed = 0 then Row.SubItems.Add('Never')
      else Row.SubItems.Add(FormatDateTime('yyyy-mm-dd hh:nn', Player.LastPlayed));
      if Player.Level > 0 then Row.SubItems.Add('Yes') else Row.SubItems.Add('No');
    end;
  finally
    PlayerList.Items.EndUpdate;
    FRefreshing := False;
  end;
  SelectCurrentPlayer;
end;

procedure TMainForm.SelectCurrentPlayer;
var
  I, Found: Integer;
begin
  if Length(FPlayers) = 0 then Exit;
  Found := 0;
  for I := 0 to High(FPlayers) do
    if FPlayers[I].Name = FWorld.Player then Found := I;
  FWorld.Player := FPlayers[Found].Name;
  PlayerList.ItemIndex := Found;
  if PlayerList.Focused then PlayerList.Items[Found].Focused := True;
end;

procedure TMainForm.RefreshBackups;
var
  Backup: string;
  Row: TListItem;
begin
  FBackups.Free;
  FBackups := FWorld.Backups;
  BackupList.Items.BeginUpdate;
  try
    BackupList.Items.Clear;
    for Backup in FBackups do
    begin
      Row := BackupList.Items.Add;
      if (Length(Backup) >= 15) and (Backup[9] = '-') then
        Row.Caption := Format('%s-%s-%s %s:%s', [Copy(Backup, 1, 4), Copy(Backup, 5, 2),
          Copy(Backup, 7, 2), Copy(Backup, 10, 2), Copy(Backup, 12, 2)])
      else Row.Caption := Backup;
      case Copy(Backup, 16, MaxInt) of
        '': Row.SubItems.Add('By you');
        '-auto': Row.SubItems.Add('Automatically, before a session');
        '-before-delete': Row.SubItems.Add('Before deleting a player');
        '-before-restore': Row.SubItems.Add('Before restoring a backup');
        else Row.SubItems.Add(Backup);
      end;
    end;
  finally
    BackupList.Items.EndUpdate;
  end;
end;

function TMainForm.SelectedPlayer: Integer;
begin
  Result := PlayerList.ItemIndex;
  if Result > High(FPlayers) then Result := -1;
end;

procedure TMainForm.UpdatePlayerButtons;
var
  I: Integer;
  CanEdit: Boolean;
begin
  I := SelectedPlayer;
  CanEdit := (FSession.Phase = Idle) and (I >= 0);
  AccountButton.Enabled := (FSession.Phase = Idle) and (FWorld.Root <> '');
  PasswordButton.Enabled := CanEdit;
  AdminButton.Enabled := CanEdit;
  DeleteButton.Enabled := CanEdit;
  if (I >= 0) and (FPlayers[I].Level > 0) then AdminButton.Caption := 'Remove admin'
  else AdminButton.Caption := 'Make admin';
  if FWorld.Root = '' then PlayButton.Caption := '&Choose game folder...'
  else if Length(FPlayers) = 0 then PlayButton.Caption := '&Play'
  else PlayButton.Caption := '&Play as ' + StringReplace(FWorld.Player, '&', '&&', [rfReplaceAll]);
end;

procedure TMainForm.PlayerListSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
begin
  if FRefreshing then Exit;
  if Selected and (FSession.Phase in [Idle, Online]) and (Item.Index <= High(FPlayers)) then
    FWorld.Player := FPlayers[Item.Index].Name;
  UpdatePlayerButtons;
end;

procedure TMainForm.PlayerListClick(Sender: TObject);
begin
  if SelectedPlayer < 0 then SelectCurrentPlayer;
end;

procedure TMainForm.BackupListSelectItem(Sender: TObject; Item: TListItem; Selected: Boolean);
begin
  SavesButton.Enabled := Selected and (FSession.Phase = Idle);
end;

procedure TMainForm.BackupsFolderClick(Sender: TObject);
begin
  OpenDocument(FWorld.Root + 'SoloBackups');
end;

procedure TMainForm.PasswordClick(Sender: TObject);
begin
  if SelectedPlayer < 0 then Exit;
  FEditPlayer := FPlayers[SelectedPlayer].Name;
  PlayClick(PasswordButton);
end;

procedure TMainForm.AdminClick(Sender: TObject);
var
  I: Integer;
  PlayerName: string;
begin
  I := SelectedPlayer;
  if I < 0 then Exit;
  RequireOffline;
  PlayerName := FPlayers[I].Name;
  if FPlayers[I].Level > 0 then
  begin
    SetPlayerLevel(FWorld.SaveFile, FPlayers[I].ID, 0);
    LogEvent(PlayerName + ' is no longer an administrator');
  end
  else
  begin
    SetPlayerLevel(FWorld.SaveFile, FPlayers[I].ID, 9);
    LogEvent(PlayerName + ' can now use administrator commands');
  end;
  RefreshPlayers;
  UpdateControls;
end;

procedure TMainForm.DeleteClick(Sender: TObject);
var
  I: Integer;
  Question, Saved: string;
begin
  I := SelectedPlayer;
  if I < 0 then Exit;
  RequireOffline;
  Question := 'Delete player ' + FPlayers[I].Name;
  if FPlayers[I].Characters <> '' then
    Question := Question + ' and all their characters (' + FPlayers[I].Characters + ')';
  Question := Question + '? Your saves are backed up first.';
  if MessageDlg(Question, mtWarning, [mbYes, mbNo], 0, mbNo) <> mrYes then Exit;
  Saved := FWorld.Backup('-before-delete');
  DeletePlayer(FWorld.SaveFile, FPlayers[I].ID);
  LogEvent('Deleted ' + FPlayers[I].Name + '. Backup saved in ' + Saved);
  RefreshPlayers;
  RefreshBackups;
  FWorld.Save;
  UpdateControls;
end;

procedure TMainForm.SavesClick(Sender: TObject);
var
  I: Integer;
begin
  I := BackupList.ItemIndex;
  if (I < 0) or (I >= FBackups.Count) then Exit;
  RequireOffline;
  if MessageDlg('Go back to the backup from ' + BackupList.Items[I].Caption +
    '? All players and characters return to that point. Your current saves are backed up first.',
    mtWarning, [mbYes, mbNo], 0, mbNo) <> mrYes then Exit;
  FWorld.RestoreSaves(FBackups[I]);
  LogEvent('Restored saves from ' + FBackups[I]);
  RefreshPlayers;
  RefreshBackups;
  UpdateControls;
end;

procedure TMainForm.GameLogsClick(Sender: TObject);
begin
  if DirectoryExists(GameDataFolder + 'Log Files') then OpenDocument(GameDataFolder + 'Log Files')
  else ShowMessage('No game logs yet. They appear after the game has run once.');
end;

procedure TMainForm.ServerClick(Sender: TObject);
begin
  OpenDocument(FWorld.Server);
end;

procedure TMainForm.ConfigClick(Sender: TObject);
begin
  with TConfigForm.Create(Self) do
  try
    EditDirectory(FWorld.Server);
  finally
    Free;
  end;
end;

procedure TMainForm.LogsClick(Sender: TObject);
var
  Path: string;
begin
  Path := FWorld.Server + 'logs';
  if DirectoryExists(Path) then OpenDocument(Path) else ServerClick(Sender);
end;

procedure TMainForm.HelpClick(Sender: TObject);
begin
  OpenURL('https://github.com/DarkflameUniverse/DarkflameServer#setting-up-a-single-player-server');
end;

end.
