
program DarkflameUniverseLauncher;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, LauncherMain;

{$R *.res}

begin
  RequireDerivedFormResource := True;
  Application.Scaled:=True;

  Application.Initialize;
  Application.Title:='Darkflame Universe Launcher';
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.
