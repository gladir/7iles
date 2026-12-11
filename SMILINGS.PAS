{ SMILINGS - Les Smilings. Auteur : Sylvain Maltais.
  Jeu de sauvetage inspire des regles de Lemmings.
  Terrain, niveaux et dessins sont generes dans ce fichier.
  Turbo Pascal 7 / Free Pascal, sans objet ni fichier de donnees. }
Program SMILINGS;

{$IFDEF FPC}{$MODE TP}{$ENDIF}
{$M 16384,0,65536}
{$R-}

Uses {$IFDEF FPC}
      DOS,Crt,PtcGraph,PtcCrt,PtcMouse
     {$ELSE}
      DOS,Crt,Graph
     {$ENDIF};

Const
 WorldW = 640;
 WorldH = 384;
 MapW = 320;
 MapH = 192;
 MapBytes = 7680;
 MaxSmilings = 60;
 LevelCount = 5;
 Walk = 0;
 Fall = 1;
 Climb = 2;
 FloatDown = 3;
 Block = 4;
 Build = 5;
 Bash = 6;
 Mine = 7;
 Dig = 8;
 Explode = 9;
 SkillNames: Array[0..7] Of String[14] = (
  'Grimpeur','Parachutiste','Bombe','Bloqueur',
  'Constructeur','Tunnelier','Mineur','Creuseur');
 Masks: Array[0..7] Of Byte = (1,2,4,8,16,32,64,128);

Type
 TMap = Array[0..MapBytes-1] Of Byte;
 TPerson = Record
  X,Y,Dir,State,Age,Drop,Work,Steps,Bomb: Integer;
  Active,CanClimb,CanFloat: Boolean;
 End;

Var
 Ground,Steel: TMap;
 People: Array[1..MaxSmilings] Of TPerson;
 OldX,OldY: Array[1..MaxSmilings] Of Integer;
 OldVisible: Array[1..MaxSmilings] Of Boolean;
 Stock: Array[0..7] Of Integer;
 Level,Total,Need,Released,Saved,Lost,Selected: Integer;
 SpawnX,SpawnY,ExitX,ExitY,Rate,ReleaseTick: Integer;
 TimeLeft,ClockTick,Anim,HoverPerson,LastButtons: Integer;
 WaterX1,WaterX2,WaterY,GameMode,NoticeTicks,NukeTicks: Integer;
 LevelName,Hint,Notice: String;
 Paused,FastMode,QuitGame,MouseOK,SceneDirty: Boolean;

Function Num(N: LongInt): String;
Var S: String;
Begin Str(N,S); Num:=S; End;

Function NowCS: LongInt;
Var H,M,S,C: Word;
Begin
 GetTime(H,M,S,C);
 NowCS:=LongInt(H)*360000+LongInt(M)*6000+S*100+C;
End;

Function Since(T: LongInt): LongInt;
Var D: LongInt;
Begin
 D:=NowCS-T; If D<0 Then D:=D+8640000; Since:=D;
End;

Procedure InitializeGraphics;
Var Driver,Mode,ErrCode: Integer;
Begin
 {$IFDEF FPC}
 Driver:=VGA; Mode:=VGAHi;
 {$ELSE}
 Driver:=Detect; Mode:=VGAHi;
 {$ENDIF}
 InitGraph(Driver,Mode,''); ErrCode:=GraphResult;
 If ErrCode<>grOk Then Begin
  WriteLn('Erreur graphique : ',GraphErrorMsg(ErrCode)); Halt(1);
 End;
 SetColor(White); SetLineStyle(0,0,1);
 SetTextStyle(DefaultFont,HorizDir,1);
End;

Function MouseDriverFound: Boolean;
{$IFDEF FPC}
Begin PtcMouse.InitMouse; MouseDriverFound:=True; End;
{$ELSE}
Var R: Registers;
Begin R.AX:=0; Intr($33,R); MouseDriverFound:=R.AX=$FFFF; End;
{$ENDIF}

Procedure ShowMouse;
{$IFDEF FPC}
Begin If MouseOK Then PtcMouse.ShowMouse; End;
{$ELSE}
Var R: Registers;
Begin If MouseOK Then Begin R.AX:=1; Intr($33,R); End; End;
{$ENDIF}

Procedure HideMouse;
{$IFDEF FPC}
Begin If MouseOK Then PtcMouse.HideMouse; End;
{$ELSE}
Var R: Registers;
Begin If MouseOK Then Begin R.AX:=2; Intr($33,R); End; End;
{$ENDIF}

Procedure GetMouseState(Var X,Y,B: LongInt);
{$IFDEF FPC}
Begin
 If MouseOK Then PtcMouse.GetMouseState(X,Y,B)
 Else Begin X:=0; Y:=0; B:=0; End;
End;
{$ELSE}
Var R: Registers;
Begin
 X:=0; Y:=0; B:=0;
 If MouseOK Then Begin
  R.AX:=3; Intr($33,R); X:=R.CX; Y:=R.DX; B:=R.BX;
 End;
End;
{$ENDIF}

Procedure Rect(X1,Y1,X2,Y2,C: Integer);
Begin SetFillStyle(SolidFill,C); Bar(X1,Y1,X2,Y2); End;

Procedure TextAt(X,Y,C: Integer; S: String);
Begin SetColor(C); OutTextXY(X,Y,S); End;

Function BitAt(Var M: TMap; X,Y: Integer): Boolean;
Var Index: Integer;
Begin
 BitAt:=False;
 If (X<0) Or (Y<0) Or (X>=WorldW) Or (Y>=WorldH) Then Exit;
 Index:=(Y Div 2)*40+X Div 16;
 BitAt:=(M[Index] And Masks[(X Div 2) Mod 8])<>0;
End;

Function Solid(X,Y: Integer): Boolean;
Begin
 If (X<0) Or (X>=WorldW) Then Solid:=True
 Else Solid:=BitAt(Ground,X,Y);
End;

Procedure SetCell(X,Y: Integer; Add,Hard: Boolean);
Var Index,Mask,OldValue: Integer;
Begin
 If (X<0) Or (Y<0) Or (X>=MapW) Or (Y>=MapH) Then Exit;
 Index:=Y*40+X Div 8; Mask:=Masks[X Mod 8];
 OldValue:=Ground[Index];
 If Add Then Begin
  Ground[Index]:=Ground[Index] Or Mask;
  If Hard Then Steel[Index]:=Steel[Index] Or Mask;
 End Else If (Steel[Index] And Mask)=0 Then
  Ground[Index]:=Ground[Index] And (255-Mask);
 If OldValue<>Ground[Index] Then SceneDirty:=True;
End;

Procedure TerrainRect(X1,Y1,X2,Y2: Integer; Add,Hard: Boolean);
Var X,Y: Integer;
Begin
 If X1<0 Then X1:=0; If X2>=WorldW Then X2:=WorldW-1;
 If Y1<0 Then Y1:=0; If Y2>=WorldH Then Y2:=WorldH-1;
 For Y:=Y1 Div 2 To Y2 Div 2 Do
  For X:=X1 Div 2 To X2 Div 2 Do SetCell(X,Y,Add,Hard);
End;

Procedure Crater(CX,CY,R: Integer);
Var X,Y: Integer;
Begin
 For Y:=-R Div 2 To R Div 2 Do
  For X:=-R Div 2 To R Div 2 Do
   If X*X+Y*Y<=(R Div 2)*(R Div 2) Then
    SetCell(CX Div 2+X,CY Div 2+Y,False,False);
End;

Function HasSteel(X1,Y1,X2,Y2: Integer): Boolean;
Var X,Y: Integer;
Begin
 HasSteel:=False;
 For Y:=Y1 To Y2 Do For X:=X1 To X2 Do
  If BitAt(Steel,X,Y) Then Begin HasSteel:=True; Exit; End;
End;

Procedure MessageText(S: String);
Begin Notice:=S; NoticeTicks:=70; End;

Procedure SetupLevel(N: Integer);
Var J: Integer;
Begin
 Level:=N; FillChar(Ground,SizeOf(Ground),0);
 FillChar(Steel,SizeOf(Steel),0);
 FillChar(People,SizeOf(People),0);
 For J:=0 To 7 Do Stock[J]:=12;
 Total:=16; Need:=12; TimeLeft:=180; Rate:=36;
 SpawnX:=46; SpawnY:=106; ExitX:=582; ExitY:=140;
 WaterX1:=0; WaterX2:=-1; WaterY:=370;
 Case Level Of
  1:Begin
   LevelName:='01 - Le premier mur';
   Hint:='Un tunnelier (6) ou un grimpeur (1) traverse le mur.';
   TerrainRect(0,140,639,181,True,False);
   TerrainRect(288,96,322,139,True,False);
   TerrainRect(0,180,639,191,True,True);
   Stock[4]:=4; Stock[5]:=4;
  End;
  2:Begin
   LevelName:='02 - Un pont au-dessus du vide';
   Hint:='Constructeur (5) pres du bord. P : pause pour reflechir.';
   SpawnY:=180; ExitY:=220;
   TerrainRect(0,220,209,266,True,False);
   TerrainRect(280,220,639,266,True,False);
   WaterX1:=154; WaterX2:=339; WaterY:=350;
   Stock[4]:=10; Stock[1]:=2;
  End;
  3:Begin
   LevelName:='03 - La grande descente';
   Hint:='Parachutiste (2) : une longue chute devient sans danger.';
   SpawnY:=58; ExitY:=316; TimeLeft:=200;
   TerrainRect(18,94,177,125,True,False);
   TerrainRect(230,198,411,224,True,False);
   TerrainRect(0,316,639,351,True,False);
   TerrainRect(0,350,639,363,True,True);
   Stock[1]:=20; Stock[4]:=4;
  End;
  4:Begin
   LevelName:='04 - Sous la colline';
   Hint:='Mineur (7) en diagonale ou creuseur (8). Acier indestructible.';
   SpawnX:=90; SpawnY:=80; ExitY:=286; TimeLeft:=240;
   TerrainRect(20,120,384,254,True,False);
   TerrainRect(0,286,639,321,True,False);
   TerrainRect(0,320,639,335,True,True);
   TerrainRect(440,264,458,285,True,True);
   Stock[0]:=20; Stock[1]:=20; Stock[6]:=8; Stock[7]:=8;
  End;
  5:Begin
   LevelName:='05 - Le dernier sourire';
   Hint:='Combinez bloqueur (4), parachute (2) et tunnelier (6).';
   SpawnX:=302; SpawnY:=62; ExitX:=58; ExitY:=332;
   Total:=20; Need:=15; TimeLeft:=240;
   TerrainRect(170,104,490,132,True,False);
   TerrainRect(0,332,639,365,True,False);
   TerrainRect(330,278,358,331,True,False);
   TerrainRect(0,364,639,375,True,True);
   Stock[1]:=24; Stock[0]:=24;
  End;
 End;
 Released:=0; Saved:=0; Lost:=0; Selected:=5;
 ReleaseTick:=15; ClockTick:=0; Anim:=0; HoverPerson:=0;
 Paused:=False; FastMode:=False; GameMode:=1;
 Notice:=''; NoticeTicks:=0; LastButtons:=0; NukeTicks:=0;
 FillChar(OldVisible,SizeOf(OldVisible),0); SceneDirty:=True;
End;

Function AliveCount: Integer;
Var J,N: Integer;
Begin
 N:=0; For J:=1 To MaxSmilings Do If People[J].Active Then Inc(N);
 AliveCount:=N;
End;

Procedure RemovePerson(Var P: TPerson; Rescue: Boolean);
Begin
 If Not P.Active Then Exit;
 P.Active:=False;
 If Rescue Then Inc(Saved) Else Inc(Lost);
End;

Function StopperAhead(Index: Integer): Boolean;
Var J: Integer;
Begin
 StopperAhead:=False;
 For J:=1 To Released Do
  If (J<>Index) And People[J].Active And (People[J].State=Block)
   And (Abs(People[J].Y-People[Index].Y)<12)
   And ((People[J].X-People[Index].X)*People[Index].Dir>0)
   And (Abs(People[J].X-People[Index].X)<=11) Then Begin
    StopperAhead:=True; Exit;
   End;
End;

Procedure StartFall(Var P: TPerson);
Begin P.State:=Fall; P.Drop:=0; End;

Procedure MoveWalker(Index: Integer);
Var NX,Step: Integer; Found: Boolean;
Begin
 With People[Index] Do Begin
  If Not Solid(X,Y+1) Then Begin StartFall(People[Index]); Exit; End;
  If StopperAhead(Index) Then Begin Dir:=-Dir; Exit; End;
  NX:=X+Dir; Found:=False; Step:=0;
  While (Step<=6) And Not Found Do Begin
   If Not Solid(NX,Y-1-Step) And Not Solid(NX,Y-9-Step)
    Then Found:=True Else Inc(Step);
  End;
  If Not Found Then Begin
   If CanClimb And (NX>3) And (NX<WorldW-4) Then State:=Climb
   Else Dir:=-Dir;
  End Else Begin X:=NX; Dec(Y,Step); End;
 End;
End;

Procedure UpdatePerson(Index: Integer);
Var NX,NY,J,Distance,Down: Integer; Hit,Material: Boolean;
Begin
 With People[Index] Do Begin
  If Not Active Then Exit;
  Inc(Age);
  If Bomb>0 Then Begin
   Dec(Bomb);
   If Bomb=0 Then Begin
    Crater(X,Y-6,23); State:=Explode; Work:=8; Exit;
   End;
  End;
  If State=Explode Then Begin
   Dec(Work); If Work<=0 Then RemovePerson(People[Index],False);
   Exit;
  End;
  If (Y>=WorldH-1) Or ((X>=WaterX1) And (X<=WaterX2)
   And (Y>=WaterY)) Then Begin
   RemovePerson(People[Index],False); Exit;
  End;
  If (Abs(X-ExitX)<12) And (Abs(Y-ExitY)<14) Then Begin
   RemovePerson(People[Index],True); Exit;
  End;
  NX:=X+Dir;
  Case State Of
   Walk:MoveWalker(Index);
   Fall,FloatDown:Begin
    If CanFloat And (Drop>18) Then State:=FloatDown;
    Down:=3; If State=FloatDown Then Down:=1;
    For J:=1 To Down Do If (State=Fall) Or (State=FloatDown) Then
     If Solid(X,Y+1) Then Begin
      If (Drop>62) And (State<>FloatDown) Then
       RemovePerson(People[Index],False)
      Else State:=Walk;
     End Else Begin Inc(Y); Inc(Drop); End;
   End;
   Climb:Begin
    If Solid(X+Dir*5,Y-11) Then Begin
     If Not Solid(X,Y-15) Then Dec(Y)
     Else Begin Dir:=-Dir; StartFall(People[Index]); End;
    End Else Begin
     If Not Solid(X+Dir*6,Y-12) Then Begin
      Inc(X,Dir*6); Dec(Y,11); State:=Walk;
     End Else Begin Dir:=-Dir; StartFall(People[Index]); End;
    End;
   End;
   Block:If Not Solid(X,Y+1) Then StartFall(People[Index]);
   Build:Begin
    Inc(Work);
    If Work>=5 Then Begin
     Work:=0;
     If HasSteel(X-4,Y-18,X+4,Y-12)
      Or Solid(X+Dir*8,Y-12) Then Begin
      State:=Walk; Dir:=-Dir;
     End Else Begin
      NX:=X+Dir*8;
      If Dir>0 Then TerrainRect(X-2,Y-1,NX+2,Y,True,False)
      Else TerrainRect(NX-2,Y-1,X+2,Y,True,False);
      X:=NX; Dec(Y,2); Inc(Steps);
      If (Steps>=12) Or (X<8) Or (X>WorldW-9) Then State:=Walk;
     End;
    End;
   End;
   Bash,Mine,Dig:Begin
    Inc(Work);
    If Work>=4 Then Begin
     Work:=0; Hit:=False; Material:=False;
     If State=Bash Then Begin
      NX:=X+Dir*9;
      If Dir>0 Then Begin Distance:=X+2; Down:=NX+4; End
      Else Begin Distance:=NX-4; Down:=X-2; End;
      Hit:=HasSteel(Distance,Y-14,Down,Y-1);
      For J:=Distance To Down Do
       If Solid(J,Y-8) Then Material:=True;
      If Not Hit And Material Then Begin
       TerrainRect(Distance,Y-14,Down,Y-1,False,False);
       Inc(X,Dir*3);
      End;
     End Else If State=Mine Then Begin
      NX:=X+Dir*4; NY:=Y+3;
      Hit:=HasSteel(NX-7,Y-10,NX+7,NY+2);
      Material:=Solid(NX,NY) Or Solid(NX,Y-4);
      If Not Hit Then Begin
       TerrainRect(NX-7,Y-13,NX+7,NY+2,False,False);
       X:=NX; Y:=NY;
      End;
     End Else Begin
      Hit:=HasSteel(X-6,Y,X+6,Y+3);
      Material:=Solid(X,Y+1);
      If Not Hit And Material Then Begin
       TerrainRect(X-6,Y,X+6,Y+3,False,False); Inc(Y,4);
      End;
     End;
     If Hit Or Not Material Then State:=Walk;
     If Not Solid(X,Y+1) And (State<>Mine) Then
      StartFall(People[Index]);
    End;
   End;
  End;
 End;
End;

Procedure AssignSkill(Index: Integer);
Var Accept: Boolean;
Begin
 If (Index<1) Or (Index>Released) Then Exit;
 If Not People[Index].Active Then Exit;
 If People[Index].State=Explode Then Exit;
 { Reprendre la marche ne consomme pas une nouvelle competence. }
 With People[Index] Do If State=Block Then Begin
  If (Selected=3) Or ((Selected=0) And CanClimb)
   Or ((Selected=1) And CanFloat) Then Begin
   State:=Walk; Work:=0; Steps:=0;
   MessageText('Le bloqueur reprend sa marche.'); Exit;
  End;
 End;
 If Stock[Selected]<=0 Then Begin
  MessageText('Reserve epuisee.'); Exit;
 End;
 Accept:=False;
 With People[Index] Do Begin
  If Not Active Or (State=Explode) Then Exit;
  Case Selected Of
   0:If Not CanClimb Then Begin CanClimb:=True; Accept:=True; End;
   1:If Not CanFloat Then Begin CanFloat:=True; Accept:=True; End;
   2:If Bomb=0 Then Begin Bomb:=100; Accept:=True; End;
   3:If (State=Walk) And Solid(X,Y+1) Then Begin
      State:=Block; Accept:=True;
     End;
   4..7:If ((State=Walk) Or (State=Block))
    And Solid(X,Y+1) Then Begin
    Case Selected Of 4:State:=Build; 5:State:=Bash;
     6:State:=Mine; 7:State:=Dig; End;
    Work:=0; Steps:=0; Accept:=True;
   End;
  End;
  If Accept And (State=Block) And (Selected<=1) Then State:=Walk;
 End;
 If Accept Then Dec(Stock[Selected])
 Else MessageText('Cette competence ne peut pas etre attribuee ici.');
End;

Procedure Tick;
Var J: Integer;
Begin
 Inc(Anim); If Anim>30000 Then Anim:=0;
 If NoticeTicks>0 Then Dec(NoticeTicks);
 If NukeTicks>0 Then Dec(NukeTicks);
 Inc(ClockTick);
 If ClockTick=20 Then Begin Dec(TimeLeft); ClockTick:=0; End;
 Dec(ReleaseTick);
 If (Released<Total) And (ReleaseTick<=0) Then Begin
  Inc(Released);
  With People[Released] Do Begin
   FillChar(People[Released],SizeOf(TPerson),0);
   Active:=True; X:=SpawnX; Y:=SpawnY; Dir:=1; State:=Fall;
  End;
  ReleaseTick:=Rate;
 End;
 For J:=1 To Released Do UpdatePerson(J);
 If (TimeLeft<=0) Or ((Released=Total) And (AliveCount=0)) Then
  GameMode:=2;
End;

Function TerrainColor(X,Y: Integer): Integer;
Begin
 TerrainColor:=-1;
 If Not BitAt(Ground,X*2,Y*2) Then Exit;
 If BitAt(Steel,X*2,Y*2) Then Begin
  TerrainColor:=DarkGray;
  If (Y Mod 6=0) Or (X Mod 12=0) Then TerrainColor:=LightGray;
 End Else Begin
  TerrainColor:=Brown;
  If Not BitAt(Ground,X*2,Y*2-2) Then TerrainColor:=LightRed
  Else If (X*7+Y*11) Mod 29=0 Then TerrainColor:=DarkGray;
 End;
End;

Procedure DrawTerrain;
Var X,Y,Start,C,Previous: Integer;
Begin
 For Y:=0 To MapH-1 Do Begin
  Start:=0; Previous:=-1;
  For X:=0 To MapW Do Begin
   C:=-1;
   If X<MapW Then C:=TerrainColor(X,Y);
   If C<>Previous Then Begin
    If Previous>=0 Then Rect(Start*2,Y*2,X*2-1,Y*2+1,Previous);
    Start:=X; Previous:=C;
   End;
  End;
 End;
End;

Procedure RestorePersonArea(X,Y: Integer);
Var X1,Y1,X2,Y2,A,B,C: Integer;
Begin
 X1:=(X-27) Div 2; X2:=(X+27) Div 2;
 Y1:=(Y-36) Div 2; Y2:=(Y+25) Div 2;
 If X1<0 Then X1:=0; If X2>=MapW Then X2:=MapW-1;
 If Y1<9 Then Y1:=9; If Y2>=MapH Then Y2:=MapH-1;
 Rect(X1*2,Y1*2,X2*2+1,Y2*2+1,Black);
 For B:=Y1 To Y2 Do For A:=X1 To X2 Do Begin
  C:=TerrainColor(A,B);
  If C>=0 Then Rect(A*2,B*2,A*2+1,B*2+1,C);
 End;
End;

Procedure DrawSmile(X,Y,Dir,Pose,Phase: Integer);
Var Feet: Integer;
Begin
 Feet:=2; If Phase Mod 8<4 Then Feet:=4;
 SetColor(Yellow); SetFillStyle(SolidFill,Yellow);
 FillEllipse(X,Y-8,5,5);
 SetColor(Black); PutPixel(X-2,Y-9,Black);
 PutPixel(X+2,Y-9,Black); Arc(X,Y-8,210,330,3);
 SetColor(Yellow); Line(X,Y-3,X,Y);
 Line(X,Y,X-Feet,Y+2); Line(X,Y,X+Feet,Y+2);
 If Pose=Block Then Begin
  Line(X-1,Y-2,X-9,Y-5); Line(X+1,Y-2,X+9,Y-5);
 End Else Begin
  Line(X-1,Y-2,X-6,Y); Line(X+1,Y-2,X+6,Y-3);
 End;
 If Pose=Build Then Begin
  SetColor(LightCyan); Line(X-5,Y-12,X+5,Y-12);
  Rect(X-3,Y-15,X+3,Y-13,LightCyan);
  Rect(X+Dir*6-2,Y-3,X+Dir*6+2,Y,LightRed);
 End;
 If (Pose=Bash) Or (Pose=Mine) Or (Pose=Dig) Then Begin
  SetColor(White); Line(X+Dir*4,Y-4,X+Dir*10,Y-12);
  Line(X+Dir*6,Y-13,X+Dir*12,Y-10);
 End;
 If Pose=Climb Then Begin
  SetColor(Yellow); Line(X,Y-2,X+Dir*6,Y-11);
 End;
 If Pose=FloatDown Then Begin
  SetColor(White); Arc(X,Y-20,0,180,13);
  Line(X-13,Y-20,X-5,Y-5); Line(X+13,Y-20,X+5,Y-5);
  Line(X-13,Y-20,X+13,Y-20);
 End;
End;

Procedure DrawPerson(Index: Integer);
Var R: Integer;
Begin
 With People[Index] Do If Active Then Begin
  If State=Explode Then Begin
   R:=(9-Work)*3;
   SetColor(Yellow); Circle(X,Y-6,R);
   SetColor(LightRed); Circle(X,Y-6,R Div 2+1);
  End Else Begin
   DrawSmile(X,Y,Dir,State,Age);
   If Bomb>0 Then TextAt(X-3,Y-25,White,Num((Bomb+19) Div 20));
   If CanClimb Then PutPixel(X-4,Y-14,LightGreen);
   If CanFloat Then PutPixel(X+4,Y-14,White);
   If Index=HoverPerson Then Begin
    SetColor(White); Rectangle(X-8,Y-17,X+8,Y+4);
   End;
  End;
 End;
End;

Procedure DrawSkill(X,Y,K: Integer);
Begin
 DrawSmile(X+24,Y+25,1,Walk,0); SetColor(White);
 Case K Of
  0:Begin Line(X+34,Y+6,X+34,Y+29);
    Line(X+29,Y+10,X+34,Y+8); End;
  1:Begin Arc(X+24,Y+9,0,180,14);
    Line(X+10,Y+9,X+20,Y+18);
    Line(X+38,Y+9,X+28,Y+18); End;
  2:Begin SetFillStyle(SolidFill,DarkGray);
    FillEllipse(X+36,Y+18,6,6); Line(X+36,Y+12,X+39,Y+7);
    PutPixel(X+39,Y+6,Yellow); End;
  3:Begin Line(X+10,Y+19,X+38,Y+19);
    Line(X+10,Y+19,X+13,Y+16);
    Line(X+38,Y+19,X+35,Y+16); End;
  4:Begin Rect(X+29,Y+25,X+40,Y+28,LightRed);
    Rect(X+36,Y+21,X+45,Y+24,LightRed); End;
  5:Begin Line(X+30,Y+19,X+43,Y+13);
    Line(X+39,Y+10,X+44,Y+18); End;
  6:Begin Line(X+30,Y+21,X+42,Y+29);
    Line(X+37,Y+28,X+45,Y+26); End;
  7:Begin Line(X+33,Y+15,X+33,Y+29);
    Rect(X+30,Y+27,X+36,Y+31,LightGray); End;
 End;
End;

Procedure SmallButton(X,Y,W: Integer; S: String; OnState: Boolean);
Var C: Integer;
Begin
 C:=DarkGray; If OnState Then C:=Blue;
 Rect(X,Y,X+W-2,Y+23,C); SetColor(LightGray);
 Rectangle(X,Y,X+W-2,Y+23); TextAt(X+5,Y+8,White,S);
End;

Procedure DrawHUD;
Var J,X,C: Integer; S: String;
Begin
 Rect(0,384,639,479,Black); SetColor(LightGray);
 Line(0,384,639,384);
 TextAt(6,390,Yellow,'SAUVES '+Num(Saved)+'/'+Num(Total));
 TextAt(151,390,White,'OBJECTIF '+Num(Need));
 TextAt(285,390,LightCyan,'DEHORS '+Num(AliveCount));
 S:=Num(TimeLeft Div 60)+':';
 If TimeLeft Mod 60<10 Then S:=S+'0'; S:=S+Num(TimeLeft Mod 60);
 TextAt(414,390,White,'TEMPS '+S);
 TextAt(550,390,LightRed,'PERDUS '+Num(Lost));
 S:=Hint;
 If NoticeTicks>0 Then S:=Notice;
 TextAt(6,403,White,Copy(S,1,78));
 For J:=0 To 7 Do Begin
  X:=J*52; C:=DarkGray; If Selected=J Then C:=Blue;
  Rect(X+2,417,X+51,477,C); SetColor(LightGray);
  Rectangle(X+2,417,X+51,477);
  DrawSkill(X+2,419,J);
  TextAt(X+7,460,Yellow,Num(J+1)+':'+Num(Stock[J]));
 End;
 SmallButton(424,419,68,'PAUSE',Paused);
 SmallButton(495,419,68,'VITE',FastMode);
 SmallButton(566,419,72,'AIDE',False);
 SmallButton(424,450,34,'-',False);
 TextAt(462,459,White,Num(100-Rate));
 SmallButton(493,450,34,'+',False);
 SmallButton(530,450,74,'REJOUER',False);
 SmallButton(606,450,32,'!',NukeTicks>0);
End;

Procedure DrawScene;
Var J,X,Y: Integer;
Begin
 HideMouse;
 If SceneDirty Then Begin
 Rect(0,0,639,383,Black);
 { Decorative cave lights stay behind the collision terrain. }
 For J:=0 To 15 Do Begin
  X:=J*43+9; Y:=30+(J*17 Mod 42);
  SetColor(DarkGray); Line(X,20,X+12,Y);
  Line(X+12,Y,X+21,20);
 End;
 DrawTerrain;
 SceneDirty:=False;
 End Else
  For J:=1 To MaxSmilings Do If OldVisible[J] Then
   RestorePersonArea(OldX[J],OldY[J]);
 If WaterX2>=WaterX1 Then Begin
  Rect(WaterX1,WaterY,WaterX2,383,Green);
  SetColor(LightGreen);
  For J:=WaterX1 To WaterX2 Do
   If (J+Anim) Mod 20<10 Then PutPixel(J,WaterY-1,LightGreen);
 End;
 { Entrance trapdoor. }
 Rect(SpawnX-13,SpawnY-26,SpawnX+13,SpawnY-8,Brown);
 SetColor(LightGray);
 Rectangle(SpawnX-13,SpawnY-26,SpawnX+13,SpawnY-8);
 Line(SpawnX-9,SpawnY-21,SpawnX+9,SpawnY-21);
 TextAt(SpawnX-12,SpawnY-36,Yellow,'IN');
 { Exit portal has a visible door at ground height. }
 Rect(ExitX-13,ExitY-30,ExitX+13,ExitY-1,DarkGray);
 SetColor(White); Rectangle(ExitX-13,ExitY-30,ExitX+13,ExitY-1);
 SetColor(Yellow); Arc(ExitX,ExitY-14,0,180,10);
 Rect(ExitX-9,ExitY-14,ExitX+9,ExitY-1,Yellow);
 TextAt(ExitX-16,ExitY-42,LightGreen,'EXIT');
 For J:=1 To Released Do Begin
  DrawPerson(J); OldVisible[J]:=People[J].Active;
  OldX[J]:=People[J].X; OldY[J]:=People[J].Y;
 End;
 Rect(0,0,639,17,Blue); TextAt(6,5,White,'Les Smilings - '+LevelName);
 If Paused Then TextAt(510,5,Yellow,'PAUSE');
 DrawHUD; ShowMouse;
End;

Procedure Panel(Title: String);
Begin
 HideMouse; Rect(46,65,594,343,DarkGray);
 SetColor(White); Rectangle(46,65,594,343);
 Rect(47,66,593,91,Blue); TextAt(62,76,Yellow,Title);
End;

Procedure DrawHelp;
Begin
 DrawScene; Panel('LES SMILINGS - COMMENT JOUER');
 TextAt(62,106,White,'Sauvez le quota indique avant la fin du temps.');
 TextAt(62,126,White,'Les Smilings marchent seuls et tournent aux murs.');
 TextAt(62,146,White,'Cliquez une competence, puis un personnage.');
 TextAt(62,166,Yellow,'1 Grimpeur   2 Parachutiste   3 Bombe (5 secondes)');
 TextAt(62,186,Yellow,'4 Bloqueur   5 Constructeur   6 Tunnelier');
 TextAt(62,206,Yellow,'7 Mineur     8 Creuseur');
 TextAt(62,226,White,'Chute de plus de 62 pixels : danger sans parachute.');
 TextAt(62,246,White,'Acier gris : indestructible. Eau verte : danger.');
 TextAt(62,266,White,'P pause, F vite, +/- debit, R rejouer, N evacuation.');
 TextAt(62,286,White,'Bloqueur : recliquer avec 4 pour reprendre la marche.');
 TextAt(62,316,LightGreen,'ENTREE ou clic : jouer. ECHAP : quitter le jeu.');
 ShowMouse;
End;

Procedure DrawEnd;
Var Won: Boolean;
Begin
 DrawScene; Won:=Saved>=Need;
 If Won Then Panel('MISSION REUSSIE !')
 Else Panel('PAS ASSEZ DE SMILINGS SAUVES');
 DrawSmile(320,145,1,Block,0);
 TextAt(92,174,Yellow,'Sauves : '+Num(Saved)+' sur '+Num(Total));
 TextAt(92,200,White,'Objectif : '+Num(Need)+' personnages.');
 If Won And (Level=LevelCount) Then
  TextAt(92,232,LightGreen,'Bravo ! Les cinq niveaux sont termines.')
 Else If Won Then
  TextAt(92,232,LightGreen,'ENTREE / N / clic : niveau suivant.');
 TextAt(92,262,White,'R : recommencer ce niveau.');
 TextAt(92,292,White,'ECHAP : quitter.');
 If Not Won Then TextAt(92,318,Yellow,'ENTREE / clic : retenter sa chance.');
 ShowMouse;
End;

Function PersonAt(X,Y: Integer): Integer;
Var J,Best,D: Integer;
Begin
 PersonAt:=0; Best:=30000;
 For J:=1 To Released Do If People[J].Active Then Begin
  D:=Abs(People[J].X-X)+Abs(People[J].Y-7-Y);
  If (D<Best) And (Abs(People[J].X-X)<=10)
   And (Abs(People[J].Y-7-Y)<=15) Then Begin
   Best:=D; PersonAt:=J;
  End;
 End;
End;

Procedure NextOrRetry;
Begin
 If (Saved>=Need) And (Level<LevelCount) Then SetupLevel(Level+1)
 Else SetupLevel(Level);
End;

Procedure RequestNuke;
Var J: Integer;
Begin
 If NukeTicks=0 Then Begin
  NukeTicks:=60;
  MessageText('Appuyez encore sur N ou ! pour evacuer tout le monde.');
 End Else Begin
  Inc(Lost,Total-Released); Released:=Total;
  For J:=1 To Released Do If People[J].Active Then
   If People[J].Bomb=0 Then People[J].Bomb:=100+J Mod 5*4;
  NukeTicks:=0; Paused:=False;
 End;
End;

Procedure HandleClick(X,Y: Integer);
Begin
 If GameMode=0 Then Begin GameMode:=1; Exit; End;
 If GameMode=2 Then Begin NextOrRetry; Exit; End;
 If Y<384 Then Begin AssignSkill(PersonAt(X,Y)); Exit; End;
 If (Y>=417) And (X<416) Then Begin
  Selected:=X Div 52; MessageText(SkillNames[Selected]); Exit;
 End;
 If (Y>=419) And (Y<=442) Then Begin
  If (X>=424) And (X<492) Then Paused:=Not Paused;
  If (X>=495) And (X<563) Then FastMode:=Not FastMode;
  If X>=566 Then GameMode:=0;
 End;
 If (Y>=450) And (Y<=473) Then Begin
  If (X>=424) And (X<458) And (Rate<70) Then Inc(Rate,3);
  If (X>=493) And (X<527) And (Rate>7) Then Dec(Rate,3);
  If (X>=530) And (X<604) Then SetupLevel(Level);
  If X>=606 Then RequestNuke;
 End;
End;

Procedure HandleKey;
Var K: Char;
Begin
 K:=ReadKey;
 If K=#0 Then Begin
  K:=ReadKey; If Ord(K)=59 Then GameMode:=0; Exit;
 End;
 If K=#27 Then Begin QuitGame:=True; Exit; End;
 If (K='r') Or (K='R') Then Begin SetupLevel(Level); Exit; End;
 If GameMode=0 Then Begin
  If (K=#13) Or (K=' ') Then GameMode:=1;
  Exit;
 End;
 If GameMode=2 Then Begin
  If (K=#13) Or (K='n') Or (K='N') Then NextOrRetry;
  Exit;
 End;
 If K In ['1'..'8'] Then Begin
  Selected:=Ord(K)-Ord('1'); MessageText(SkillNames[Selected]);
 End;
 If (K='p') Or (K='P') Or (K=' ') Then Paused:=Not Paused;
 If (K='f') Or (K='F') Then FastMode:=Not FastMode;
 If (K='+') And (Rate>7) Then Dec(Rate,3);
 If (K='-') And (Rate<70) Then Inc(Rate,3);
 If (K='h') Or (K='H') Then GameMode:=0;
 If (K='n') Or (K='N') Then RequestNuke;
End;

Procedure RunGame;
Var MX,MY,MB,T: LongInt; J,Steps,OldMode,DrawnMode: Integer;
Begin
 InitializeGraphics; MouseOK:=MouseDriverFound; ShowMouse;
 SetupLevel(1); GameMode:=0; QuitGame:=False;
 DrawnMode:=-1;
 Repeat
  T:=NowCS;
  If KeyPressed Then HandleKey;
  GetMouseState(MX,MY,MB); HoverPerson:=PersonAt(MX,MY);
  If ((MB And 1)<>0) And ((LastButtons And 1)=0) Then
   HandleClick(MX,MY);
  LastButtons:=MB; OldMode:=GameMode;
  If (GameMode=1) And Not Paused Then Begin
   Steps:=1; If FastMode Then Steps:=3;
   For J:=1 To Steps Do If GameMode=1 Then Tick;
  End;
  If (GameMode=1) Or (GameMode<>DrawnMode) Then Begin
   If GameMode<>DrawnMode Then SceneDirty:=True;
   Case GameMode Of
    0:DrawHelp; 1:DrawScene; 2:DrawEnd;
   End;
   DrawnMode:=GameMode;
  End;
  If (OldMode=1) And (GameMode=2) Then Begin
   While KeyPressed Do ReadKey;
  End;
  While Since(T)<5 Do Delay(1);
 Until QuitGame;
 HideMouse; CloseGraph;
End;

Begin
 RunGame;
End.
