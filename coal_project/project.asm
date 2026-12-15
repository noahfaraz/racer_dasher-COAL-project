INCLUDE Irvine32.inc
INCLUDELIB winmm.lib          ; Windows MP3 playback; no project-setting changes needed

; Replace a completed temporary score file without truncating the old record first.
MoveFileExA PROTO STDCALL, oldPath:PTR BYTE, newPath:PTR BYTE, moveFlags:DWORD
GetFileSize PROTO STDCALL, fileHandle:DWORD, highSize:PTR DWORD

; Windows audio/thread functions missing from this older Irvine include.
mciSendStringA PROTO STDCALL, commandText:PTR BYTE, resultText:PTR BYTE, resultBytes:DWORD, callbackWindow:DWORD
CreateEventA PROTO STDCALL, attributes:DWORD, manualReset:DWORD, initialState:DWORD, eventName:DWORD
SetEvent PROTO STDCALL, eventHandle:DWORD
WaitForSingleObject PROTO STDCALL, objectHandle:DWORD, timeoutMs:DWORD
CreateThread PROTO STDCALL, attributes:DWORD, stackBytes:DWORD, entryPoint:DWORD, threadArgument:DWORD, threadFlags:DWORD, idAddress:DWORD
SoundWorker PROTO STDCALL, unused:DWORD

; EQU gives a name to a fixed number. Drawing and movement use the SAME limits.
; Cars use a centre X and a bottom Y. Their full shape must fit on the road.
CAR_HALF_WIDTH EQU 2          ; five columns: centre minus 2 .. centre plus 2
CAR_HEIGHT EQU 4
CAR_SPAN EQU (CAR_HEIGHT - 1) * 2 ; six world units from rear to front
PICKUP_REACH EQU CAR_HALF_WIDTH + 1 ; car half-width plus pickup half-width
MAX_ROAD_WIDTH EQU 42          ; buffers hold the wider Level 1 road
LEVEL1_LAP_DISTANCE EQU 350
LEVEL2_LAP_DISTANCE EQU 450
RACE_LAPS EQU 3
MAX_COINS EQU 14 * RACE_LAPS
MAX_BARRIERS EQU 6 * RACE_LAPS
MAX_BOOSTERS EQU 4 * RACE_LAPS
COIN_POINTS EQU 10
LAP_POINTS EQU 50
CAR_HIT_POINTS EQU 15
BARRIER_HIT_POINTS EQU 10
BOUNDARY_HIT_POINTS EQU 5
ARRIVAL_SCALE EQU 12           ; divisible by steps 1,2,3,4 for exact arrival comparisons
HIT_DURATION_MS EQU 2000       ; match the attached rubric's approximate two-second slowdown
BOOST_DURATION_MS EQU 3000     ; three seconds for every car
USERNAME_BYTES EQU 20           ; 19 characters plus the zero terminator
USER_RECORD_BYTES EQU USERNAME_BYTES + 4 ; name followed by a DWORD best score
MAX_USERS EQU 1000
USER_PAGE_SIZE EQU 10
USER_FILE_MAGIC EQU 31555352h   ; 'RSU1': named-user score file, version 1
BOOSTER_RESPAWN_MS EQU 10000   ; ten seconds after a pickup is collected
FIREWORK_MIN_FRAMES EQU 24      ; show at least ~2 seconds, even if all finish together

; One-shot effects use the queue. Looped tracks follow the current screen/boost state.
SOUND_COIN EQU 0
SOUND_CRASH EQU 1
SOUND_QUEUE_SIZE EQU 16
AUDIO_SILENT EQU 0
AUDIO_MENU EQU 1
AUDIO_RACE EQU 2
AUDIO_RESULTS EQU 3           ; engine stops, but the final clip can finish playing
AUDIO_FILE_COUNT EQU 7
ENDING_WARNING_UNITS EQU 5

; READING GUIDE
; Start with main. Everything before gameLoop runs once; the loop repeats.
; Then follow a CALL to the named procedure below. RET returns to its caller.
; A procedure's position in this file does not decide when it runs.
;
; Common Irvine inputs:
;   Gotoxy: DL = column, DH = row. WriteString: EDX = string address.
;   WriteChar: AL = character. SetTextColor: EAX = text + background*16.
;   Delay: EAX = milliseconds. RandomRange: EAX = range, then random result.
; EAX includes AL; EDX includes DH/DL, so reusing the full register replaces them.
; The comments explain the current behavior; follow main and then its calls.
;
; STACK PARAMETER RULE FOR OUR GAME PROCEDURES:
; PUSH arguments right to left, then CALL. Each argument occupies four bytes.
; Named PROC parameters use MASM's EBP stack frame. USES saves/restores registers
; with PUSH/POP. RET n removes the argument bytes, without changing carry/zero flags.
; DrawAsciiRows shows the equivalent frame and PUSH/POP instructions explicitly.
; Procedures with no arguments use shared race state. Irvine/Windows routines keep
; their documented calling conventions. Return values still use EAX/EBX or flags.


; ======================================================================
; DATA: VALUES REMEMBERED BETWEEN GAME-LOOP UPDATES
; ======================================================================

.data

; --- Your MP3 files ---
; Commands quote the FULL path, including the space in "constant _race_car.mp3".
; MCI gives each file its own alias, so pickups/crashes can play over the engine.
audioOpenMenu BYTE 'open "C:\Users\hp\Desktop\Univerisity\Sem 5\coal lab\project\coal_project\coal_sounds\menu.mp3" type mpegvideo alias rdMenu',0
audioOpenEngine BYTE 'open "C:\Users\hp\Desktop\Univerisity\Sem 5\coal lab\project\coal_project\coal_sounds\constant _race_car.mp3" type mpegvideo alias rdEngine',0
audioOpenCoin BYTE 'open "C:\Users\hp\Desktop\Univerisity\Sem 5\coal lab\project\coal_project\coal_sounds\coin_pick.mp3" type mpegvideo alias rdCoin',0
audioOpenCrash BYTE 'open "C:\Users\hp\Desktop\Univerisity\Sem 5\coal lab\project\coal_project\coal_sounds\crash.mp3" type mpegvideo alias rdCrash',0
audioOpenBoost BYTE 'open "C:\Users\hp\Desktop\Univerisity\Sem 5\coal lab\project\coal_project\coal_sounds\speed_boost.mp3" type mpegvideo alias rdBoost',0
audioOpenEnding BYTE 'open "C:\Users\hp\Desktop\Univerisity\Sem 5\coal lab\project\coal_project\coal_sounds\ending_final.mp3" type mpegvideo alias rdEnding',0
audioOpenEnding2 BYTE 'open "C:\Users\hp\Desktop\Univerisity\Sem 5\coal lab\project\coal_project\coal_sounds\lvl2_ending_final.mp3" type mpegvideo alias rdEnding2',0
audioOpenCommands DWORD OFFSET audioOpenMenu,OFFSET audioOpenEngine,OFFSET audioOpenCoin,OFFSET audioOpenCrash,OFFSET audioOpenBoost,OFFSET audioOpenEnding,OFFSET audioOpenEnding2

; Volumes range from 0 (silent) to 1000 (full). Keep engine lower than effects.
audioVolumeMenu BYTE "setaudio rdMenu volume to 650",0
audioVolumeEngine BYTE "setaudio rdEngine volume to 300",0
audioVolumeCoin BYTE "setaudio rdCoin volume to 1000",0
audioVolumeCrash BYTE "setaudio rdCrash volume to 1000",0
audioVolumeBoost BYTE "setaudio rdBoost volume to 700",0
audioVolumeEnding BYTE "setaudio rdEnding volume to 850",0
audioVolumeEnding2 BYTE "setaudio rdEnding2 volume to 850",0
audioVolumeCommands DWORD OFFSET audioVolumeMenu,OFFSET audioVolumeEngine,OFFSET audioVolumeCoin,OFFSET audioVolumeCrash,OFFSET audioVolumeBoost,OFFSET audioVolumeEnding,OFFSET audioVolumeEnding2

; "repeat" loops music/engine/boost. No "wait": never wait for a clip to finish.
audioPlayMenu BYTE "play rdMenu from 0 repeat",0
audioPlayEngine BYTE "play rdEngine from 0 repeat",0
audioPlayBoost BYTE "play rdBoost from 0 repeat",0
audioPlayCoin BYTE "play rdCoin from 0",0
audioPlayCrash BYTE "play rdCrash from 0",0
audioPlayEnding BYTE "play rdEnding from 0",0 ; once, not a repeating track
audioPauseEnding BYTE "pause rdEnding",0
audioResumeEnding BYTE "resume rdEnding",0
audioStopEnding BYTE "stop rdEnding",0
audioPlayEnding2 BYTE "play rdEnding2 from 0",0
audioPauseEnding2 BYTE "pause rdEnding2",0
audioResumeEnding2 BYTE "resume rdEnding2",0
audioStopEnding2 BYTE "stop rdEnding2",0
; Index 0 = Level 1, index 1 = Level 2. Each clip is a one-shot.
audioEndingPlayCommands DWORD OFFSET audioPlayEnding,OFFSET audioPlayEnding2
audioEndingPauseCommands DWORD OFFSET audioPauseEnding,OFFSET audioPauseEnding2
audioEndingResumeCommands DWORD OFFSET audioResumeEnding,OFFSET audioResumeEnding2
audioEndingStopCommands DWORD OFFSET audioStopEnding,OFFSET audioStopEnding2
audioCueCommands DWORD OFFSET audioPlayCoin,OFFSET audioPlayCrash
audioStopMenu BYTE "stop rdMenu",0
audioStopEngine BYTE "stop rdEngine",0
audioStopBoost BYTE "stop rdBoost",0
audioStopCoin BYTE "stop rdCoin",0
audioStopCrash BYTE "stop rdCrash",0
; Ending is handled separately, so Results does not cut its playback short.
audioStopCommands DWORD OFFSET audioStopMenu,OFFSET audioStopEngine,OFFSET audioStopBoost,OFFSET audioStopCoin,OFFSET audioStopCrash
audioCloseMenu BYTE "close rdMenu",0
audioCloseEngine BYTE "close rdEngine",0
audioCloseCoin BYTE "close rdCoin",0
audioCloseCrash BYTE "close rdCrash",0
audioCloseBoost BYTE "close rdBoost",0
audioCloseEnding BYTE "close rdEnding",0
audioCloseEnding2 BYTE "close rdEnding2",0
audioCloseCommands DWORD OFFSET audioCloseMenu,OFFSET audioCloseEngine,OFFSET audioCloseCoin,OFFSET audioCloseCrash,OFFSET audioCloseBoost,OFFSET audioCloseEnding,OFFSET audioCloseEnding2

; Keep audio OUTSIDE raceStateStart/raceStateEnd: ResetRace must not erase
; values the worker is using. Only the worker sends MCI commands.
ALIGN 4
soundQueue DWORD SOUND_QUEUE_SIZE DUP(0)
soundRead DWORD 0
soundWrite DWORD 0
soundStop DWORD 0
soundEvent DWORD 0
soundThread DWORD 0
audioModeWanted DWORD AUDIO_SILENT ; game writes the desired state
audioBoostWanted DWORD 0
audioModePlaying DWORD -1         ; only the worker changes the playing state
audioBoostPlaying DWORD 0
audioEndingWanted DWORD 0         ; game sets this ONCE near the final finish
audioEndingStarted DWORD 0        ; worker has already started this race's clip
audioEndingPaused DWORD 0
audioEndingTrack DWORD 0          ; worker remembers the alias it started
audioLastError DWORD 0            ; last nonzero MCI error, useful if a file cannot open

; Pause is an overlay: the track stays behind this 48-column box.
pauseBoxRow1 BYTE "+----------------------------------------------+",0
pauseBoxRow2 BYTE "|                    PAUSED                    |",0
pauseBoxRow3 BYTE "|                                              |",0
pauseBoxRow4 BYTE "|                P / 1 : Resume                |",0
pauseBoxRow5 BYTE "|            X / 2 : Quit to Start             |",0
pauseBoxRow6 BYTE "|                                              |",0
pauseBoxRow7 BYTE "+----------------------------------------------+",0
pauseBoxRows DWORD OFFSET pauseBoxRow1, OFFSET pauseBoxRow2, OFFSET pauseBoxRow3, OFFSET pauseBoxRow4, OFFSET pauseBoxRow5, OFFSET pauseBoxRow6, OFFSET pauseBoxRow7


; ======================================================================
; START SCREEN: STATIC ASCII ART AND MENU TEXT (never cleared by ResetRace)
; ======================================================================
titleRow1 BYTE "####    ###    ####  #####  ####      ####    ###    ####  #   #  #####  ####",0
titleRow2 BYTE "#   #  #   #  #      #      #   #     #   #  #   #  #      #   #  #      #   #",0
titleRow3 BYTE "####   #####  #      ####   ####      #   #  #####   ###   #####  ####   ####",0
titleRow4 BYTE "# #    #   #  #      #      # #       #   #  #   #      #  #   #  #      # #",0
titleRow5 BYTE "#  ##  #   #   ####  #####  #  ##     ####   #   #  ####   #   #  #####  #  ##",0
titleRows DWORD OFFSET titleRow1, OFFSET titleRow2, OFFSET titleRow3, OFFSET titleRow4, OFFSET titleRow5

carArtRow1 BYTE "              _______________________",0
carArtRow2 BYTE "             /________________________\",0
carArtRow3 BYTE "       [####]        /     \        [####]",0
carArtRow4 BYTE "       [####]-------/_______\-------[####]",0
carArtRow5 BYTE "                    |  ___  |",0
carArtRow6 BYTE "                    | /   \ |",0
carArtRow7 BYTE "                    | \___/ |",0
carArtRow8 BYTE "       [####]-------|       |-------[####]",0
carArtRow9 BYTE "       [####]        \     /        [####]",0
carArtRow10 BYTE "                      \___/",0
carArtRow11 BYTE "              _________|_|_________",0
carArtRow12 BYTE "             /_____________________\",0
carArtRows DWORD OFFSET carArtRow1, OFFSET carArtRow2, OFFSET carArtRow3, OFFSET carArtRow4, OFFSET carArtRow5, OFFSET carArtRow6, OFFSET carArtRow7, OFFSET carArtRow8, OFFSET carArtRow9, OFFSET carArtRow10, OFFSET carArtRow11, OFFSET carArtRow12

menuTagline BYTE "THREE LAPS. TWO LEVELS. ONE WINNER.",0
menuPlay BYTE "[1]  PLAY GAME",0
menuInstructions BYTE "[2]  INSTRUCTIONS",0
menuHighScores BYTE "[3]  HIGH SCORES",0
menuOptions DWORD OFFSET menuPlay, OFFSET menuInstructions, OFFSET menuHighScores
menuQuit BYTE "X - QUIT",0
menuBest BYTE "BEST: ",0
menuNoRecord BYTE "0 - no completed races yet",0
menuScoreSeparator BYTE " - ",0
menuBack BYTE "Press any key to return to the Start screen.",0
menuTire BYTE "[####]",0
menuTireRows BYTE 11,12,16,17
instructionRow1 BYTE "HOW TO PLAY",0
instructionRow2 BYTE 0
instructionRow3 BYTE "A / D : steer left / right.  W / S : move forward / backward.",0
instructionRow4 BYTE "P: pause/resume. X: leave the race and return to Start.",0
instructionRow5 BYTE 0
instructionRow6 BYTE "Finish 3 laps: Level 1 = 350 units/lap; Level 2 = 450 units/lap.",0
instructionRow7 BYTE "Level 1: grassy road and fixed CPU lanes.",0
instructionRow8 BYTE "Level 2: narrower desert road, more objects and CPU lane changes.",0
instructionRow9 BYTE 0
instructionRow10 BYTE "Green ($): +10 points. Orange [B]: 3s boost; boosts return after 10s.",0
instructionRow11 BYTE "Hits: car -15, barrier -10, road limit -5; scores never go below 0.",0
instructionRow12 BYTE "Each new hit stops the affected car for two seconds.",0
instructionRow13 BYTE 0
instructionRow14 BYTE "Each completed lap: +50 points.",0
instructionRow15 BYTE "Finish bonuses, 1st to 5th: +200 / +150 / +100 / +50 / 0.",0
instructionRow16 BYTE "Results: N = next level (after Level 1), R = race again, X = menu.",0
instructionRows DWORD OFFSET instructionRow1, OFFSET instructionRow2, OFFSET instructionRow3, OFFSET instructionRow4, OFFSET instructionRow5, OFFSET instructionRow6, OFFSET instructionRow7, OFFSET instructionRow8, OFFSET instructionRow9, OFFSET instructionRow10, OFFSET instructionRow11, OFFSET instructionRow12, OFFSET instructionRow13, OFFSET instructionRow14, OFFSET instructionRow15, OFFSET instructionRow16



; --- Level behavior ---
currentLevel BYTE 1            ; start in Level 1; 2 enables CPU sideways steering
strLevel BYTE "LEVEL: ",0
; ConfigureLevel selects these settings; drawing/movement share the same limits.
lapDistance DWORD LEVEL1_LAP_DISTANCE ; selected by ConfigureLevel
raceDistance DWORD LEVEL1_LAP_DISTANCE * RACE_LAPS
roadLeft DWORD 39
roadRight DWORD 80
roadWidth DWORD 42
coinsPerLap DWORD 8
coinCount DWORD 24
barriersPerLap DWORD 3
barrierCount DWORD 9
boostersPerLap DWORD 2
boosterCount DWORD 6
barrierFirst DWORD 88
barrierSpacing DWORD 86
boosterFirst DWORD 124
boosterSpacing DWORD 174
pickupFirst DWORD 45
pickupColumns DWORD 7
terrainBackground DWORD green * 16
laneColumns BYTE 49,60,70
level1StartX BYTE 45,50,70,75
level2StartX BYTE 50,55,65,70
fullShoulder BYTE 120 DUP(" "),0
treeArt BYTE " ^ ",0,"/|\",0," | ",0
cactusArt BYTE "\|/",0," | ",0,"_|_",0
rockArt BYTE "ooo",0
; Three rows per decoration; each row ends with zero for WriteString.
flowerArt BYTE " * * ",0,"  |  ",0," /|\ ",0
flowerRows DWORD OFFSET flowerArt,OFFSET flowerArt + 6,OFFSET flowerArt + 12
skullArt BYTE " /^^\ ",0,"(o  o)",0," \==/ ",0
skullRows DWORD OFFSET skullArt,OFFSET skullArt + 7,OFFSET skullArt + 14

; Small top-down cars: front wing, front tyres, cockpit, rear tyres/wing.
carRow1 BYTE "--^--",0
carRow2 BYTE "O/|\O",0
carRow3 BYTE " |#| ",0
carRow4 BYTE "O===O",0
carRows DWORD OFFSET carRow1,OFFSET carRow2,OFFSET carRow3,OFFSET carRow4
carBlank BYTE "     ",0
coinArt BYTE " $ ",0,"$",0
boostArt BYTE "/^\",0,"[B]",0
pickupBlank BYTE "   ",0
; These are drawing scratch values, not extra race state.
carPaintX DWORD ?
carPaintY SDWORD ?
carPaintColor DWORD ?
carPaintID BYTE ?
carPaintErase DWORD ?
pickupPaintX DWORD ?
pickupPaintY SDWORD ?
strNextOptions BYTE "N: Next Level   R: Race Again   X: Menu",0
strFinalOptions BYTE "R: Race Again   X: Menu",0

; --- Road and scrolling ---
; Screen coordinates: X increases rightward; Y increases downward.
; Level 1 road: X 39..80 (42 columns), green shoulders.
; Level 2 road: X 44..75 (32 columns), yellow sand shoulders.
; Two-column race-limit blocks sit immediately outside each road; Y stays 1..28.
; Each edge alternates three white rows, three yellow rows, then repeats.
; The camera follows the road; two distance units represent one screen row.
roadBlank BYTE MAX_ROAD_WIDTH DUP(" "),0
edgeBlock BYTE "  ",0           ; two columns wide, colored by SetTextColor

; --- Player ---
; X is the car centre; Y is its bottom row. A/D moves five columns; W/S one row.
; At a road edge, the final sideways step is shortened to keep the tyres inside.
; Player progress = roadDistance + (28 - yPos) * 2.
; A player crash stops roadDistance and controls, freezing progress and scenery.

; --- CPU cars: progress ---
; Keep ALL five distance DWORDs together: entry 0 = player, entries 1..4 = CPUs.
; Player normally gains 2 units/update. CPUs use their own small pace differences.
; Boosts still give every car 4 units/update; a crashed car gains none.
; Rates are distance units per TEN active normal-speed updates: 1.9,2.0,2.1,2.2.
; Remainders let us use whole-number movement instead of floating-point math.
cpuNormalRate DWORD 19,20,21,22

; --- CPU cars: positions and steering ---
; IMPORTANT: keep the four X bytes together and in this order.
; cpu1X[0] is CPU 1's X; cpu1X[1] is CPU 2's X, and so on.
; Each steering list uses the same index: 0, 1, 2, or 3.
; A target is a desired X. The wait counters create pauses between decisions/steps.
; One reaction distance per CPU, chosen ONCE for each new barrier.

; Signed rows retain positions above/below the screen without teleporting.
; CPU row = 28 + (roadDistance - that CPU's distance) / 2.
cpuColors DWORD yellow,lightCyan,lightBlue,lightMagenta

; --- Obstacle ---
; Seven-column, two-row barriers have individual track positions in arrays.
; obstacleX/Y are only working fields for drawing one array entry.
obstacleText BYTE "[#####]",0
obstacleBlank BYTE "       ",0

; --- Shared yellow booster: first car to reach it collects it ---
; Like crashActive: entry 0 = player, entries 1..4 = CPUs.
strBoost BYTE "BOOST!",0
strNoBoost BYTE "      ",0

; --- Player contact with the obstacle ---
strHit BYTE "HIT!",0
strNoHit BYTE "    ",0          ; four spaces clear the old message

; --- Crash pause: entry 0 = player; entries 1..4 = CPU 1..4 ---

; Snapshot each movement batch so crossing THROUGH a car also counts as contact.
; All collision lists use car index 0 = player, 1..4 = CPUs.
; Pair (a,b) uses slot a*5+b, only a<b: ten unique pairs, no double charging.

; --- Laps and finish line ---
; Total distances NEVER reset: this preserves gaps between cars and object positions.
; Index 0 = player, indices 1..4 = CPUs. Values count COMPLETED laps: 0..3.
strLap BYTE "LAP: ",0
strLapDivider BYTE " / ",0
; Finish lines are at 1, 2 and 3 times the active level's lapDistance.
; Each car is recorded once at raceDistance; results follow all five finishes.
; Eight directions around a burst; multiplying by the radius expands it.
fireworkDX SBYTE -1,0,1,-1,1,-1,0,1
fireworkDY SBYTE -1,-1,-1,0,0,1,1,1
fireworkColors DWORD lightRed,lightCyan,blue,magenta ; foregrounds; theme supplies background

; --- Coins and scores: index 0 = player, indices 1..4 = CPUs ---
carScores DWORD 5 DUP(0)        ; coins + lap rewards + finish bonus - penalties
finishBonuses DWORD 200,150,100,50,0 ; index 0..4 = 1st..5th place
strCPU BYTE "CPU ",0
strColon BYTE ": ",0
strGap BYTE " ",0             ; compact spacing keeps larger totals clear of LEVEL
scoreHUDBlank BYTE 59 DUP(" "),0 ; clear old digits when a penalty shrinks a score
strResults BYTE "RACE RESULTS - 3 laps",0
strLapUnits BYTE "   Units/lap: ",0
strOfFive BYTE " / 5",0
strWinner BYTE "Winner: ",0
strFinishedCount BYTE "  Finished: ",0
playerName BYTE USERNAME_BYTES DUP(0) ; survives Next Level and Race Again
; One extra character lets us DETECT overlength input, instead of accepting a prefix.
nameInputBuffer BYTE (USERNAME_BYTES + 1) DUP(0)
currentUser DWORD -1            ; record index selected on the Name screen
usersDirty BYTE 0               ; save only a new user or an improved personal best
userFileError BYTE 0            ; protect unreadable score files from replacement
userReadBytes DWORD 0
userWriteBytes DWORD 0
userBytesWritten DWORD 0
userOrder DWORD MAX_USERS DUP(0) ; sorted INDICES; user records never move
userTempFile BYTE "racer_dasher_users.tmp",0
; Header and record array MUST stay together for file reads/writes.
usersMagic DWORD USER_FILE_MAGIC
usersCount DWORD 0
userTable BYTE (MAX_USERS * USER_RECORD_BYTES) DUP(0)
strNameTitle BYTE "ENTER YOUR USERNAME",0
strNamePrompt BYTE "Username: ",0
strNameRules BYTE "1-19 letters/numbers, _ - or .  Case ignored. Blank Enter = back.",0
strNameBad BYTE "Invalid name: use 1-19 letters/numbers or _ - . only.",0
strNameFull BYTE "User list is full. Enter an existing username.",0
strUserFileError BYTE "Cannot read user scores. The existing file was not overwritten.",0
strUsersRank BYTE "RANK",0
strUsersName BYTE "USERNAME",0
strUsersBest BYTE "BEST SCORE",0
strUsersTitle BYTE "PLAYER HIGH SCORES",0
strUsersPage BYTE "Page ",0
strUsersDivider BYTE " / ",0
strUsersKeys BYTE "N/P: next/previous page. Any other key returns to Start.",0
strPersonalBest BYTE "Your best score: ",0
strCPUShort BYTE "C",0
strHUDColon BYTE ":",0
strWinnerBanner BYTE "Win: ",0
strFinishBanner BYTE "  ",0
strSlashFive BYTE "/5",0
strPosition BYTE "POS: ",0
strCarHeader BYTE "CAR",0
strPlaceHeader BYTE "POSITION",0
strPointsHeader BYTE "SCORE",0
strCoinsHeader BYTE "COINS",0
strCarHitsHeader BYTE "CAR HITS",0
strBarriersHeader BYTE "BARRIER HITS",0
strEdgesHeader BYTE "EDGE HITS",0
strLostHeader BYTE "PTS LOST",0
resultHeaderX BYTE 3,26,38,49,60,73,86,101
resultHeaderText DWORD OFFSET strCarHeader, OFFSET strPlaceHeader, OFFSET strPointsHeader
                 DWORD OFFSET strCoinsHeader, OFFSET strCarHitsHeader, OFFSET strBarriersHeader
                 DWORD OFFSET strEdgesHeader, OFFSET strLostHeader
strStatsNote BYTE "Stats: this level. Level 2 scores include points carried from Level 1.",0
strLostNote BYTE "PTS LOST counts actual deductions; hits still count when your score is 0.",0
strFirst BYTE "1st",0
strSecond BYTE "2nd",0
strThird BYTE "3rd",0
strFourth BYTE "4th",0
strFifth BYTE "5th",0
; Addresses let result row 0..4 choose the matching place label.
placeLabels DWORD OFFSET strFirst, OFFSET strSecond, OFFSET strThird
            DWORD OFFSET strFourth, OFFSET strFifth
strRecord BYTE "Highest score record: ",0
scoreFile BYTE "racer_dasher_users.dat",0 ; named records; legacy car-score file stays intact
strSaveError BYTE "Could not save the record file.",0

; ======================================================================
; PER-RACE RUNTIME STATE: ResetRace clears ONLY this block.
; Settings, graphics strings, carScores and the saved record remain above.
; Keep the five distance DWORDs and four CPU X bytes contiguous.
; ======================================================================
raceStateStart LABEL BYTE
resultAction BYTE 0            ; 0 = Start menu, 1 = next level, 2 = restart Level 1
pauseAction BYTE 0             ; 0 = resume race, 1 = return to Start
pauseStarted DWORD 0           ; GetTickCount when the pause overlay opened
roadDistance DWORD 0            ; how far the road has passed the bottom of the screen
roadMoving BYTE 1              ; freezes for a crash, but keeps moving after finishing
roadSteps BYTE 1                ; move 1 row normally, 2 rows during a boost
roadRow BYTE 1
roadChar BYTE "|"               ; use a space to erase, or | to draw
xPos BYTE 60
yPos BYTE 28
inputChar BYTE ?
distanceTravelled DWORD 0       ; player's progress includes W/S movement
cpu1Distance DWORD 0            ; keep these four DWORDs together for indexed updates
cpu2Distance DWORD 0
cpu3Distance DWORD 0
cpu4Distance DWORD 0
previousDistance DWORD 5 DUP(0) ; positions before this frame, for crossing a pickup
cpuSpeedRemainder DWORD 4 DUP(0) ; pauses/boosts leave each CPU's remainder unchanged
cpu1X BYTE 45                   ; all starting columns match the pickup grid
cpu2X BYTE 50
cpu3X BYTE 70
cpu4X BYTE 75
cpuTargets BYTE 45,50,70,75     ; match the four starting X positions
cpuWait BYTE 12,24,36,48        ; stagger decisions so cars do not all turn together
cpuStepWait BYTE 0,1,0,1        ; each car takes one sideways step every two updates
cpuY SDWORD 28,28,28,28
obstacleX BYTE 0                ; working X used only by the barrier drawing helper
obstacleY BYTE 0               ; drawing cache, not the barrier's permanent position
barrierXs BYTE MAX_BARRIERS DUP(0)
barrierYs SDWORD MAX_BARRIERS DUP(0)
barrierDistances DWORD MAX_BARRIERS DUP(0)
barrierContacts BYTE (MAX_BARRIERS * 5) DUP(0)
barrierReactions BYTE (MAX_BARRIERS * 4) DUP(0)
boosterX BYTE 60                ; working copy loaded by LoadBooster
boosterY SDWORD 0               ; signed screen row: can be above or below the screen
boosterDistance DWORD 0         ; working copy of this booster's track position
activeBooster DWORD 0
boosterXs BYTE MAX_BOOSTERS DUP(0)
boosterYs SDWORD MAX_BOOSTERS DUP(0)
boosterDistances DWORD MAX_BOOSTERS DUP(0)
boosterFlags BYTE MAX_BOOSTERS DUP(0)
boosterPickedAt DWORD MAX_BOOSTERS DUP(0) ; pickup time; reset together with race state
boosterAvailable BYTE 1         ; collection hides this pickup immediately
boostActive BYTE 5 DUP(0)
boostStarted DWORD 5 DUP(0)     ; each car has its own three-second timer
; Per-level statistics: index 0 = player, 1..4 = CPUs.
; ResetRace clears these, while carScores can carry into Level 2.
coinsCollected DWORD 5 DUP(0)
carCollisionHits DWORD 5 DUP(0)
barrierHits DWORD 5 DUP(0)
boundaryHits DWORD 5 DUP(0)
pointsLost DWORD 5 DUP(0)       ; actual deductions after applying the zero score floor
hitFrames BYTE 0               ; keeps HIT! visible briefly after that contact
crashActive BYTE 5 DUP(0)        ; 1 stops that car's controls and distance updates
crashStarted DWORD 5 DUP(0)      ; GetTickCount time when each collision started
collisionOldX DWORD 5 DUP(0)
collisionOldDistance DWORD 5 DUP(0)
collisionNewX DWORD 5 DUP(0)
collisionNewDistance DWORD 5 DUP(0)
carContact BYTE 25 DUP(0)
boundaryContact BYTE 5 DUP(0)   ; per car: 0 = clear, 1 = left edge, 2 = right edge
completedLaps BYTE 5 DUP(0)
finishOrder BYTE 5 DUP(0)       ; first entry is the winner's car index (0 = player)
finishPlace BYTE 5 DUP(0)       ; indexed by car: 0 = unfinished, otherwise place 1..5
finishedCount DWORD 0
winnerCar BYTE 0               ; set once, when the first car crosses the finish
celebrationActive BYTE 0
celebrationFrames DWORD 0
fireworkRadius BYTE 1
fireworkChar BYTE "*"
finishY BYTE 0                  ; top row of the last painted lap line; 0 = hidden
startLineY BYTE 0               ; same cache for the one-time starting line
playerFinished BYTE 0          ; latched after the player's third lap
coinX BYTE MAX_COINS DUP(0)
coinY SDWORD MAX_COINS DUP(0)  ; offscreen rows stay signed, like CPU rows
coinDistance DWORD MAX_COINS DUP(0) ; active coinCount depends on the level
coinAvailable BYTE MAX_COINS DUP(1)
coinBestTime DWORD ARRIVAL_SCALE + 1 ; temporary value while comparing arrivals
scoreFileHandle DWORD ?
recordSaveFailed BYTE 0
raceStateEnd LABEL BYTE

.code


; ======================================================================
; 1. MAIN: STARTUP, GAME LOOP, AND KEYBOARD CONTROLS
; ======================================================================
main PROC
    call InitializeSound       ; one background sound worker for the whole program
    call Randomize
    call LoadScoreRecord       ; persistent record is read once, not reset between levels
mainMenu:
    mov eax,AUDIO_MENU
    push eax
    call SetAudioMode
    call ShowStartMenu         ; returns AL='1' to play, or AL='x' to quit
    cmp al,"x"
    je exitGame
    jmp restartFromLevel1      ; Play starts a fresh Level 1 race with zero scores
startRace:
    call ConfigureLevel
    call ResetRace             ; keeps carScores and the saved high-score record
    mov eax,AUDIO_RACE
    push eax
    call SetAudioMode          ; stop menu music, start the engine for this race
    call DrawTrack
    call DrawRoad
    call DrawStartLine          ; ahead of the starting grid, visible during countdown
    call DrawPlayer
    call DrawCPUCars
    call DrawScoreHUD          ; name is visible before the countdown as well
    call DrawLevelHUD
    call DrawLapHUD
    call RaceCountdown
gameLoop:
    cmp hitFrames,0
    je hitFeedbackUpdated
    dec hitFrames              ; visual feedback advances only on a real race update
hitFeedbackUpdated:
    ; --- 1. Advance race progress and remember a finish crossing ---
    call UpdateCrashTimers      ; recover after two real seconds
    call UpdateBoostTimer       ; expire each car's boost separately
    call UpdateBoosterRespawns  ; restore collected items after ten real seconds
    call RememberCarProgress   ; remember where cars were before this frame
    call SaveCollisionPositions ; old world positions before forward movement
    call UpdatePlayer          ; clear all four old player rows too
    call EraseCPUCars           ; clear old positions before changing progress
    call EraseCoins             ; clear OLD rows before the camera distance changes
    mov roadMoving,0
    cmp playerFinished,0
    jne playerCoasting         ; finished player keeps driving at normal speed
    cmp crashActive[0],0
    jne updateCPUProgress      ; an unfinished player still receives crash penalties
    mov roadMoving,1
    mov roadSteps,1
    cmp boostActive[0],0
    je playerSpeedReady
    mov roadSteps,2
    jmp playerSpeedReady
playerCoasting:
    mov roadMoving,1
    mov roadSteps,1             ; keep the scenery scrolling during the celebration
playerSpeedReady:
    movzx eax,roadSteps
    add eax,eax                 ; each screen row represents two distance units
    add roadDistance,eax        ; normal = 2 units; boost = 4 units per update
updateCPUProgress:
    mov esi,0
nextCPUDistance:
    cmp finishPlace[esi+1],0
    jne coastCPU               ; crossed cars keep driving without changing their place
    cmp crashActive[esi+1],0
    jne skipCPUDistance
    push esi
    call GetCPUStep            ; EAX = this CPU's normal or boosted distance step
    add cpu1Distance[esi*4],eax
    jmp skipCPUDistance
coastCPU:
    add cpu1Distance[esi*4],2   ; normal-speed driving after the finish
skipCPUDistance:
    inc esi
    cmp esi,4
    jb nextCPUDistance
    call UpdateCPUPositions     ; calculate which CPUs move up/down relative to you

    ; Each screen row represents 2 distance units.
    ; Row 28 is the camera reference; CPU rows now reflect their own progress.
    mov eax,28
    movzx ebx,yPos
    sub eax,ebx              ; rows ahead of the bottom
    add eax,eax              ; convert rows to distance units
    add eax,roadDistance
    mov distanceTravelled,eax
    call CheckCarCollisions     ; forward overtaking/contact, before finishing checks
    call UpdateLaps            ; count all cars' crossings using this level's lap length
    call CheckEndingSound      ; Level 1 warning only; Level 2 starts at the actual finish
    call RecordFinishOrder     ; compare crossing times, independent of coin scores

    ; --- 2. Clear old scenery and update the obstacle/CPU positions ---
    ; Clear both rows of OLD chequered lines before restoring objects and cars.
    call EraseRaceLines
    call MoveObstacle          ; update the barrier list relative to the camera
    call CheckPlayerObstacle   ; a barrier hit cancels boost before pickup collection
    call MoveBooster            ; update every remaining booster relative to the camera
    call CheckCPUObstacles     ; a failed dodge starts that CPU's crash penalty
    call CheckRaceBoosters      ; check crossings BEFORE any CPU moves sideways
    call CheckCoinCrossings     ; all five cars compete for each coin
    call PositionCoins          ; fixed track distance becomes a screen row
    mov eax,white + (black * 16)
    call SetTextColor
    call SaveCollisionPositions
    call SteerCPUs           ; each CPU chooses a target and steps toward it
    call CheckCarCollisions     ; check the sideways movement separately
    call CheckBoundaryContacts ; stop/penalize NEW edge contacts before pickups
    call CheckCPUBoosterTouches ; also allow a sideways step directly onto the B
    call CheckCoinTouches      ; sideways movement can also land on a coin

    ; --- 3. Scroll the road and draw from background to foreground ---
    ; 1. Erase the dashes at their old positions using spaces.
    mov eax,white + (black * 16)
    call SetTextColor
    mov roadChar," "
    call DrawRoad

    ; 2. Freeze the markings when the player stops.
    cmp roadMoving,0
    je drawNewRoad
    mov al,roadSteps
    add roadRow,al
    cmp roadRow,6
    jbe drawNewRoad
    sub roadRow,6               ; keep the extra row when boosting across the wrap
drawNewRoad:
    ; 3. Draw the new dashes, then the player so lines stay underneath it.
    mov roadChar,"|"
    call DrawRoad
    call DrawStartLine
    call DrawFinishLine      ; the line belongs to the road, underneath cars
    call DrawObstacle       ; objects go above the road, but below the cars
    call DrawBooster
    call DrawCoins              ; light-green coins; orange boosters use a different shape
    call DrawCPUCars
    call CheckPlayerObstacle    ; barrier collision takes priority over a pickup
    call CheckPlayerBooster
    call CheckCoinTouches
    call DrawPlayer
    call UpdateRaceAudio       ; stop boost audio on expiry, crash or finish
    mov eax,80              ; one short pause controls the animation speed
    call Delay

    ; --- 4. Show scores/lap; results after ALL cars finish the third lap ---
    call DrawScoreHUD
    call DrawLevelHUD           ; show which lane-change rule is active
    call DrawLapHUD             ; current lap: 1 / 3, 2 / 3, then 3 / 3
    call DrawHitIndicator
    call DrawBoostIndicator
    call DrawCelebration       ; fireworks/winner banner run alongside the race
    cmp finishedCount,5
    jb readControls            ; let every remaining car cross before results
    cmp celebrationFrames,FIREWORK_MIN_FRAMES
    jb readControls            ; give fireworks time to appear in a very close finish
    call ShowRaceResults
    cmp resultAction,1
    je advanceToLevel2
    cmp resultAction,2
    je restartFromLevel1
    jmp mainMenu               ; Cancel returns here with the updated saved record
readControls:

    ; --- 5. Check the keyboard without pausing the animation ---
    ; CMP sets flags; the following conditional jump uses those flags.
    ; A label ending in ':' is a jump destination, not a separate procedure.
    ; ReadKey does not wait. No key? Keep animating the road.
    call ReadKey
    jz gameLoop             ; check ZF immediately after ReadKey
    mov inputChar,al

    ; During a race X returns to Start; quitting the program is a menu option.
    cmp inputChar,"x"
    je mainMenu
    cmp inputChar,"X"
    je mainMenu
    cmp inputChar,"p"
    je pauseCurrentRace
    cmp inputChar,"P"
    je pauseCurrentRace

    cmp playerFinished,0
    jne gameLoop                ; finished player coasts automatically; X still exits
    cmp crashActive[0],0
    jne gameLoop                ; discard steering while stopped; X still works

   

    cmp inputChar,"w"
    je moveUp
    cmp inputChar,"W"
    je moveUp

    cmp inputChar,"s"
    je moveDown
    cmp inputChar,"S"
    je moveDown

    cmp inputChar,"a"
    je moveLeft
    cmp inputChar,"A"
    je moveLeft

    cmp inputChar,"d"
    je moveRight
    cmp inputChar,"D"
    je moveRight
    jmp gameLoop            ; unrelated keys must not fall into moveUp

    ; --- 6. Player controls: check boundary, erase, move, redraw ---
    ; UpdatePlayer erases only. The INC/DEC/ADD/SUB here changes the position.


pauseCurrentRace:
    call PauseRace
    cmp pauseAction,1
    je mainMenu
    jmp gameLoop               ; resume normal updates without another countdown

moveUp:
    cmp yPos,CAR_HEIGHT        ; keep the nose below the row-0 HUD
    jbe gameLoop
    call SaveCollisionPositions
    call UpdatePlayer
    dec yPos                   ; moving UP one row adds two units of player progress
    call CheckPlayerObstacle
    call CheckCarCollisions
    call CheckBoundaryContacts
    call CheckPlayerBooster
    call CheckCoinTouches
    call DrawPlayer
    jmp gameLoop

moveDown:
    cmp yPos,28         ; row 28 is the last playable row
    jae gameLoop        ; if yPos >= 28, skip movement
    call SaveCollisionPositions
    call UpdatePlayer
    inc yPos
    call CheckPlayerObstacle    ; barrier collision takes priority over a pickup
    call CheckCarCollisions     ; includes the full five-column A/D movement
    call CheckBoundaryContacts
    call CheckPlayerBooster
    call CheckCoinTouches
    call DrawPlayer
    jmp gameLoop

moveLeft:
    call SaveCollisionPositions
    call UpdatePlayer
    movzx eax,xPos
    sub eax,5
    mov ebx,roadLeft
    add ebx,CAR_HALF_WIDTH
    cmp eax,ebx
    jge playerLeftFits
    mov eax,ebx                ; the last step stops with the tyres at the road edge
playerLeftFits:
    mov xPos,al
    call CheckPlayerObstacle
    call CheckCarCollisions
    call CheckBoundaryContacts
    call CheckPlayerBooster
    call CheckCoinTouches
    call DrawPlayer
    jmp gameLoop

moveRight:
    call SaveCollisionPositions
    call UpdatePlayer
    movzx eax,xPos
    add eax,5
    mov ebx,roadRight
    sub ebx,CAR_HALF_WIDTH
    cmp eax,ebx
    jle playerRightFits
    mov eax,ebx                ; the last step stops with the tyres at the road edge
playerRightFits:
    mov xPos,al
    call CheckPlayerObstacle
    call CheckCarCollisions
    call CheckBoundaryContacts
    call CheckPlayerBooster
    call CheckCoinTouches
    call DrawPlayer
    jmp gameLoop

checkPlayerLimit:
    call CheckBoundaryContacts ; holding against the same edge does not charge again
    jmp gameLoop

advanceToLevel2:
    mov currentLevel,2
    jmp startRace              ; scores carry forward; race progress resets
restartFromLevel1:
    mov currentLevel,1
    xor eax,eax
    mov edi,OFFSET carScores
    mov ecx,5
    cld
    rep stosd                  ; Race Again clears all five scores
    jmp startRace

    ; --- 7. Leave the program when X is pressed ---
exitGame:
    call ShutdownSound         ; stop the worker before closing its handles
    exit
main ENDP


; ======================================================================
; 2. PLAYER DRAWING
; ======================================================================

; DrawPlayer: draw the red player at the current xPos/yPos.
; Gotoxy expects column in DL and row in DH. WriteChar expects a character in AL.
DrawPlayer PROC
    movzx eax,yPos
    movzx ebx,xPos
    mov ecx,lightRed
    mov dl,"^"                 ; the player has a nose marker; CPUs show their number
    xor edi,edi                ; 0 draws the car, 1 erases it
    push edi                   ; argument 5: draw/erase flag
    push edx                   ; argument 4: cockpit marker
    push ecx                   ; argument 3: body colour
    push ebx                   ; argument 2: centre column
    push eax                   ; argument 1: bottom row
    call PaintCar              ; RET 20 removes these five DWORD arguments
    ret
DrawPlayer ENDP


; UpdatePlayer: erase the old player using a space on a black background.
; Despite its name, it does not change xPos or yPos; main does that afterward.
UpdatePlayer PROC
    movzx eax,yPos
    movzx ebx,xPos
    mov edi,1
    push edi
    push edx
    push ecx
    push ebx
    push eax
    call PaintCar              ; erase the complete old shape before moving
    ret
UpdatePlayer ENDP


; Stack: bottom row, centre column, body colour, cockpit ID and erase flag.
; Erase flag: 0 draws, 1 erases. Rows outside the road are skipped.
PaintCar PROC USES eax ebx ecx edx esi edi, argBottom:SDWORD, argCentre:DWORD, argColor:DWORD, argMarker:DWORD, argErase:DWORD
    ; Inputs are named stack arguments; RET 20 removes them.
    mov eax,argBottom
    mov ebx,argCentre
    mov ecx,argColor
    mov edx,argMarker
    mov edi,argErase
    mov carPaintY,eax
    sub ebx,CAR_HALF_WIDTH
    mov carPaintX,ebx
    mov carPaintColor,ecx
    mov carPaintID,dl
    mov carPaintErase,edi
    xor esi,esi
paintNextCarRow:
    mov ebx,carPaintY
    sub ebx,CAR_HEIGHT - 1
    add ebx,esi
    cmp ebx,1
    jl nextCarArtRow
    cmp ebx,28
    jg nextCarArtRow
    mov eax,carPaintColor
    cmp carPaintErase,0
    je carRowColorReady
    mov eax,white
carRowColorReady:
    call SetTextColor
    mov edx,carPaintX
    mov eax,ebx
    mov dh,al
    call Gotoxy
    mov edx,carRows[esi*4]
    cmp carPaintErase,0
    je carRowTextReady
    mov edx,OFFSET carBlank
carRowTextReady:
    call WriteString
    cmp carPaintErase,0
    jne nextCarArtRow
    mov eax,white
    call SetTextColor
    cmp esi,2
    je paintCockpitID
    cmp esi,1
    je paintWhiteTyres
    cmp esi,3
    jne nextCarArtRow
paintWhiteTyres:
    mov edx,carPaintX
    mov eax,ebx
    mov dh,al
    call Gotoxy
    mov al,"O"
    call WriteChar
    mov edx,carPaintX
    add dl,4
    mov eax,ebx
    mov dh,al
    call Gotoxy
    mov al,"O"
    call WriteChar
    jmp nextCarArtRow
paintCockpitID:
    mov edx,carPaintX
    add dl,CAR_HALF_WIDTH
    mov eax,ebx
    mov dh,al
    call Gotoxy
    mov al,carPaintID
    call WriteChar
nextCarArtRow:
    inc esi
    cmp esi,CAR_HEIGHT
    jb paintNextCarRow
    mov eax,white
    call SetTextColor
    ret 20
PaintCar ENDP



; ======================================================================
; 3. ROAD AND FINISH-LINE DRAWING
; ======================================================================

; DrawRoad: draw OR erase the three road-marking columns.
; roadChar chooses '|' or space; roadRow selects the first painted row.
; roadRow = 1 gives rows 1,7,13,19,25; roadRow = 2 moves that pattern down one.
; CL counts rows here. Changing the stored position does not erase old drawing.
DrawRoad PROC
    mov cl,roadRow              ; CL keeps track of the row being painted
roadDashLoop:
    mov dl,laneColumns[0]       ; dividers follow the active level width
    mov dh,cl
    call Gotoxy
    mov al,roadChar
    call WriteChar
    mov dl,laneColumns[1]
    mov dh,cl
    call Gotoxy
    mov al,roadChar
    call WriteChar
    mov dl,laneColumns[2]
    mov dh,cl
    call Gotoxy
    mov al,roadChar
    call WriteChar
    add cl,6                    ; leave five empty rows before the next dash
    cmp cl,28                   ; keep the HUD and bottom row clear
    jbe roadDashLoop
    ret
DrawRoad ENDP


; Draw this level's next lap line relative to the camera.
; Keep the old line until both rows pass offscreen, then select the next lap.
; finishY remembers the old top row so both rows can be erased cleanly.
DrawFinishLine PROC USES eax ebx ecx edx
    mov finishY,0
    mov eax,roadDistance
    cmp eax,3
    jb findNextLapLine
    sub eax,3                  ; keep the old line until its last row leaves the screen
findNextLapLine:
    xor edx,edx
    mov ebx,lapDistance
    div ebx                    ; EAX = number of lines already passed
    inc eax
    cmp eax,RACE_LAPS
    ja finishNotVisible        ; there is no fourth lap line
    imul eax,lapDistance       ; distance of the first, second or third finish line
    mov ebx,eax
    sub eax,54                 ; top row is 27 rows (54 units) ahead of row 28
    mov ecx,roadDistance
    cmp ecx,eax
    jb finishNotVisible
    mov edx,ebx
    add edx,2                  ; top row 29 is the last visible half of the line
    cmp ecx,edx
    ja finishNotVisible
    sub ecx,eax
    shr ecx,1
    inc ecx                    ; visible top row = 1..29, clipped by the painter
    mov finishY,cl
    mov eax,ecx
    push eax
    call PaintChequeredLine
finishNotVisible:
    ret
DrawFinishLine ENDP


; The starting mark is two rows ahead of the row-28 car grid.
; It stays visible during the countdown, then follows the moving road offscreen.
DrawStartLine PROC USES eax
    mov startLineY,0
    mov eax,roadDistance
    shr eax,1                  ; two track units equal one screen row
    add eax,23                ; the starting stripe sits ahead of the larger cars
    cmp eax,29
    ja startLineHidden
    mov startLineY,al
    push eax
    call PaintChequeredLine
startLineHidden:
    ret
DrawStartLine ENDP


; Stack: top row. Two-character squares, reversed on the second row.
; Both level widths are even. Clip at row 29 to protect the 120x30 console.
PaintChequeredLine PROC USES eax ebx ecx edx esi edi, argTopRow:SDWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov eax,argTopRow
    mov ebx,eax
    mov edi,0                  ; row within the pattern: 0 or 1
nextChequeredRow:
    mov eax,ebx
    add eax,edi
    cmp eax,1
    jl nextChequeredPatternRow
    cmp eax,29
    jg chequeredLinePainted
    mov esi,0                  ; column offset within the current road
nextChequeredSquare:
    mov eax,esi
    shr eax,1
    add eax,edi
    and eax,1
    cmp eax,0
    je blackChequeredSquare
    mov eax,black + (white * 16)
    jmp chequeredColorReady
blackChequeredSquare:
    mov eax,black + (black * 16)
chequeredColorReady:
    call SetTextColor
    mov eax,roadLeft
    add eax,esi
    mov dl,al
    mov eax,ebx
    add eax,edi
    mov dh,al
    call Gotoxy
    mov edx,OFFSET edgeBlock   ; two spaces filled with the selected background color
    call WriteString
    add esi,2
    cmp esi,roadWidth
    jb nextChequeredSquare
nextChequeredPatternRow:
    inc edi
    cmp edi,2
    jb nextChequeredRow
chequeredLinePainted:
    mov eax,white + (black * 16)
    call SetTextColor
    ret 4
PaintChequeredLine ENDP


; Stack: old top row. Erase the same two-row rectangle used by the painter.
EraseChequeredLine PROC USES eax ebx ecx edx, argTopRow:SDWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov eax,argTopRow
    mov ebx,eax
    mov eax,white + (black * 16)
    call SetTextColor
    mov ecx,2
eraseChequeredRow:
    cmp ebx,1
    jl chequeredLineErased
    cmp ebx,29
    jg chequeredLineErased
    mov dh,bl
    mov dl,BYTE PTR roadLeft
    call Gotoxy
    mov edx,OFFSET roadBlank
    call WriteString
    inc ebx
    loop eraseChequeredRow
chequeredLineErased:
    ret 4
EraseChequeredLine ENDP


EraseRaceLines PROC USES eax
    movzx eax,startLineY
    cmp eax,0
    je eraseLapChequers
    push eax
    call EraseChequeredLine
eraseLapChequers:
    movzx eax,finishY
    cmp eax,0
    je raceLinesErased
    push eax
    call EraseChequeredLine
raceLinesErased:
    ret
EraseRaceLines ENDP


; Divide each car's TOTAL progress by this level's lapDistance.
; Remember only increases, so reversing or pausing at a line cannot count twice.
UpdateLaps PROC USES eax ebx ecx edx esi
    mov esi,0
    mov ebx,lapDistance
nextCarLap:
    mov eax,distanceTravelled[esi*4]
    xor edx,edx
    div ebx
    cmp eax,RACE_LAPS
    jbe compareCompletedLaps
    mov eax,RACE_LAPS           ; finished cars stay at three completed laps
compareCompletedLaps:
    cmp al,completedLaps[esi]
    jbe nextLapCar              ; no reward for the same lap or moving backward
    movzx ecx,completedLaps[esi]
    mov completedLaps[esi],al  ; remember the new count BEFORE awarding points
    sub eax,ecx                ; how many NEW laps were completed (normally one)
    imul eax,LAP_POINTS
    add carScores[esi*4],eax    ; +50 for each new lap, for player and CPUs alike

nextLapCar:
    inc esi
    cmp esi,5
    jb nextCarLap
    cmp completedLaps[0],RACE_LAPS
    jb lapsUpdated
    mov playerFinished,1       ; no results after lap 1 or 2
lapsUpdated:
    ret
UpdateLaps ENDP


; Level 1 keeps its five-unit warning. Level 2 is triggered by RecordFinishOrder.
; Use >= rather than ==, so a fast step cannot skip the Level 1 trigger.
CheckEndingSound PROC USES eax ecx edx esi
    cmp currentLevel,2
    je endingSoundChecked      ; no early sound anywhere in Level 2
    cmp audioEndingWanted,0
    jne endingSoundChecked
    mov ecx,raceDistance
    sub ecx,ENDING_WARNING_UNITS
    xor esi,esi
checkEndingCar:
    cmp distanceTravelled[esi*4],ecx
    jae requestEndingSound
    inc esi
    cmp esi,5
    jb checkEndingCar
    ret
requestEndingSound:
    mov audioEndingWanted,1    ; latch: moving back/another car arriving cannot replay it
    cmp soundThread,0
    je endingSoundChecked
    INVOKE SetEvent,soundEvent ; a state flag avoids losing this cue to a full queue
endingSoundChecked:
    ret
CheckEndingSound ENDP




; Save each finisher ONCE, in the order it crosses this level's raceDistance.
; For several finishes in one frame, compare the fraction of that frame needed
; to reach the line: (distance needed * 12) / distance moved.
; Steps are 1..4 units; twelfths compare halves, thirds and quarters exactly.
; An exact tie uses the lower car index as a consistent tie-break.
RecordFinishOrder PROC USES eax ebx ecx edx esi edi ebp
findNextFinisher:
    mov ebp,-1                 ; no unrecorded finisher found yet
    mov edi,ARRIVAL_SCALE + 1   ; best arrival fraction (valid values are 0..12)
    mov esi,0
checkFinishCandidate:
    cmp finishPlace[esi],0
    jne nextFinishCandidate
    mov eax,distanceTravelled[esi*4]
    cmp eax,raceDistance
    jb nextFinishCandidate
    mov ebx,previousDistance[esi*4]
    cmp ebx,raceDistance
    jae finishAtFrameStart
    mov ecx,eax
    sub ecx,ebx                ; distance moved this frame; positive for a crossing
    mov eax,raceDistance
    sub eax,ebx
    imul eax,ARRIVAL_SCALE     ; distance fraction in twelfths of this frame
    xor edx,edx
    div ecx
    jmp compareFinishArrival
finishAtFrameStart:
    xor eax,eax
compareFinishArrival:
    cmp eax,edi
    jae nextFinishCandidate
    mov edi,eax
    mov ebp,esi
nextFinishCandidate:
    inc esi
    cmp esi,5
    jb checkFinishCandidate
    cmp ebp,-1
    je finishOrderRecorded
    cmp finishedCount,0
    jne rememberFinisher
    mov eax,ebp
    mov winnerCar,al
    mov celebrationActive,1    ; announce the actual winner immediately, in both levels
    cmp currentLevel,2
    jne rememberFinisher
    mov audioEndingWanted,1    ; only the FIRST Level 2 finisher starts its clip
    cmp soundThread,0
    je rememberFinisher
    INVOKE SetEvent,soundEvent  ; no estimate, countdown or audio-completion wait

rememberFinisher:
    mov crashActive[ebp],0
    mov boostActive[ebp],0      ; finished cars coast normally, with no further penalties
    mov ecx,finishedCount
    mov eax,ebp
    mov finishOrder[ecx],al     ; next result row receives this car's index
    inc finishedCount
    mov eax,finishedCount
    mov finishPlace[ebp],al     ; nonzero place prevents recording/rewarding it again
    mov edx,finishBonuses[ecx*4] ; ECX still holds this car's result row: 0..4
    add carScores[ebp*4],edx    ; +200/+150/+100/+50/+0, awarded only on crossing
    jmp findNextFinisher        ; record any other car that crossed in this frame
finishOrderRecorded:
    ret
RecordFinishOrder ENDP


; LEVEL uses columns 60..67, between scores and the lap counter.
DrawLevelHUD PROC USES eax edx
    mov eax,white + (black * 16)
    call SetTextColor
    mov dl,60
    mov dh,0
    call Gotoxy
    mov edx,OFFSET strLevel
    call WriteString
    movzx eax,currentLevel
    call WriteDec
    ret
DrawLevelHUD ENDP


; Reserve columns 74..83 for LAP: x / 3; scores stay on the left.
DrawLapHUD PROC USES eax edx
    mov eax,white + (black * 16)
    call SetTextColor
    mov dl,74
    mov dh,0
    call Gotoxy
    mov edx,OFFSET strLap
    call WriteString
    movzx eax,completedLaps[0]
    inc eax                    ; zero completed means we are racing lap 1
    cmp eax,RACE_LAPS
    jbe showCurrentLap
    mov eax,RACE_LAPS
showCurrentLap:
    call WriteDec
    mov edx,OFFSET strLapDivider
    call WriteString
    mov eax,RACE_LAPS
    call WriteDec
    call DrawPositionHUD        ; refresh position wherever the lap HUD is drawn
    ret
DrawLapHUD ENDP


; Columns 88..95: POS: 1st .. POS: 5th, before BOOST! at column 100.
; Start at first place, then count CPUs with more covered units than the player.
; Equal distances leave the player ahead, matching the final-ranking tie rule.
DrawPositionHUD PROC USES eax ebx edx esi
    movzx ebx,finishPlace[0]
    cmp ebx,0
    jne showPlayerPosition      ; after finishing, keep the recorded final place
    mov ebx,1
    mov eax,distanceTravelled
    mov esi,1                   ; car indices 1..4 are the four CPUs
compareCPUProgress:
    cmp finishPlace[esi],0
    jne cpuAheadOfPlayer        ; a finished CPU stays ahead of an unfinished player
    cmp distanceTravelled[esi*4],eax
    jbe nextPositionCPU
cpuAheadOfPlayer:
    inc ebx
nextPositionCPU:
    inc esi
    cmp esi,5
    jb compareCPUProgress
showPlayerPosition:
    dec ebx                     ; places 1..5 select array entries 0..4
    mov eax,white + (black * 16)
    call SetTextColor
    mov dl,88
    mov dh,0
    call Gotoxy
    mov edx,OFFSET strPosition
    call WriteString
    mov edx,placeLabels[ebx*4]   ; reuse the existing 1st, 2nd, 3rd, 4th, 5th text
    call WriteString
    ret
DrawPositionHUD ENDP


; ======================================================================
; 4. OBSTACLE: MOVE, DRAW, AND ERASE
; ======================================================================

; MoveObstacle: erase old barrier drawings and update every array entry's screen row.
; Track positions remain fixed for the whole race, including offscreen CPUs.
MoveObstacle PROC USES eax edx esi edi
    mov esi,0
moveNextBarrier:
    ; Erase OLD screen rows before converting this barrier's fixed track position.
    mov eax,barrierYs[esi*4]
    cmp eax,1
    jl positionNextBarrier
    cmp eax,28
    jg positionNextBarrier
    mov obstacleY,al
    mov al,barrierXs[esi]
    mov obstacleX,al
    mov eax,white + (black * 16)
    mov edx,OFFSET obstacleBlank
    push edx
    push eax
    call PaintObstacle
positionNextBarrier:
    mov eax,roadDistance
    sub eax,barrierDistances[esi*4]
    sar eax,1
    add eax,28
    mov barrierYs[esi*4],eax
    inc esi
    cmp esi,barrierCount
    jb moveNextBarrier
    ret
MoveObstacle ENDP


; DrawObstacle: choose the barrier's visible color/text, then paint both rows.
DrawObstacle PROC USES eax edx esi edi
    mov esi,0
drawNextBarrier:
    mov eax,barrierYs[esi*4]
    cmp eax,1
    jl skipBarrierDrawing
    cmp eax,28
    jg skipBarrierDrawing
    mov obstacleY,al
    mov al,barrierXs[esi]
    mov obstacleX,al
    mov eax,white + (red * 16)
    mov edx,OFFSET obstacleText
    push edx
    push eax
    call PaintObstacle
skipBarrierDrawing:
    inc esi
    cmp esi,barrierCount
    jb drawNextBarrier
    ret
DrawObstacle ENDP


; PaintObstacle: shared by drawing and erasing the barrier.
; Stack: colour and address of the seven-character row string.
; EDI keeps that address safe while DL/DH are reused for cursor coordinates.
; The row checks keep the barrier away from the HUD and bottom row.
PaintObstacle PROC, argColor:DWORD, argText:PTR BYTE
    ; Inputs are named stack arguments; RET 8 removes them.
    mov eax,argColor
    mov edx,argText
    mov edi,edx                 ; save the string address before EDX holds coordinates
    call SetTextColor
    mov dh,obstacleY
    cmp dh,1
    jb obstaclePainted
    cmp dh,28
    ja obstaclePainted
    mov dl,obstacleX
    call Gotoxy
    mov edx,edi
    call WriteString            ; first row
    mov dh,obstacleY
    inc dh
    cmp dh,28
    ja obstaclePainted          ; never paint over the bottom row 29
    mov dl,obstacleX
    call Gotoxy
    mov edx,edi
    call WriteString            ; second row
obstaclePainted:
    ret 8
PaintObstacle ENDP


; Check every barrier for the player; the shared helper uses world distances.
CheckPlayerObstacle PROC USES eax ebx ecx edx esi edi ebp
    mov esi,0                  ; shared player index
    push esi
    call CheckCarBarriers
    ret
CheckPlayerObstacle ENDP


; DrawHitIndicator: display HIT! at the right of row 0, then clear it.
; This procedure only draws feedback; the crash routines handle the penalty.
DrawHitIndicator PROC
    mov eax,white + (black * 16)
    mov edx,OFFSET strNoHit
    cmp hitFrames,0
    je paintHitIndicator
    mov eax,white + (red * 16)   ; painting never consumes timer frames
    mov edx,OFFSET strHit
paintHitIndicator:
    call SetTextColor
    push edx                    ; save the message address before DL/DH replace it
    mov dl,110
    mov dh,0
    call Gotoxy
    pop edx                     ; restore the address for WriteString
    call WriteString
    mov eax,white + (black * 16)
    call SetTextColor
    ret
DrawHitIndicator ENDP


; ======================================================================
; 5. CPU CARS: DRAWING AND STEERING
; ======================================================================

; GetCPUStep stack argument: CPU index 0..3. EAX returns its forward step.
; Example: rate 21 adds 21 tenths each update. Divide by 10 to move 2 units,
; keeping the remainder until it adds up to an occasional third unit.
; Main skips this call during a crash or after finishing.
GetCPUStep PROC USES ecx edx, argCPU:DWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov esi,argCPU
    cmp boostActive[esi+1],0
    jne boostedCPUStep
    mov eax,cpuSpeedRemainder[esi*4]
    add eax,cpuNormalRate[esi*4]
    xor edx,edx
    mov ecx,10
    div ecx                    ; EAX = whole units to move, EDX = leftover tenths
    mov cpuSpeedRemainder[esi*4],edx
    ret 4
boostedCPUStep:
    mov eax,4                  ; preserve the existing equal boost speed for all cars
    ret 4
GetCPUStep ENDP


; UpdateCPUPositions: turn race progress into a position relative to the camera.
; Equal distances give row 28; a CPU two units ahead appears one row higher.
; A player crash freezes roadDistance, letting other cars gain ground.
; A CPU crash freezes that CPU's distance, letting the player pass it.
UpdateCPUPositions PROC
    mov esi,0
nextCPURow:
    mov eax,roadDistance
    sub eax,cpu1Distance[esi*4]  ; negative = ahead, positive = behind
    sar eax,1                   ; signed division by two units per screen row
    add eax,28
    mov cpuY[esi*4],eax          ; keep offscreen positions instead of resetting cars
    inc esi
    cmp esi,4
    jb nextCPURow
    ret
UpdateCPUPositions ENDP


; Erase OLD positions before changing distances or steering.
; Main then restores the road, barrier, finish line and cars in drawing order.
EraseCPUCars PROC
    mov esi,0
eraseNextCPU:
    mov eax,cpuY[esi*4]
    movzx ebx,cpu1X[esi]
    mov edi,1
    push edi
    push edx
    push ecx
    push ebx
    push eax
    call PaintCar
    inc esi
    cmp esi,4
    jb eraseNextCPU
    ret
EraseCPUCars ENDP


; DrawCPUCars: use each CPU's X and distance-based screen row.
; Offscreen cars still keep their distance; only their drawing is skipped.
; A red background marks a stopped CPU. Its normal number never rotates.
DrawCPUCars PROC
    mov esi,0
drawNextCPU:
    mov eax,cpuY[esi*4]
    movzx ebx,cpu1X[esi]
    mov ecx,cpuColors[esi*4]
    cmp crashActive[esi+1],0
    je cpuColorReady
    mov ecx,gray               ; stopped cars have a grey body, still with white tyres
cpuColorReady:
    mov edx,esi
    add dl,"1"
    xor edi,edi
    push edi
    push edx
    push ecx
    push ebx
    push eax
    call PaintCar
    inc esi
    cmp esi,4
    jb drawNextCPU
    ret
DrawCPUCars ENDP


; SteerCPUs: visit each CPU, choose its target, then attempt one small step.
; Only Level 2 runs this steering logic. Level 1 leaves the starting X unchanged.
; CPU index 0..3 is PUSHed before ChooseCPUTarget and StepCPU.
; The four consecutive X bytes let cpu1X[esi] select the current car.
SteerCPUs PROC
    cmp currentLevel,2
    jne cpuSteeringDone         ; Level 1: NO dodging, boost chasing or random turns
    mov esi,0
steerNextCPU:
    cmp completedLaps[esi+1],RACE_LAPS
    jae nextSteeringCPU
    cmp crashActive[esi+1],0
    jne nextSteeringCPU          ; stopped CPU cannot steer
    ; Offscreen CPUs still steer and collect using their own track distance.
    push esi
    call ChooseCPUTarget
    push esi
    call StepCPU
nextSteeringCPU:
    inc esi
    cmp esi,4
    jb steerNextCPU
cpuSteeringDone:
    ret
SteerCPUs ENDP


; ChooseCPUTarget: decide WHERE this CPU wants to go; do not move it yet.
; Stack: CPU index. Result: updates that CPU's target/wait entries.
; Priority: dodge a nearby barrier, then aim for a nearby boost, then wander.
; After the wait expires, randomly choose stay/left/right and another wait.
ChooseCPUTarget PROC USES edi ecx, argCPU:DWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov esi,argCPU
    mov edi,0
considerNextBarrier:
    mov eax,barrierDistances[edi*4]
    sub eax,cpu1Distance[esi*4]
    sub eax,CAR_SPAN       ; judge the gap from the nose, not the rear
    cmp eax,-CAR_SPAN
    jl skipAvoidanceBarrier
    mov ebx,edi
    shl ebx,2
    add ebx,esi
    movzx ebx,barrierReactions[ebx]
    add ebx,ebx                ; reaction rows -> distance units
    cmp eax,ebx
    jg skipAvoidanceBarrier
    movzx ecx,cpu1X[esi]
    movzx ebx,barrierXs[edi]
    sub ebx,CAR_HALF_WIDTH + 1
    cmp ecx,ebx
    jb skipAvoidanceBarrier
    add ebx,8 + CAR_HALF_WIDTH * 2
    cmp ecx,ebx
    ja skipAvoidanceBarrier
    movzx eax,barrierXs[edi]
    add eax,3
    cmp ecx,eax
    ja dodgeRight
    movzx eax,barrierXs[edi]
    sub eax,CAR_HALF_WIDTH + 1
    mov ebx,roadLeft
    add ebx,CAR_HALF_WIDTH
    cmp eax,ebx
    jl dodgeRight
    jmp rememberDodge
dodgeRight:
    movzx eax,barrierXs[edi]
    add eax,7 + CAR_HALF_WIDTH
    mov ebx,roadRight
    sub ebx,CAR_HALF_WIDTH
    cmp eax,ebx
    jle rememberDodge
    movzx eax,barrierXs[edi]
    sub eax,CAR_HALF_WIDTH + 1
rememberDodge:
    mov ebx,roadLeft
    add ebx,CAR_HALF_WIDTH
    cmp eax,ebx
    jge dodgeLeftFits
    mov eax,ebx
dodgeLeftFits:
    mov ebx,roadRight
    sub ebx,CAR_HALF_WIDTH
    cmp eax,ebx
    jle dodgeRightFits
    mov eax,ebx
dodgeRightFits:
    mov cpuTargets[esi],al
    mov cpuWait[esi],25
    ret 4
skipAvoidanceBarrier:
    inc edi
    cmp edi,barrierCount
    jb considerNextBarrier

    mov edi,0
considerNextBooster:
    cmp boosterFlags[edi],0
    je skipTargetBooster
    mov eax,boosterDistances[edi*4]
    sub eax,cpu1Distance[esi*4]
    cmp eax,0
    jl skipTargetBooster
    cmp eax,56
    jg skipTargetBooster
    mov al,boosterXs[edi]
    mov cpuTargets[esi],al
    ret 4
skipTargetBooster:
    inc edi
    cmp edi,boosterCount
    jb considerNextBooster
    jmp considerRandomTurn

considerRandomTurn:
    mov al,cpu1X[esi]
    cmp al,cpuTargets[esi]
    jne targetChosen            ; finish the current movement before choosing again
    cmp cpuWait[esi],0
    je chooseRandomTurn
    dec cpuWait[esi]
    ret 4
chooseRandomTurn:
    mov eax,31
    call RandomRange
    add al,20
    mov cpuWait[esi],al          ; wait 20..50 updates before the next decision
    mov eax,3
    call RandomRange            ; 0 = stay, 1 = left, 2 = right
    cmp eax,0
    je targetChosen
    movzx ebx,cpu1X[esi]
    cmp eax,1
    je chooseLeft
    add ebx,10
    mov eax,roadRight
    sub eax,CAR_HALF_WIDTH
    cmp ebx,eax
    jbe saveRandomTarget
    mov ebx,eax
    jmp saveRandomTarget
chooseLeft:
    sub ebx,10
    mov eax,roadLeft
    add eax,CAR_HALF_WIDTH
    cmp ebx,eax
    jge saveRandomTarget        ; leave room for both white tyres
    mov ebx,eax
saveRandomTarget:
    mov cpuTargets[esi],bl
targetChosen:
    ret 4
ChooseCPUTarget ENDP


; StepCPU: move TOWARD the chosen target by at most one column.
; Stack: CPU index. AL holds the proposed X internally; EDI checks other CPUs.
; Check the wait counter, other cars, the player, and the barrier before moving.
; On success, update X; main has erased the old cars and will redraw them.
StepCPU PROC, argCPU:DWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov esi,argCPU
    cmp cpuStepWait[esi],0
    je prepareCPUStep
    dec cpuStepWait[esi]
    ret 4
prepareCPUStep:
    mov cpuStepWait[esi],1
    mov al,cpu1X[esi]
    cmp al,cpuTargets[esi]
    je cpuStepDone
    jb stepRight
    dec al
    jmp checkCPUSpace
stepRight:
    inc al
checkCPUSpace:
    ; Check the full car rectangle, including cars partly off screen.
    mov edi,0
checkOtherCPU:
    cmp edi,esi
    je nextOtherCPU
    mov ebx,cpuY[edi*4]
    sub ebx,cpuY[esi*4]
    cmp ebx,-CAR_HEIGHT + 1
    jl nextOtherCPU
    cmp ebx,CAR_HEIGHT - 1
    jg nextOtherCPU
    movzx ebx,al
    movzx ecx,cpu1X[edi]
    sub ebx,ecx
    cmp ebx,-CAR_HALF_WIDTH * 2
    jl nextOtherCPU
    cmp ebx,CAR_HALF_WIDTH * 2
    jle cpuStepBlocked
nextOtherCPU:
    inc edi
    cmp edi,4
    jb checkOtherCPU
    movzx ebx,yPos
    sub ebx,cpuY[esi*4]
    cmp ebx,-CAR_HEIGHT + 1
    jl checkBarrierSpace
    cmp ebx,CAR_HEIGHT - 1
    jg checkBarrierSpace
    movzx ebx,al
    movzx ecx,xPos
    sub ebx,ecx
    cmp ebx,-CAR_HALF_WIDTH * 2
    jl checkBarrierSpace
    cmp ebx,CAR_HALF_WIDTH * 2
    jle cpuStepBlocked
checkBarrierSpace:
    push eax
    push esi
    call BarrierBlocksStep
    jc cpuStepBlocked
    mov cpu1X[esi],al
cpuStepDone:
    ret 4
cpuStepBlocked:
    mov al,cpu1X[esi]
    mov cpuTargets[esi],al
    mov cpuWait[esi],10
    ret 4
StepCPU ENDP

; Stack: CPU index and proposed X. Preserve AL and return the carry flag.
BarrierBlocksStep PROC USES eax ebx ecx edx edi, argCPU:DWORD, argProposedX:DWORD
    ; Inputs are named stack arguments; RET 8 removes them.
    mov esi,argCPU
    mov eax,argProposedX
    movzx ecx,al
    mov edx,cpu1Distance[esi*4]
    mov edi,0
checkStepBarrier:
    cmp edx,barrierDistances[edi*4]
    jg nextStepBarrier
    mov eax,edx
    add eax,2 + CAR_SPAN
    cmp eax,barrierDistances[edi*4]
    jl nextStepBarrier
    movzx ebx,barrierXs[edi]
    sub ebx,CAR_HALF_WIDTH
    cmp ecx,ebx
    jb nextStepBarrier
    add ebx,6 + CAR_HALF_WIDTH * 2
    cmp ecx,ebx
    ja nextStepBarrier
    stc
    ret 8
nextStepBarrier:
    inc edi
    cmp edi,barrierCount
    jb checkStepBarrier
    clc
    ret 8
BarrierBlocksStep ENDP




; ======================================================================
; 6. CRASH PAUSES: TIMING AND CPU COLLISIONS
; ======================================================================

; Each car has its own clock. Never Delay for the whole penalty: that would freeze
; the whole game. Subtracting timestamps also handles GetTickCount wrapping.
UpdateCrashTimers PROC
    mov esi,0
nextCrashTimer:
    cmp crashActive[esi],0
    je crashTimerChecked
    call GetTickCount
    sub eax,crashStarted[esi*4]
    cmp eax,HIT_DURATION_MS
    jb crashTimerChecked
    mov crashActive[esi],0        ; normal movement resumes without resetting progress
crashTimerChecked:
    inc esi
    cmp esi,5
    jb nextCrashTimer
    ret
UpdateCrashTimers ENDP





; All CPU/barrier checks use world progress, including offscreen cars.
; Contact flags belong to individual barrier/car pairs.
CheckCPUObstacles PROC USES eax ebx ecx edx esi edi ebp
    mov esi,1
checkNextCPUBarrier:
    push esi
    call CheckCarBarriers       ; same world-distance rule as the player, even offscreen
    inc esi
    cmp esi,5
    jb checkNextCPUBarrier
    ret
CheckCPUObstacles ENDP

; Stack: car index. Barriers occupy [distance-2, distance], and seven X columns.
; Compare the swept old/new distance interval so boosts cannot skip a barrier.
CheckCarBarriers PROC USES eax ebx ecx edx edi, argCar:DWORD
    LOCAL barrierCarX:DWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov esi,argCar
    cmp finishPlace[esi],0
    jne carBarriersChecked
    cmp crashActive[esi],0
    jne carBarriersChecked
    push esi
    call ReadCollisionPosition
    mov barrierCarX,ebx                ; hold car X
    mov ecx,eax                ; hold current progress
    mov edi,0
nextCarBarrier:
    imul edx,edi,5
    add edx,esi                ; contact slot = barrier index * 5 + car index
    movzx ebx,barrierXs[edi]
    sub ebx,CAR_HALF_WIDTH
    cmp barrierCarX,ebx
    jb clearBarrierPair
    add ebx,6 + CAR_HALF_WIDTH * 2
    cmp barrierCarX,ebx
    ja clearBarrierPair
    mov eax,collisionOldDistance[esi*4]
    mov ebx,ecx
    cmp eax,ebx
    jle barrierDistanceRange
    xchg eax,ebx
barrierDistanceRange:
    cmp eax,barrierDistances[edi*4]
    jg clearBarrierPair
    add ebx,2 + CAR_SPAN
    cmp ebx,barrierDistances[edi*4]
    jl clearBarrierPair
    cmp barrierContacts[edx],1
    je nextBarrierPair
    mov barrierContacts[edx],1
    inc barrierHits[esi*4]      ; count the player and CPUs by the same rule
    mov eax,BARRIER_HIT_POINTS
    push eax
    push esi
    call ApplyHitPenalty
    ret 4                        ; one barrier impact stops this car for the frame
clearBarrierPair:
    mov barrierContacts[edx],0
nextBarrierPair:
    inc edi
    cmp edi,barrierCount
    jb nextCarBarrier
carBarriersChecked:
    ret 4
CheckCarBarriers ENDP




; Read a car's current WORLD position, including an immediate player key move.
; Stack: car index. Output: EAX = progress, EBX = X.
ReadCollisionPosition PROC USES ecx, argCar:DWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov esi,argCar
    cmp esi,0
    jne readCPUCollisionPosition
    mov eax,28
    movzx ecx,yPos
    sub eax,ecx
    add eax,eax
    add eax,roadDistance
    movzx ebx,xPos
    ret 4
readCPUCollisionPosition:
    mov eax,distanceTravelled[esi*4]
    movzx ebx,cpu1X[esi-1]
    ret 4
ReadCollisionPosition ENDP


; Call BEFORE a batch of forward movement, CPU steering, or a player key move.
; These lists are separate from previousDistance, which pickups/finishes still use.
SaveCollisionPositions PROC USES eax ebx ecx esi
    mov esi,0
saveNextCollisionPosition:
    push esi
    call ReadCollisionPosition
    mov collisionOldDistance[esi*4],eax
    mov collisionOldX[esi*4],ebx
    inc esi
    cmp esi,5
    jb saveNextCollisionPosition
    ret
SaveCollisionPositions ENDP


; Check ten distinct pairs AFTER movement. Each batch changes one axis:
; forward movement changes progress; steering changes X. Test the interval
; between old/new relative positions, so cars cannot jump through each other.
CheckCarCollisions PROC USES eax ebx ecx edx esi edi ebp
    mov esi,0
readNewCollisionPositions:
    push esi
    call ReadCollisionPosition
    mov collisionNewDistance[esi*4],eax
    mov collisionNewX[esi*4],ebx
    inc esi
    cmp esi,5
    jb readNewCollisionPositions

    mov esi,0                  ; first car in the pair
nextCollisionCar:
    mov edi,esi
    inc edi                    ; second car always has a greater index
checkCollisionPair:
    imul ebp,esi,5
    add ebp,edi
    cmp finishPlace[esi],0
    jne clearCarContact
    cmp finishPlace[edi],0
    jne clearCarContact        ; finished cars coast without affecting active racers

    mov eax,collisionOldX[esi*4]
    sub eax,collisionOldX[edi*4]
    mov ebx,collisionNewX[esi*4]
    sub ebx,collisionNewX[edi*4]
    cmp eax,ebx
    jle compareCollisionX
    xchg eax,ebx               ; EAX = lower relative X, EBX = upper relative X
compareCollisionX:
    cmp eax,CAR_HALF_WIDTH * 2
    jg clearCarContact
    cmp ebx,-CAR_HALF_WIDTH * 2
    jl clearCarContact         ; the five-column bodies never overlap

    mov eax,collisionOldDistance[esi*4]
    sub eax,collisionOldDistance[edi*4]
    mov ebx,collisionNewDistance[esi*4]
    sub ebx,collisionNewDistance[edi*4]
    cmp eax,ebx
    jle compareCollisionDistance
    xchg eax,ebx
compareCollisionDistance:
    cmp eax,CAR_SPAN + 1
    jg clearCarContact
    cmp ebx,-CAR_SPAN - 1
    jl clearCarContact         ; include all four rows and rounded screen positions

    cmp carContact[ebp],1
    je nextCollisionPair       ; same continuing contact: charge only once
    mov carContact[ebp],1
    inc carCollisionHits[esi*4]
    inc carCollisionHits[edi*4] ; one hit for each car in this new contact
    mov eax,CAR_HIT_POINTS
    push eax
    push esi
    call ApplyHitPenalty
    push esi
    mov esi,edi
    mov eax,CAR_HIT_POINTS
    push eax
    push esi
    call ApplyHitPenalty       ; both unfinished cars receive the same penalty
    pop esi
    jmp nextCollisionPair
clearCarContact:
    mov carContact[ebp],0       ; separation permits a future NEW contact
nextCollisionPair:
    inc edi
    cmp edi,5
    jb checkCollisionPair
    inc esi
    cmp esi,4
    jb nextCollisionCar
    ret
CheckCarCollisions ENDP


; A car stays inside the road, but reaching its steering limit counts as a hit.
; Player steps by five: from the current starting grid its limits are X=40/80.
; CPUs step by one in Level 2: their limits use the selected roadLeft/roadRight.
; Latch the edge until the car moves inward: repeated frames/keys cost nothing.
CheckBoundaryContacts PROC USES eax ecx edx esi
    mov esi,0                  ; shared car index: player 0, CPUs 1..4
nextBoundaryCar:
    cmp finishPlace[esi],0
    jne clearBoundaryContact   ; finished cars continue coasting without penalties
    cmp esi,0
    jne checkCPUBoundary
    movzx eax,xPos
    mov ecx,roadLeft
    add ecx,CAR_HALF_WIDTH
    cmp eax,ecx
    jbe touchingLeftBoundary   ; the outer tyre touches the road limit
    mov ecx,roadRight
    sub ecx,CAR_HALF_WIDTH
    cmp eax,ecx
    jae touchingRightBoundary
    jmp clearBoundaryContact
checkCPUBoundary:
    movzx eax,cpu1X[esi-1]
    mov ecx,roadLeft
    add ecx,CAR_HALF_WIDTH
    cmp eax,ecx
    jbe touchingLeftBoundary
    mov ecx,roadRight
    sub ecx,CAR_HALF_WIDTH
    cmp eax,ecx
    jae touchingRightBoundary
    jmp clearBoundaryContact
touchingLeftBoundary:
    mov al,1
    jmp checkBoundaryContact
touchingRightBoundary:
    mov al,2
checkBoundaryContact:
    cmp boundaryContact[esi],al
    je nextBoundaryCheck       ; same continuous contact: do not deduct/restart pause
    mov boundaryContact[esi],al
    inc boundaryHits[esi*4]     ; holding the same edge never adds more hits
    mov eax,BOUNDARY_HIT_POINTS
    push eax
    push esi
    call ApplyHitPenalty       ; existing timed crash, boost cancel and zero floor
    jmp nextBoundaryCheck
clearBoundaryContact:
    mov boundaryContact[esi],0 ; moving away rearms the next edge hit
nextBoundaryCheck:
    inc esi
    cmp esi,5
    jb nextBoundaryCar
    ret
CheckBoundaryContacts ENDP


; Stack: affected car and point deduction.
; Compare BEFORE subtracting: unsigned scores must never wrap below zero.
; A new hit can deduct points during an existing crash, but does not restart it.
ApplyHitPenalty PROC USES eax ecx edx, argCar:DWORD, argPoints:DWORD
    ; Inputs are named stack arguments; RET 8 removes them.
    mov esi,argCar
    mov eax,argPoints
    cmp carScores[esi*4],eax
    jae subtractHitPoints
    mov eax,carScores[esi*4]    ; cannot deduct more points than the car has
subtractHitPoints:
    sub carScores[esi*4],eax
    add pointsLost[esi*4],eax   ; a hit at score 0 counts as a hit, but loses 0 points
applyHitPause:
    mov boostActive[esi],0
    cmp crashActive[esi],0
    jne showHitFeedback
    call GetTickCount
    mov crashStarted[esi*4],eax
    mov crashActive[esi],1
showHitFeedback:
    cmp esi,0
    jne stopHitCPUSteering
    mov eax,SOUND_CRASH
    push eax
    call QueueSound            ; all player hits: cars, barriers AND road boundaries
    call UpdateRaceAudio       ; a collision also cancels the boost sound
    mov hitFrames,25
    ret 8
stopHitCPUSteering:
    mov al,cpu1X[esi-1]
    mov cpuTargets[esi-1],al
    mov cpuWait[esi-1],20
    ret 8
ApplyHitPenalty ENDP


; ======================================================================
; 7. YELLOW BOOSTER: COLLECTION, THREE-SECOND TIMER, AND DISPLAY
; ======================================================================

; Timing does not change Delay: each car gets its own speed and expiry time.
UpdateBoostTimer PROC USES eax ebx ecx edx esi
    call GetTickCount
    mov ebx,eax                ; read the clock once for all five cars
    mov esi,0
nextBoostTimer:
    cmp boostActive[esi],0
    je skipBoostTimer
    mov eax,ebx
    sub eax,boostStarted[esi*4]
    cmp eax,BOOST_DURATION_MS  ; everyone gets the same three-second boost
    jb skipBoostTimer
    mov boostActive[esi],0
skipBoostTimer:
    inc esi
    cmp esi,5
    jb nextBoostTimer
    ret
UpdateBoostTimer ENDP


; Pickup respawns and car boost durations are independent timers.
; Keep the original X/distance so trailing cars can collect a returning item,
; even when it is behind the player's camera. No Delay: the race keeps running.
UpdateBoosterRespawns PROC USES eax ebx ecx edx edi
    call GetTickCount
    mov ebx,eax                ; one clock reading for all booster items
    mov edi,0
nextBoosterRespawn:
    cmp boosterFlags[edi],0
    jne skipBoosterRespawn     ; an available pickup stays visible until collected
    mov eax,ebx
    sub eax,boosterPickedAt[edi*4] ; unsigned subtraction also handles clock wrap
    cmp eax,BOOSTER_RESPAWN_MS
    jb skipBoosterRespawn
    mov boosterFlags[edi],1
skipBoosterRespawn:
    inc edi
    cmp edi,boosterCount
    jb nextBoosterRespawn
    ret
UpdateBoosterRespawns ENDP


; Every booster keeps its own fixed track distance and availability flag.
; MoveBooster only erases old drawings and computes new camera-relative rows.
MoveBooster PROC USES eax ebx ecx edx edi esi
    mov esi,0
moveNextBooster:
    mov eax,boosterYs[esi*4]
    movzx ebx,boosterXs[esi]
    mov ecx,white
    mov edi,OFFSET pickupBlank
    push edi
    push ecx
    push ebx
    push eax
    call PaintPickup           ; erase both old rows before moving the camera
    mov eax,roadDistance
    sub eax,boosterDistances[esi*4]
    sar eax,1
    add eax,28
    mov boosterYs[esi*4],eax
    inc esi
    cmp esi,boosterCount
    jb moveNextBooster
    ret
MoveBooster ENDP




; Stack: item index. These working fields keep collection code readable.
LoadBooster PROC USES eax, argBooster:DWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov edi,argBooster
    mov activeBooster,edi
    mov al,boosterXs[edi]
    mov boosterX,al
    mov eax,boosterYs[edi*4]
    mov boosterY,eax
    mov eax,boosterDistances[edi*4]
    mov boosterDistance,eax
    mov al,boosterFlags[edi]
    mov boosterAvailable,al
    ret 4
LoadBooster ENDP


; Keyboard movement can also put the player directly on the yellow B.
; Forward crossings use CheckRaceBoosters. This handles direct contact after WASD.
; Iterate the level's booster list; the original check below handles one item.
CheckPlayerBooster PROC USES eax edx edi
    mov edi,0
nextCheckPlayerBoosterItem:
    push edi
    call LoadBooster
    call OneCheckPlayerBooster
    inc edi
    cmp edi,boosterCount
    jb nextCheckPlayerBoosterItem
    ret
CheckPlayerBooster ENDP


OneCheckPlayerBooster PROC USES eax ebx ecx edx esi
    cmp crashActive[0],0
    jne boosterChecked
    cmp finishPlace[0],0
    jne boosterChecked
    cmp boosterAvailable,0
    je boosterChecked
    mov esi,0
    push esi
    call ReadCollisionPosition
    movzx ecx,boosterX
    mov edx,boosterDistance
    push edx
    push ecx
    push ebx
    push eax
    call TouchesPickup
    jnc boosterChecked
    push esi
    call StartCarBoost
boosterChecked:
    ret
OneCheckPlayerBooster ENDP


; Remember positions before advancing, so a fast car cannot jump over a pickup.
; The player can change Y between frames, so refresh their distance first.
RememberCarProgress PROC USES eax ecx esi
    mov eax,28
    movzx ecx,yPos
    sub eax,ecx
    add eax,eax
    add eax,roadDistance
    mov distanceTravelled,eax
    mov esi,0
rememberNextCar:
    mov eax,distanceTravelled[esi*4]
    mov previousDistance[esi*4],eax
    inc esi
    cmp esi,5
    jb rememberNextCar
    ret
RememberCarProgress ENDP


; Compare each car's old/new distance with the pickup's fixed track distance.
; ESI uses the shared car index: 0 = player, 1..4 = CPUs.
; Iterate the level's booster list; the original check below handles one item.
CheckRaceBoosters PROC USES eax edx edi
    mov edi,0
nextCheckRaceBoostersItem:
    push edi
    call LoadBooster
    call OneCheckRaceBoosters
    inc edi
    cmp edi,boosterCount
    jb nextCheckRaceBoostersItem
    ret
CheckRaceBoosters ENDP


OneCheckRaceBoosters PROC USES eax ebx ecx edx esi edi ebp
    cmp boosterAvailable,0
    je raceBoostersChecked
    mov edi,-1                 ; -1 means nobody reached the pickup this frame
    mov ebp,ARRIVAL_SCALE + 1   ; best arrival time; valid values are 0..12
    mov esi,0
checkNextBoostCar:
    cmp completedLaps[esi],RACE_LAPS
    jae nextBoostCar
    cmp crashActive[esi],0
    jne nextBoostCar
    mov al,xPos
    cmp esi,0
    je checkBoostColumn
    mov al,cpu1X[esi-1]
checkBoostColumn:
    movzx eax,al
    movzx edx,boosterX
    sub eax,edx
    cmp eax,-PICKUP_REACH
    jl nextBoostCar
    cmp eax,PICKUP_REACH
    jg nextBoostCar
    mov ebx,previousDistance[esi*4]
    mov ecx,distanceTravelled[esi*4]
    mov eax,boosterDistance
    add eax,3                  ; two pickup rows, including screen-row rounding
    cmp ebx,eax
    ja nextBoostCar                 ; rear already passed the entire pickup
    sub eax,CAR_SPAN + 4        ; first contact is with the nose
    cmp ecx,eax
    jb nextBoostCar
    sub eax,ebx
    jle compareBoostArrivalZero
    sub ecx,ebx
    imul eax,ARRIVAL_SCALE
    xor edx,edx
    div ecx                    ; compare arrival times fairly for all five cars
    jmp compareBoostArrival
compareBoostArrivalZero:
    xor eax,eax                ; already overlapping: arrival time is zero
compareBoostArrival:
    cmp eax,ebp
    jae nextBoostCar           ; an earlier arrival wins; exact ties keep the first
    mov ebp,eax
    mov edi,esi
nextBoostCar:
    inc esi
    cmp esi,5
    jb checkNextBoostCar
    cmp edi,-1
    je raceBoostersChecked
    mov esi,edi
    push esi
    call StartCarBoost         ; ONE winner removes this shared pickup
raceBoostersChecked:
    ret
OneCheckRaceBoosters ENDP


; A CPU can also step sideways onto the pickup after its forward movement.
; Iterate the level's booster list; the original check below handles one item.
CheckCPUBoosterTouches PROC USES eax edx edi
    mov edi,0
nextCheckCPUBoosterTouchesItem:
    push edi
    call LoadBooster
    call OneCheckCPUBoosterTouches
    inc edi
    cmp edi,boosterCount
    jb nextCheckCPUBoosterTouchesItem
    ret
CheckCPUBoosterTouches ENDP


OneCheckCPUBoosterTouches PROC USES eax ebx ecx edx esi
    mov esi,1
nextCPUBoostTouch:
    cmp boosterAvailable,0
    je cpuBoostTouchesDone
    cmp finishPlace[esi],0
    jne skipCPUBoostTouch
    cmp crashActive[esi],0
    jne skipCPUBoostTouch
    push esi
    call ReadCollisionPosition
    movzx ecx,boosterX
    mov edx,boosterDistance
    push edx
    push ecx
    push ebx
    push eax
    call TouchesPickup
    jnc skipCPUBoostTouch
    push esi
    call StartCarBoost
skipCPUBoostTouch:
    inc esi
    cmp esi,5
    jb nextCPUBoostTouch
cpuBoostTouchesDone:
    ret
OneCheckCPUBoosterTouches ENDP


; Stack: collecting car index 0..4. All cars use this same reward.
StartCarBoost PROC USES eax ecx edx, argCar:DWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov esi,argCar
    mov boosterAvailable,0     ; no second car can take the same pickup
    mov edx,activeBooster
    mov boosterFlags[edx],0
    call GetTickCount
    mov boostStarted[esi*4],eax
    mov edx,activeBooster       ; GetTickCount may change EDX: reload the item index
    mov boosterPickedAt[edx*4],eax ; ten-second respawn belongs to THIS pickup
    mov boostActive[esi],1      ; four units/update until its three-second timer expires
    cmp esi,0
    jne boostSoundDone
    call UpdateRaceAudio       ; loop the player's boost clip until the boost ends
boostSoundDone:
    ret 4
StartCarBoost ENDP


; Iterate the level's booster list; the original check below handles one item.
DrawBooster PROC USES eax edx edi
    mov edi,0
nextDrawBoosterItem:
    push edi
    call LoadBooster
    call OneDrawBooster
    inc edi
    cmp edi,boosterCount
    jb nextDrawBoosterItem
    ret
DrawBooster ENDP


OneDrawBooster PROC USES eax ebx ecx edi
    cmp boosterAvailable,0
    je boosterNotVisible
    mov eax,boosterY
    movzx ebx,boosterX
    mov ecx,brown              ; the standard console's closest shade to orange
    mov edi,OFFSET boostArt
    push edi
    push ecx
    push ebx
    push eax
    call PaintPickup
boosterNotVisible:
    ret
OneDrawBooster ENDP


; Row 0, column 100 leaves all five scores and HIT! clear.
DrawBoostIndicator PROC
    mov eax,white + (black * 16)
    mov edx,OFFSET strNoBoost
    cmp boostActive[0],0
    je paintBoostIndicator
    mov eax,white + (brown * 16)
    mov edx,OFFSET strBoost
paintBoostIndicator:
    call SetTextColor
    push edx
    mov dl,100
    mov dh,0
    call Gotoxy
    pop edx
    call WriteString
    mov eax,white + (black * 16)
    call SetTextColor
    ret
DrawBoostIndicator ENDP



; ======================================================================
; 8. COINS: SETUP, DRAWING, AND COLLECTION
; ======================================================================

; Prepare every lap at startup: 8 coins in Level 1, 14 in Level 2.
; Retaining all three layouts lets trailing CPUs collect earlier-lap coins too.
InitializeCoins PROC USES eax ebx ecx edx esi
    mov esi,0
nextCoinColumn:
    mov eax,esi
    xor edx,edx
    div coinsPerLap            ; quotient = lap index, remainder = coin in that lap
    imul eax,lapDistance
    mov ebx,eax
    mov ecx,edx
    mov eax,lapDistance
    xor edx,edx
    div coinsPerLap
    and eax,0FFFFFFFEh         ; even spacing keeps pickups on whole screen rows
    imul eax,ecx               ; evenly spread the active count within the lap
    add eax,ebx
    add eax,30
    mov coinDistance[esi*4],eax
    mov edx,eax
    push edx
    call ChoosePickupColumn    ; random X, away from limits/barriers/other boosters
    mov coinX[esi],al
    mov coinAvailable[esi],1
    inc esi
    cmp esi,coinCount
    jb nextCoinColumn
    call PositionCoins
    ret
InitializeCoins ENDP


; Convert track distances into signed screen rows without moving the coins.
PositionCoins PROC USES eax esi
    mov esi,0
nextCoinRow:
    mov eax,roadDistance
    sub eax,coinDistance[esi*4]
    sar eax,1
    add eax,28
    mov coinY[esi*4],eax
    inc esi
    cmp esi,coinCount
    jb nextCoinRow
    ret
PositionCoins ENDP


; Erase old rows before progress changes. Redraw the scenery afterward in main.
EraseCoins PROC USES eax ebx ecx edi esi
    mov esi,0
eraseNextCoin:
    mov eax,coinY[esi*4]
    movzx ebx,coinX[esi]
    mov ecx,white
    mov edi,OFFSET pickupBlank
    push edi
    push ecx
    push ebx
    push eax
    call PaintPickup
    inc esi
    cmp esi,coinCount
    jb eraseNextCoin
    ret
EraseCoins ENDP


DrawCoins PROC USES eax ebx ecx edi esi
    mov esi,0
drawNextCoin:
    cmp coinAvailable[esi],0
    je skipCoinDraw
    mov eax,coinY[esi*4]
    movzx ebx,coinX[esi]
    mov ecx,lightGreen
    mov edi,OFFSET coinArt
    push edi
    push ecx
    push ebx
    push eax
    call PaintPickup
skipCoinDraw:
    inc esi
    cmp esi,coinCount
    jb drawNextCoin
    ret
DrawCoins ENDP


; Stack: bottom row, centre column, colour and picture address.
; The picture contains two consecutive strings (3 characters plus zero each).
; Supplying pickupBlank draws spaces instead; each row is clipped to 1..28.
PaintPickup PROC USES eax ebx ecx edx esi edi, argBottom:SDWORD, argCentre:DWORD, argColor:DWORD, argPicture:PTR BYTE
    ; Inputs are named stack arguments; RET 16 removes them.
    mov eax,argBottom
    mov ebx,argCentre
    mov ecx,argColor
    mov edi,argPicture
    mov pickupPaintY,eax
    dec ebx
    mov pickupPaintX,ebx
    mov eax,ecx
    call SetTextColor
    xor esi,esi
paintNextPickupRow:
    mov ebx,pickupPaintY
    dec ebx
    add ebx,esi
    cmp ebx,1
    jl nextPickupArtRow
    cmp ebx,28
    jg nextPickupArtRow
    mov edx,pickupPaintX
    mov eax,ebx
    mov dh,al
    call Gotoxy
    mov edx,edi
    cmp edi,OFFSET pickupBlank
    je pickupRowReady
    lea edx,[edi+esi*4]
pickupRowReady:
    call WriteString
nextPickupArtRow:
    inc esi
    cmp esi,2
    jb paintNextPickupRow
    ret 16
PaintPickup ENDP



; EDI = coin index; ESI = car index (player 0, CPUs 1..4).
; Compare old/new distances so a two-row boost cannot jump over a coin.
; If several cars cross in one frame, the earliest arrival takes it.
CheckCoinCrossings PROC USES eax ebx ecx edx esi edi ebp
    mov edi,0
checkNextCoinCrossing:
    cmp coinAvailable[edi],0
    je nextCrossingCoin
    mov ebp,-1                 ; no collecting car found yet
    mov coinBestTime,ARRIVAL_SCALE + 1
    mov esi,0
checkNextCoinCar:
    cmp finishPlace[esi],0
    jne nextCrossingCar
    cmp crashActive[esi],0
    jne nextCrossingCar
    mov al,xPos
    cmp esi,0
    je compareCoinColumn
    mov al,cpu1X[esi-1]
compareCoinColumn:
    movzx eax,al
    movzx edx,coinX[edi]
    sub eax,edx
    cmp eax,-PICKUP_REACH
    jl nextCrossingCar
    cmp eax,PICKUP_REACH
    jg nextCrossingCar
    mov ebx,previousDistance[esi*4]
    mov ecx,distanceTravelled[esi*4]
    mov eax,coinDistance[edi*4]
    add eax,3                  ; two pickup rows, including screen-row rounding
    cmp ebx,eax
    ja nextCrossingCar                 ; rear already passed the entire pickup
    sub eax,CAR_SPAN + 4        ; first contact is with the nose
    cmp ecx,eax
    jb nextCrossingCar
    sub eax,ebx
    jle compareCoinArrivalZero
    sub ecx,ebx
    imul eax,ARRIVAL_SCALE
    xor edx,edx
    div ecx                    ; compare arrival times fairly for all five cars
    jmp compareCoinArrival
compareCoinArrivalZero:
    xor eax,eax                ; already overlapping: arrival time is zero
compareCoinArrival:
    cmp eax,coinBestTime
    jae nextCrossingCar        ; exact ties retain the earlier car index
    mov coinBestTime,eax
    mov ebp,esi
nextCrossingCar:
    inc esi
    cmp esi,5
    jb checkNextCoinCar
    cmp ebp,-1
    je nextCrossingCoin
    add carScores[ebp*4],COIN_POINTS
    inc coinsCollected[ebp*4]   ; count only the winning collector
    mov coinAvailable[edi],0   ; remove once, so another car cannot score from it
    cmp ebp,0
    jne nextCrossingCoin
    mov eax,SOUND_COIN
    push eax
    call QueueSound            ; only the winning collector can trigger the ping
nextCrossingCoin:
    inc edi
    cmp edi,coinCount
    jb checkNextCoinCrossing
    ret
CheckCoinCrossings ENDP


; Direct contact after sideways steering (also called after player keyboard moves).
; Forward crossings have already been resolved by CheckCoinCrossings.
CheckCoinTouches PROC USES eax ebx ecx edx esi edi
    mov edi,0
nextCoinTouch:
    cmp coinAvailable[edi],0
    je skipCoinTouch
    mov esi,0
nextCarCoinTouch:
    cmp finishPlace[esi],0
    jne skipCarCoinTouch
    cmp crashActive[esi],0
    jne skipCarCoinTouch
    push esi
    call ReadCollisionPosition ; EAX = current progress, EBX = centre X
    movzx ecx,coinX[edi]
    mov edx,coinDistance[edi*4]
    push edx
    push ecx
    push ebx
    push eax
    call TouchesPickup
    jnc skipCarCoinTouch
    add carScores[esi*4],COIN_POINTS
    inc coinsCollected[esi*4]
    mov coinAvailable[edi],0
    cmp esi,0
    jne skipCoinTouch
    mov eax,SOUND_COIN
    push eax
    call QueueSound
    jmp skipCoinTouch
skipCarCoinTouch:
    inc esi
    cmp esi,5
    jb nextCarCoinTouch
skipCoinTouch:
    inc edi
    cmp edi,coinCount
    jb nextCoinTouch
    ret
CheckCoinTouches ENDP

; Stack: car progress, car centre X, pickup centre X and pickup progress.
; Carry is set only when their complete rectangles overlap.
TouchesPickup PROC USES eax ebx, argCarProgress:DWORD, argCarX:DWORD, argItemX:DWORD, argItemProgress:DWORD
    ; Inputs are named stack arguments; RET 16 removes them.
    mov eax,argCarProgress
    mov ebx,argCarX
    mov ecx,argItemX
    mov edx,argItemProgress
    sub ebx,ecx
    cmp ebx,-PICKUP_REACH
    jl pickupNotTouched
    cmp ebx,PICKUP_REACH
    jg pickupNotTouched
    sub eax,edx
    cmp eax,-CAR_SPAN - 1
    jl pickupNotTouched
    cmp eax,3
    jg pickupNotTouched
    stc
    ret 16
pickupNotTouched:
    clc
    ret 16
TouchesPickup ENDP


; ======================================================================
; 9. SCORES: HUD, RESULTS, AND THE SAVED RECORD
; ======================================================================

; Stack: car index. Print a label without changing the caller's index.
WriteCarLabel PROC USES eax edx, argCar:DWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov esi,argCar
    cmp esi,0
    jne writeCPULabel
    mov edx,OFFSET playerName
    call WriteString
    mov edx,OFFSET strColon
    call WriteString
    ret 4
writeCPULabel:
    mov edx,OFFSET strCPU
    call WriteString
    mov eax,esi
    call WriteDec
    mov edx,OFFSET strColon
    call WriteString
    ret 4
WriteCarLabel ENDP


; Scores occupy columns 0..79; BOOST! at 100 and HIT! at 110 stay separate.
DrawScoreHUD PROC USES eax edx esi
    mov eax,white + (black * 16)
    call SetTextColor
    xor edx,edx
    call Gotoxy
    mov edx,OFFSET scoreHUDBlank
    call WriteString
    xor edx,edx
    call Gotoxy
    mov esi,0
    push esi
    call WriteCarLabel         ; full username and player's score stay visible
    mov eax,carScores[0]
    call WriteDec
    mov edx,OFFSET strGap
    call WriteString
    mov esi,1
nextHUDScore:
    mov edx,OFFSET strCPUShort  ; compact C1:score labels fit beside a 19-char username
    call WriteString
    mov eax,esi
    call WriteDec
    mov edx,OFFSET strHUDColon
    call WriteString
    mov eax,carScores[esi*4]
    call WriteDec
    mov edx,OFFSET strGap
    call WriteString
    inc esi
    cmp esi,5
    jb nextHUDScore
    ret
DrawScoreHUD ENDP




; Results appear only after all five crossings have been recorded.
; Each car gets its own row, so all four CPU places are always shown.
ShowRaceResults PROC
    mov eax,AUDIO_RESULTS
    push eax
    call SetAudioMode          ; stop racing audio, allow the final clip to finish
    call SaveScoreRecord       ; only the HUMAN player's personal best is stored
    mov eax,white + (black * 16)
    call SetTextColor
    call Clrscr
    mov dl,25
    mov dh,2
    call Gotoxy
    mov edx,OFFSET strLevel
    call WriteString
    movzx eax,currentLevel
    call WriteDec
    mov dl,25
    mov dh,4
    call Gotoxy
    mov edx,OFFSET strResults
    call WriteString
    mov edx,OFFSET strLapUnits
    call WriteString
    mov eax,lapDistance
    call WriteDec
    mov dl,25
    mov dh,6
    call Gotoxy
    mov edx,OFFSET strWinner
    call WriteString
    movzx esi,winnerCar
    push esi
    call WriteCarName

    call DrawResultHeaders
    call DrawFinalPositions

    mov dl,3
    mov dh,17
    call Gotoxy
    mov edx,OFFSET strStatsNote
    call WriteString
    mov dl,25
    mov dh,18
    call Gotoxy
    mov edx,OFFSET strPersonalBest
    call WriteString
    mov eax,currentUser
    imul eax,USER_RECORD_BYTES
    mov eax,DWORD PTR userTable[eax+USERNAME_BYTES]
    call WriteDec

    mov dl,25
    mov dh,20
    call Gotoxy
    mov edx,OFFSET strRecord
    call WriteString
    call WriteStoredRecord
    cmp recordSaveFailed,0
    je resultExitPrompt
    call Crlf
    mov edx,OFFSET strSaveError
    call WriteString
resultExitPrompt:
    mov dl,3
    mov dh,22
    call Gotoxy
    mov edx,OFFSET strLostNote
    call WriteString
    mov dl,25
    mov dh,25
    call Gotoxy
    mov edx,OFFSET strFinalOptions
    cmp currentLevel,1
    jne paintResultOptions
    mov edx,OFFSET strNextOptions
paintResultOptions:
    call WriteString
waitResultExit:
    call ReadChar             ; all racing and animation have ended
    cmp al,"n"
    je chooseNextLevel
    cmp al,"N"
    je chooseNextLevel
    cmp al,"r"
    je chooseRaceAgain
    cmp al,"R"
    je chooseRaceAgain
    cmp al,"x"
    je chooseResultMenu
    cmp al,"X"
    jne waitResultExit
chooseResultMenu:
    mov resultAction,0
    jmp raceResultsDone
chooseNextLevel:
    cmp currentLevel,1
    jne waitResultExit
    mov resultAction,1
    jmp raceResultsDone
chooseRaceAgain:
    mov resultAction,2
raceResultsDone:
    ret
ShowRaceResults ENDP


; Fixed rows: Player, CPU 1, CPU 2, CPU 3, CPU 4.
; Read the stored place for that CAR, rather than inferring it from coin scores.
DrawFinalPositions PROC USES eax ebx edx esi
    mov esi,0
nextFinalCar:
    mov ebx,esi
    add ebx,11                 ; all fields for this car use the same row
    mov dh,bl
    mov dl,3
    call Gotoxy
    push esi
    call WriteCarName
    mov dh,bl
    mov dl,26
    call Gotoxy
    movzx eax,finishPlace[esi]
    dec eax
    mov edx,placeLabels[eax*4]
    call WriteString
    mov dl,38
    mov eax,carScores[esi*4]
    push edx
    push ebx
    push eax
    call WriteResultNumber
    mov dl,49
    mov eax,coinsCollected[esi*4]
    push edx
    push ebx
    push eax
    call WriteResultNumber
    mov dl,60
    mov eax,carCollisionHits[esi*4]
    push edx
    push ebx
    push eax
    call WriteResultNumber
    mov dl,73
    mov eax,barrierHits[esi*4]
    push edx
    push ebx
    push eax
    call WriteResultNumber
    mov dl,86
    mov eax,boundaryHits[esi*4]
    push edx
    push ebx
    push eax
    call WriteResultNumber
    mov dl,101
    mov eax,pointsLost[esi*4]
    push edx
    push ebx
    push eax
    call WriteResultNumber
    inc esi
    cmp esi,5
    jb nextFinalCar
    ret
DrawFinalPositions ENDP


; Stack: number, result row and column.
WriteResultNumber PROC USES edx, argNumber:DWORD, argRow:DWORD, argColumn:DWORD
    ; Inputs are named stack arguments; RET 12 removes them.
    mov eax,argNumber
    mov ebx,argRow
    mov edx,argColumn
    mov dh,bl
    call Gotoxy
    call WriteDec
    ret 12
WriteResultNumber ENDP


DrawResultHeaders PROC USES edx esi
    mov esi,0
nextResultHeader:
    mov dl,resultHeaderX[esi]
    mov dh,9
    call Gotoxy
    mov edx,resultHeaderText[esi*4]
    call WriteString
    inc esi
    cmp esi,8
    jb nextResultHeader
    ret
DrawResultHeaders ENDP


; Stack: 0 for Player, 1..4 for a CPU. No score or colon is printed.
WriteCarName PROC USES eax edx, argCar:DWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov esi,argCar
    cmp esi,0
    jne nameCPU
    mov edx,OFFSET playerName
    call WriteString
    ret 4
nameCPU:
    mov edx,OFFSET strCPU
    call WriteString
    mov eax,esi
    call WriteDec
    ret 4
WriteCarName ENDP


; Named-user file: version magic DWORD, count DWORD, then fixed 24-byte records.
; A missing file starts empty; malformed files are protected from replacement.
LoadScoreRecord PROC USES eax ebx ecx edx esi edi
    LOCAL diskBytes:DWORD, diskHigh:DWORD
    mov edx,OFFSET scoreFile
    call OpenInputFile
    cmp eax,INVALID_HANDLE_VALUE
    jne readUserRecords
    call GetLastError
    cmp eax,2                  ; a missing file is a normal first launch
    je usersLoaded
    jmp invalidUserFile
readUserRecords:
    mov scoreFileHandle,eax
    mov diskHigh,0
    INVOKE GetFileSize,scoreFileHandle,ADDR diskHigh
    cmp eax,0FFFFFFFFh
    je closeInvalidUserFile
    cmp diskHigh,0
    jne closeInvalidUserFile
    cmp eax,8                  ; magic and record count must both be present
    jb closeInvalidUserFile
    cmp eax,8 + MAX_USERS * USER_RECORD_BYTES
    ja closeInvalidUserFile    ; reject extra bytes instead of reading only a valid prefix
    mov diskBytes,eax
    mov ecx,eax
    mov eax,scoreFileHandle
    mov edx,OFFSET usersMagic
    call ReadFromFile
    jc closeInvalidUserFile
    mov userReadBytes,eax
    cmp eax,diskBytes
    jne closeInvalidUserFile
    mov eax,scoreFileHandle
    call CloseFile
    test eax,eax
    jz invalidUserFile
    cmp usersMagic,USER_FILE_MAGIC
    jne invalidUserFile
    cmp usersCount,MAX_USERS
    ja invalidUserFile
    mov eax,usersCount
    imul eax,USER_RECORD_BYTES
    add eax,8
    cmp eax,userReadBytes
    jne invalidUserFile        ; reject truncated, trailing or incompatible records
    xor esi,esi
validateNextUser:
    cmp esi,usersCount
    jae usersLoaded
    imul eax,esi,USER_RECORD_BYTES
    lea edx,userTable[eax]
    push edx
    call NormalizeUsername
    jc invalidUserFile
    xor ebx,ebx
checkDuplicateUser:
    cmp ebx,esi
    jae userRecordValid
    imul eax,ebx,USER_RECORD_BYTES
    lea edi,userTable[eax]
    INVOKE Str_compare,edx,edi
    je invalidUserFile          ; the same normalized username cannot own two records
    inc ebx
    jmp checkDuplicateUser
userRecordValid:
    inc esi
    jmp validateNextUser
closeInvalidUserFile:
    mov eax,scoreFileHandle
    call CloseFile
invalidUserFile:
    mov usersCount,0
    mov userFileError,1         ; protect the old file; show an error instead of overwriting
usersLoaded:
    ret
LoadScoreRecord ENDP


; Compare only the selected human player's score with that username's best.
; Named records live in the game's working directory; unchanged bests aren't rewritten.
SaveScoreRecord PROC USES eax edx
    cmp currentUser,-1
    je personalRecordDone
    mov edx,currentUser
    imul edx,USER_RECORD_BYTES
    mov eax,carScores[0]       ; CPU scores remain in results, not human user records
    cmp eax,DWORD PTR userTable[edx+USERNAME_BYTES]
    jbe savePendingUsers
    mov DWORD PTR userTable[edx+USERNAME_BYTES],eax
    mov usersDirty,1
savePendingUsers:
    call SaveUserTable         ; no disk write for an unchanged existing best
personalRecordDone:
    ret
SaveScoreRecord ENDP



; ======================================================================
; 10. WINNER CELEBRATION: RUNS WITHOUT STOPPING THE GAME LOOP
; ======================================================================

; Erase the previous burst, expand it, and paint it in the next bright color.
; Both bursts stay inside the shoulders, so they never hide racing cars.
DrawCelebration PROC USES eax edx esi
    cmp celebrationActive,0
    je celebrationDrawn
    mov eax,terrainBackground
    call SetTextColor
    mov fireworkChar," "
    call PaintFireworks
    inc celebrationFrames
    mov eax,celebrationFrames
    shr eax,1
    and eax,3
    inc eax
    mov fireworkRadius,al
    call PaintCelebration      ; update above, paint below: resume can paint without ticking
celebrationDrawn:
    ret
DrawCelebration ENDP


; Draw the CURRENT firework phase/banner without changing the animation counters.
PaintCelebration PROC USES eax edx esi
    cmp celebrationActive,0
    je celebrationPainted
    mov eax,celebrationFrames
    shr eax,2
    and eax,3
    mov eax,fireworkColors[eax*4]
    add eax,terrainBackground
    call SetTextColor
    mov fireworkChar,"*"
    call PaintFireworks
    mov eax,white + (black * 16)
    call SetTextColor
    mov dl,BYTE PTR roadLeft
    mov dh,29
    call Gotoxy
    mov edx,OFFSET strWinnerBanner
    call WriteString
    movzx esi,winnerCar
    push esi
    call WriteCarName
    mov edx,OFFSET strFinishBanner
    call WriteString
    mov eax,finishedCount
    call WriteDec
    mov edx,OFFSET strSlashFive
    call WriteString
celebrationPainted:
    ret
PaintCelebration ENDP


; Paint eight rays around (18,8) and (100,12).
; Maximum radius is four: X stays in grass, Y stays within rows 4..16.
; The caller chooses the console color and fireworkChar ("*" or space).
PaintFireworks PROC USES eax ebx edx esi
    movzx ebx,fireworkRadius
    mov esi,0
nextFireworkRay:
    movsx eax,fireworkDX[esi]
    imul eax,ebx
    add eax,18
    mov dl,al
    movsx eax,fireworkDY[esi]
    imul eax,ebx
    add eax,8
    mov dh,al
    call Gotoxy
    mov al,fireworkChar
    call WriteChar
    add dl,82                  ; same ray, shifted to the right-hand shoulder
    add dh,4
    call Gotoxy
    mov al,fireworkChar
    call WriteChar
    inc esi
    cmp esi,8
    jb nextFireworkRay
    ret
PaintFireworks ENDP



; ======================================================================
; 11. LEVEL SETTINGS, RESET, AND SCENERY
; ======================================================================

; Level 2 changes data/settings; the same race loop runs both levels.
ConfigureLevel PROC USES eax ecx
    mov lapDistance,LEVEL1_LAP_DISTANCE
    mov roadLeft,39
    mov roadRight,80
    mov roadWidth,42
    mov coinsPerLap,8
    mov coinCount,24
    mov barriersPerLap,3
    mov barrierCount,9
    mov boostersPerLap,2
    mov boosterCount,6
    mov barrierFirst,88
    mov barrierSpacing,86
    mov boosterFirst,124
    mov boosterSpacing,174
    mov pickupFirst,45
    mov pickupColumns,7
    mov terrainBackground,green * 16
    mov laneColumns[0],49
    mov laneColumns[1],60
    mov laneColumns[2],70
    cmp currentLevel,2
    jne sizeRoadStrings
    mov lapDistance,LEVEL2_LAP_DISTANCE
    mov roadLeft,44
    mov roadRight,75
    mov roadWidth,32
    mov coinsPerLap,14
    mov coinCount,42
    mov barriersPerLap,6
    mov barrierCount,18
    mov boostersPerLap,4
    mov boosterCount,12
    mov barrierFirst,70
    mov barrierSpacing,62
    mov boosterFirst,90
    mov boosterSpacing,98
    mov pickupFirst,50
    mov pickupColumns,5         ; 50..70; never the player limits 45/75
    mov terrainBackground,yellow * 16
    mov laneColumns[0],52
    mov laneColumns[1],60
    mov laneColumns[2],68
sizeRoadStrings:
    mov eax,lapDistance
    imul eax,RACE_LAPS
    mov raceDistance,eax       ; 1050 units in Level 1, 1350 units in Level 2
    mov ecx,0
fillRoadStrings:
    mov roadBlank[ecx]," "
    inc ecx
    cmp ecx,MAX_ROAD_WIDTH
    jb fillRoadStrings
    mov ecx,roadWidth
    mov roadBlank[ecx],0
    ret
ConfigureLevel ENDP


; Only the marked runtime block is cleared. Scores, settings and the record survive.
ResetRace PROC USES eax ebx ecx edx esi edi
    mov audioEndingWanted,0    ; rearm the warning for Race Again / Next Level
    cld
    mov edi,OFFSET raceStateStart
    mov ecx,raceStateEnd - raceStateStart
    xor eax,eax
    rep stosb
    mov xPos,60
    mov yPos,28
    mov roadMoving,1
    mov roadSteps,1
    mov roadRow,1
    mov roadChar,"|"
    mov fireworkRadius,1
    mov fireworkChar,"*"
    mov esi,0
resetNextCPU:
    mov al,level1StartX[esi]
    cmp currentLevel,2
    jne setCPUStart
    mov al,level2StartX[esi]
setCPUStart:
    mov cpu1X[esi],al
    mov cpuTargets[esi],al
    mov cpuY[esi*4],28
    mov eax,esi
    inc eax
    imul eax,12
    mov cpuWait[esi],al
    mov eax,esi
    and eax,1
    mov cpuStepWait[esi],al
    inc esi
    cmp esi,4
    jb resetNextCPU
    call InitializeBarriers
    call InitializeBoosters
    call InitializeCoins
    call MoveObstacle
    call MoveBooster
    call SaveCollisionPositions
    ret
ResetRace ENDP


; Draw once per race: full shoulders, black road and alternating edge blocks.
DrawTrack PROC USES eax ebx ecx edx esi
    mov eax,white + (black * 16)
    call SetTextColor
    call Clrscr
    mov esi,1
    mov ebx,0
drawTrackRow:
    mov eax,terrainBackground
    call SetTextColor
    mov dl,0
    mov eax,esi
    mov dh,al
    call Gotoxy
    mov edx,OFFSET fullShoulder
    call WriteString
    mov eax,white + (black * 16)
    call SetTextColor
    mov dl,BYTE PTR roadLeft
    mov eax,esi
    mov dh,al
    call Gotoxy
    mov edx,OFFSET roadBlank
    call WriteString
    mov eax,black + (white * 16)
    cmp ebx,3
    jb trackEdgeColor
    mov eax,black + (yellow * 16)
trackEdgeColor:
    call SetTextColor
    mov eax,roadLeft
    sub eax,2
    mov dl,al
    mov eax,esi
    mov dh,al
    call Gotoxy
    mov edx,OFFSET edgeBlock
    call WriteString
    mov eax,roadRight
    inc eax
    mov dl,al
    mov eax,esi
    mov dh,al
    call Gotoxy
    mov edx,OFFSET edgeBlock
    call WriteString
    inc ebx
    cmp ebx,6
    jb nextTrackRow
    xor ebx,ebx
nextTrackRow:
    inc esi
    cmp esi,28
    jbe drawTrackRow
    mov eax,white + (black * 16)
    call SetTextColor
    call DrawScenery
    mov eax,white + (black * 16)
    call SetTextColor
    ret
DrawTrack ENDP


; Two trees in Level 1; two cacti and rock clusters in Level 2.
; Scenery is outside both road widths and outside the firework bursts.
DrawScenery PROC USES eax ebx ecx edx esi
    mov eax,lightGreen         ; lighter leaves remain visible against green grass
    cmp currentLevel,2
    jne sceneryColorReady
    mov eax,green              ; dark green cacti stand out against yellow sand
sceneryColorReady:
    add eax,terrainBackground
    call SetTextColor
    mov esi,OFFSET treeArt
    cmp currentLevel,2
    jne sceneryArtReady
    mov esi,OFFSET cactusArt
sceneryArtReady:
    mov ebx,0
drawSceneryRow:
    mov dl,8
    mov eax,ebx
    add al,6
    mov dh,al
    call Gotoxy
    mov edx,esi
    call WriteString
    mov dl,106
    mov eax,ebx
    add al,19
    mov dh,al
    call Gotoxy
    mov edx,esi
    call WriteString
    add esi,4                 ; three characters plus a zero terminator per art row
    inc ebx
    cmp ebx,3
    jb drawSceneryRow
    cmp currentLevel,2
    jne drawGrassFlowers
    mov eax,terrainBackground
    add eax,brown
    call SetTextColor
    mov dl,28
    mov dh,24
    call Gotoxy
    mov edx,OFFSET rockArt
    call WriteString
    mov eax,gray + (yellow * 16)
    call SetTextColor
    mov esi,OFFSET skullRows
    mov ecx,3
    mov dl,88
    mov dh,22
    push edx
    push ecx
    push esi
    call DrawAsciiRows
    mov esi,OFFSET skullRows
    mov ecx,3
    mov dl,26
    mov dh,14
    push edx
    push ecx
    push esi
    call DrawAsciiRows
    jmp sceneryDrawn
drawGrassFlowers:
    ; Keep flowers in the shoulders, clear of the road and fireworks.
    mov eax,lightMagenta + (green * 16)
    call SetTextColor
    mov esi,OFFSET flowerRows
    mov ecx,3
    mov dl,24
    mov dh,19
    push edx
    push ecx
    push esi
    call DrawAsciiRows
    mov esi,OFFSET flowerRows
    mov ecx,3
    mov dl,88
    mov dh,4
    push edx
    push ecx
    push esi
    call DrawAsciiRows
    mov eax,lightRed + (green * 16)
    call SetTextColor
    mov esi,OFFSET flowerRows
    mov ecx,3
    mov dl,5
    mov dh,23
    push edx
    push ecx
    push esi
    call DrawAsciiRows
    mov esi,OFFSET flowerRows
    mov ecx,3
    mov dl,109
    mov dh,9
    push edx
    push ecx
    push esi
    call DrawAsciiRows
sceneryDrawn:
    mov eax,white
    call SetTextColor
    ret
DrawScenery ENDP


RaceCountdown PROC USES eax ebx edx
    mov ebx,3
    mov eax,white + (black * 16)
    call SetTextColor
nextCountdownNumber:
    mov dl,60
    mov dh,14
    call Gotoxy
    mov eax,ebx
    call WriteDec
    mov eax,1000
    call Delay
    dec ebx
    jnz nextCountdownNumber
    mov dl,60
    mov dh,14
    call Gotoxy
    mov al," "
    call WriteChar
    ret
RaceCountdown ENDP


; Per-lap barriers: Level 1 has three, Level 2 has six.
InitializeBarriers PROC USES eax ebx ecx edx esi edi
    mov esi,0
initializeNextBarrier:
    mov eax,esi
    xor edx,edx
    div barriersPerLap
    imul eax,lapDistance
    imul edx,barrierSpacing
    add eax,edx
    add eax,barrierFirst
    mov barrierDistances[esi*4],eax
    mov eax,roadWidth
    sub eax,6                  ; seven-character barrier must fit inside the road
    call RandomRange
    add eax,roadLeft
    mov barrierXs[esi],al
    mov edi,esi
    shl edi,2
    mov ebx,0
initializeBarrierReaction:
    mov eax,9
    call RandomRange
    add al,2
    mov barrierReactions[edi],al
    inc edi
    inc ebx
    cmp ebx,4
    jb initializeBarrierReaction
    inc esi
    cmp esi,barrierCount
    jb initializeNextBarrier
    ret
InitializeBarriers ENDP


InitializeBoosters PROC USES eax ecx edx esi
    mov esi,0
initializeNextBooster:
    mov eax,esi
    xor edx,edx
    div boostersPerLap
    imul eax,lapDistance
    imul edx,boosterSpacing
    add eax,edx
    add eax,boosterFirst
    mov boosterDistances[esi*4],eax
    mov edx,eax
    push edx
    call ChoosePickupColumn
    mov boosterXs[esi],al
    mov boosterFlags[esi],1
    inc esi
    cmp esi,boosterCount
    jb initializeNextBooster
    ret
InitializeBoosters ENDP


; Stack: pickup track distance. Output: EAX = safe, reachable X.
; Retry only for a nearby barrier or a booster that would hide this pickup.
ChoosePickupColumn PROC USES ebx ecx edx edi, argProgress:DWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov edx,argProgress
    mov edi,edx
chooseSafePickup:
    mov eax,pickupColumns
    call RandomRange
    imul eax,5
    add eax,pickupFirst
    mov ecx,0
checkPickupBarrier:
    mov edx,edi
    sub edx,barrierDistances[ecx*4]
    cmp edx,-(CAR_SPAN + 4)
    jl nextPickupBarrier
    cmp edx,CAR_SPAN + 4
    jg nextPickupBarrier
    movzx ebx,barrierXs[ecx]
    sub ebx,PICKUP_REACH   ; leave room for the collecting car, not only the item
    cmp eax,ebx
    jb nextPickupBarrier
    add ebx,6 + PICKUP_REACH * 2
    cmp eax,ebx
    jbe chooseSafePickup
nextPickupBarrier:
    inc ecx
    cmp ecx,barrierCount
    jb checkPickupBarrier
    mov ecx,0
checkPickupBooster:
    cmp boosterFlags[ecx],0
    je nextPickupBooster
    mov edx,edi
    sub edx,boosterDistances[ecx*4]
    cmp edx,-4
    jl nextPickupBooster
    cmp edx,4
    jg nextPickupBooster
    movzx ebx,boosterXs[ecx]
    sub ebx,2
    cmp eax,ebx
    jb nextPickupBooster
    add ebx,4
    cmp eax,ebx
    jbe chooseSafePickup
nextPickupBooster:
    inc ecx
    cmp ecx,boosterCount
    jb checkPickupBooster
    ret 4
ChoosePickupColumn ENDP



; ======================================================================
; 12. START MENU, INSTRUCTIONS, AND HIGH SCORE
; ======================================================================

; Stack: address table, row count and packed cursor position (DL=X, DH=Y).
; Gotoxy and WriteString share EDX, so BL/BH keep the drawing coordinates safe.
DrawAsciiRows PROC
    ; Complete stack example. Caller pushes position, count, then table pointer.
    ; CALL pushes the return address. Save EBP to build a stable stack frame.
    push ebp
    mov ebp,esp
    push eax
    push ebx
    push ecx
    push edx
    push esi
    mov esi,[ebp+8]            ; first parameter: pointer to row-address table
    mov ecx,[ebp+12]           ; second parameter: number of rows
    mov edx,[ebp+16]           ; third parameter: DL=column, DH=starting row
    test esi,esi
    jz asciiRowsDone
    test ecx,ecx
    jz asciiRowsDone           ; prevent LOOP with zero from wrapping to 4 billion
    cmp ecx,30
    ja asciiRowsDone
    mov bl,dl
    mov bh,dh
    cmp bl,120
    jae asciiRowsDone
    movzx eax,bh
    add eax,ecx
    cmp eax,30
    ja asciiRowsDone           ; the whole table must fit below the console's last row
nextAsciiRow:
    mov dl,bl
    mov dh,bh
    call Gotoxy
    mov edx,[esi]
    call WriteString
    add esi,4
    inc bh
    loop nextAsciiRow
asciiRowsDone:
    pop esi
    pop edx
    pop ecx
    pop ebx
    pop eax
    pop ebp                    ; restore the caller's stack frame
    ret 12                     ; remove three DWORD parameters from the stack
DrawAsciiRows ENDP


; Reuse the same title on all three menu screens.
DrawMenuHeading PROC USES eax ecx edx esi
    mov eax,white + (black * 16)
    call SetTextColor
    call Clrscr
    mov eax,yellow + (black * 16)
    call SetTextColor
    mov esi,OFFSET titleRows
    mov ecx,5
    mov dl,21
    mov dh,1
    push edx
    push ecx
    push esi
    call DrawAsciiRows
    mov eax,white + (black * 16)
    call SetTextColor
    ret
DrawMenuHeading ENDP


; The car body is red. Repaint just the four tyres in grey afterward.
DrawMenuCar PROC USES eax ecx edx esi
    mov eax,lightRed + (black * 16)
    call SetTextColor
    mov esi,OFFSET carArtRows
    mov ecx,12
    mov dl,39
    mov dh,9
    push edx
    push ecx
    push esi
    call DrawAsciiRows
    mov eax,white + (black * 16)
    call SetTextColor
    mov esi,0
nextMenuTyreRow:
    mov dh,menuTireRows[esi]
    mov dl,46
    call Gotoxy
    mov edx,OFFSET menuTire
    call WriteString
    mov dh,menuTireRows[esi]
    mov dl,75
    call Gotoxy
    mov edx,OFFSET menuTire
    call WriteString
    inc esi
    cmp esi,4
    jb nextMenuTyreRow
    mov eax,white + (black * 16)
    call SetTextColor
    ret
DrawMenuCar ENDP


; ReadChar waits only on menu screens. The race still uses non-blocking ReadKey.
; Return AL='1' for Play, AL='x' for Quit; submenus return here without recursion.
ShowStartMenu PROC USES ecx edx esi
redrawStartMenu:
    call DrawMenuHeading
    mov dl,43
    mov dh,7
    call Gotoxy
    mov edx,OFFSET menuTagline
    call WriteString
    call DrawMenuCar
    mov esi,OFFSET menuOptions
    mov ecx,3
    mov dl,45
    mov dh,23
    push edx
    push ecx
    push esi
    call DrawAsciiRows
    mov dl,40
    mov dh,27
    call Gotoxy
    mov edx,OFFSET menuBest
    call WriteString
    call WriteStoredRecord
    mov dl,54
    mov dh,28
    call Gotoxy
    mov edx,OFFSET menuQuit
    call WriteString
readStartChoice:
    call ReadChar
    cmp al,"1"
    je playFromMenu
    cmp al,"2"
    je openInstructions
    cmp al,"3"
    je openHighScores
    cmp al,"x"
    je quitFromMenu
    cmp al,"X"
    jne readStartChoice
quitFromMenu:
    mov al,"x"
    ret
playFromMenu:
    call ReadUsername
    jc redrawStartMenu         ; file/input error returns safely to Start
    mov al,"1"
    ret
openInstructions:
    call ShowInstructions
    jmp redrawStartMenu
openHighScores:
    call ShowHighScores
    jmp redrawStartMenu
ShowStartMenu ENDP


ShowInstructions PROC USES eax ecx edx esi
    call DrawMenuHeading
    mov esi,OFFSET instructionRows
    mov ecx,16
    mov dl,18
    mov dh,8
    push edx
    push ecx
    push esi
    call DrawAsciiRows
    call MenuBackPrompt
    ret
ShowInstructions ENDP


; Show every stored user's personal best, sorted with ten users on each page.
ShowHighScores PROC USES eax ebx ecx edx esi edi
    call BuildUserScoreOrder
    xor ebx,ebx                ; first displayed sorted index (0,10,20,...)
redrawUserScorePage:
    call DrawMenuHeading
    mov dl,44
    mov dh,7
    call Gotoxy
    mov edx,OFFSET strUsersTitle
    call WriteString
    mov dl,28
    mov dh,9
    call Gotoxy
    mov edx,OFFSET strUsersRank
    call WriteString
    mov dl,42
    mov dh,9
    call Gotoxy
    mov edx,OFFSET strUsersName
    call WriteString
    mov dl,70
    mov dh,9
    call Gotoxy
    mov edx,OFFSET strUsersBest
    call WriteString
    cmp userFileError,0
    jne leaderboardFileError
    cmp usersCount,0
    je leaderboardEmpty
    mov edi,0
nextUserScoreRow:
    mov eax,ebx
    add eax,edi
    cmp eax,usersCount
    jae showUserScorePage
    mov esi,userOrder[eax*4]
    imul esi,USER_RECORD_BYTES
    mov eax,edi
    add al,11
    mov dh,al
    mov dl,28
    call Gotoxy
    mov eax,ebx
    add eax,edi
    inc eax
    call WriteDec
    mov eax,edi
    add al,11
    mov dh,al
    mov dl,42
    call Gotoxy
    lea edx,userTable[esi]
    call WriteString
    mov eax,edi
    add al,11
    mov dh,al
    mov dl,70
    call Gotoxy
    mov eax,DWORD PTR userTable[esi+USERNAME_BYTES]
    call WriteDec
    inc edi
    cmp edi,USER_PAGE_SIZE
    jb nextUserScoreRow
showUserScorePage:
    mov dl,42
    mov dh,24
    call Gotoxy
    mov edx,OFFSET strUsersPage
    call WriteString
    mov eax,ebx
    xor edx,edx
    mov ecx,USER_PAGE_SIZE
    div ecx
    inc eax
    call WriteDec
    mov edx,OFFSET strUsersDivider
    call WriteString
    mov eax,usersCount
    add eax,USER_PAGE_SIZE - 1
    xor edx,edx
    div ecx
    call WriteDec
    jmp userScoreKeys
leaderboardEmpty:
    mov edx,OFFSET menuNoRecord
    jmp userScoreMessage
leaderboardFileError:
    mov edx,OFFSET strUserFileError
userScoreMessage:
    push edx
    mov dl,25
    mov dh,14
    call Gotoxy
    pop edx
    call WriteString
userScoreKeys:
    mov dl,30
    mov dh,27
    call Gotoxy
    mov edx,OFFSET strUsersKeys
    call WriteString
    call ReadChar
    cmp al,"n"
    je nextUserPage
    cmp al,"N"
    je nextUserPage
    cmp al,"p"
    je previousUserPage
    cmp al,"P"
    jne userScoresDone
previousUserPage:
    cmp ebx,0
    je redrawUserScorePage
    sub ebx,USER_PAGE_SIZE
    jmp redrawUserScorePage
nextUserPage:
    mov eax,ebx
    add eax,USER_PAGE_SIZE
    cmp eax,usersCount
    jae redrawUserScorePage
    mov ebx,eax
    jmp redrawUserScorePage
userScoresDone:
    ret
ShowHighScores ENDP


; Print the record loaded from disk (or updated after a completed race).
WriteStoredRecord PROC USES eax edx
    call FindBestUser
    cmp eax,-1
    je noMenuRecord
    imul eax,USER_RECORD_BYTES
    lea edx,userTable[eax]
    call WriteString
    mov edx,OFFSET menuScoreSeparator
    call WriteString
    mov eax,DWORD PTR userTable[eax+USERNAME_BYTES]
    call WriteDec
    ret
noMenuRecord:
    mov edx,OFFSET menuNoRecord
    call WriteString
    ret
WriteStoredRecord ENDP


MenuBackPrompt PROC USES eax edx
    mov dl,38
    mov dh,26
    call Gotoxy
    mov edx,OFFSET menuBack
    call WriteString
    call ReadChar
    ret
MenuBackPrompt ENDP



; ======================================================================
; 13. USERNAMES AND PER-USER SCORE RECORDS
; ======================================================================

; Stack: pointer to a writable 20-byte name field. Names ignore letter case.
; Only bytes before the terminating zero belong to the name. Older ReadString
; records may contain a leftover line feed after it; clear that padding in memory.
; Return CF=1 for an invalid NAME, otherwise CF=0.
; Only letters, digits, underscore, hyphen and dot are accepted (1..19 chars).
NormalizeUsername PROC USES eax ecx, argName:PTR BYTE
    ; Inputs are named stack arguments; RET 4 removes them.
    mov edx,argName
    test edx,edx
    jz invalidUsername
    xor ecx,ecx
nextUsernameCharacter:
    mov al,[edx+ecx]
    cmp al,0
    je usernameTerminated
    cmp ecx,USERNAME_BYTES - 1
    jae invalidUsername
    cmp al,"A"
    jb testUsernameCharacter
    cmp al,"Z"
    ja testUsernameCharacter
    add al,32
    mov [edx+ecx],al
testUsernameCharacter:
    cmp al,"a"
    jb testUsernameDigit
    cmp al,"z"
    jbe validUsernameCharacter
testUsernameDigit:
    cmp al,"0"
    jb testUsernamePunctuation
    cmp al,"9"
    jbe validUsernameCharacter
testUsernamePunctuation:
    cmp al,"_"
    je validUsernameCharacter
    cmp al,"-"
    je validUsernameCharacter
    cmp al,"."
    jne invalidUsername
validUsernameCharacter:
    inc ecx
    jmp nextUsernameCharacter
usernameTerminated:
    cmp ecx,0
    je invalidUsername
clearUsernamePadding:
    cmp ecx,USERNAME_BYTES
    jae usernameValid
    mov BYTE PTR [edx+ecx],0    ; canonical padding; do not reject valid old records
    inc ecx
    jmp clearUsernamePadding
usernameValid:
    clc
    ret 4
invalidUsername:
    stc
    ret 4
NormalizeUsername ENDP


; Return the entered username's existing record index, or -1 for a new name.
FindUsername PROC USES ebx edi, argUserName:PTR BYTE
    ; Inputs are named stack arguments; RET 4 removes them.
    cmp argUserName,0
    je usernameNotStored
    mov ebx,0
findNextUsername:
    cmp ebx,usersCount
    jae usernameNotStored
    mov eax,ebx
    imul eax,USER_RECORD_BYTES
    lea edi,userTable[eax]
    INVOKE Str_compare,argUserName,edi
    je usernameFound
    inc ebx
    jmp findNextUsername
usernameFound:
    mov eax,ebx
    ret 4
usernameNotStored:
    mov eax,-1
    ret 4
FindUsername ENDP


; Called only when Play is selected. Race Again and Next Level keep this name.
; CF=1 returns to Start if a score-file problem prevents saving the profile.
ReadUsername PROC USES eax ebx ecx edx esi edi
redrawNameScreen:
    call DrawMenuHeading
    mov dl,44
    mov dh,9
    call Gotoxy
    mov edx,OFFSET strNameTitle
    call WriteString
    mov dl,30
    mov dh,12
    call Gotoxy
    mov edx,OFFSET strNameRules
    call WriteString
    cmp userFileError,0
    jne nameFileReadError
    mov dl,40
    mov dh,15
    call Gotoxy
    mov edx,OFFSET strNamePrompt
    call WriteString
    cld
    mov edi,OFFSET nameInputBuffer
    mov ecx,SIZEOF nameInputBuffer
    xor eax,eax
    rep stosb
    mov edx,OFFSET nameInputBuffer
    mov ecx,SIZEOF nameInputBuffer ; can capture 20 characters, plus the final zero
    call ReadString
    cmp eax,0
    je cancelNameInput         ; empty Enter is the documented Back action
    cmp eax,USERNAME_BYTES - 1
    ja badNameInput            ; reject the WHOLE overlong line, never accept its prefix
    mov ecx,eax
    xor esi,esi
checkNameInputBytes:
    cmp nameInputBuffer[esi],0
    je badNameInput            ; an embedded zero must not hide the rest of the input
    inc esi
    cmp esi,ecx
    jb checkNameInputBytes
    mov edx,OFFSET nameInputBuffer
    push edx
    call NormalizeUsername
    jc badNameInput
    ; Commit only validated input to the name used by the game and saved records.
    mov esi,OFFSET nameInputBuffer
    mov edi,OFFSET playerName
    mov ecx,USERNAME_BYTES
    cld
    rep movsb
    push OFFSET playerName
    call FindUsername
    cmp eax,-1
    jne selectUserRecord
    cmp usersCount,MAX_USERS
    jae userListFull
    mov eax,usersCount
    inc usersCount
    mov usersDirty,1           ; first record for this new user starts at score 0
    mov ebx,eax
    imul ebx,USER_RECORD_BYTES
    lea edi,userTable[ebx]
    mov esi,OFFSET playerName
    mov ecx,USERNAME_BYTES
    cld
    rep movsb
    mov DWORD PTR [edi],0       ; EDI now points just after the 20-byte name
selectUserRecord:
    mov currentUser,eax
    call SaveUserTable
    cmp recordSaveFailed,0
    jne nameFileSaveError
    clc
    ret
badNameInput:
    mov edx,OFFSET strNameBad
    jmp showNameError
userListFull:
    mov edx,OFFSET strNameFull
showNameError:
    push edx
    mov dl,30
    mov dh,19
    call Gotoxy
    pop edx
    call WriteString
    call MenuBackPrompt
    jmp redrawNameScreen
cancelNameInput:
    stc
    ret
nameFileReadError:
    mov edx,OFFSET strUserFileError
    jmp cancelNameEntry
nameFileSaveError:
    mov edx,OFFSET strSaveError
cancelNameEntry:
    push edx
    mov dl,25
    mov dh,19
    call Gotoxy
    pop edx
    call WriteString
    call MenuBackPrompt
    stc
    ret
ReadUsername ENDP


; Save a complete versioned file through a temporary file.
; A failed write/rename leaves the previous real score file intact.
SaveUserTable PROC USES eax ebx ecx edx
    mov recordSaveFailed,0
    cmp usersDirty,0
    je userTableSaved
    cmp userFileError,0
    jne userTableSaveError
    mov usersMagic,USER_FILE_MAGIC
    mov edx,OFFSET userTempFile
    call CreateOutputFile
    cmp eax,INVALID_HANDLE_VALUE
    je userTableSaveError
    mov scoreFileHandle,eax
    mov ecx,usersCount
    imul ecx,USER_RECORD_BYTES
    add ecx,8
    mov userWriteBytes,ecx
    mov userBytesWritten,0
    INVOKE WriteFile, scoreFileHandle, ADDR usersMagic, ecx, ADDR userBytesWritten, 0
    cmp eax,0
    je closeFailedUserOutput
    mov eax,userBytesWritten
    cmp eax,userWriteBytes
    jne closeFailedUserOutput
    mov eax,scoreFileHandle
    call CloseFile
    cmp eax,0
    je userTableSaveError
    INVOKE MoveFileExA, ADDR userTempFile, ADDR scoreFile, 1
    cmp eax,0
    je userTableSaveError
    mov usersDirty,0
    ret
closeFailedUserOutput:
    mov eax,scoreFileHandle
    call CloseFile
userTableSaveError:
    mov recordSaveFailed,1
userTableSaved:
    ret
SaveUserTable ENDP


; Return the global high-score holder's index in EAX, or -1 when no users exist.
FindBestUser PROC USES ebx edx esi
    mov eax,-1
    mov ebx,0
    mov esi,0
nextBestUser:
    cmp esi,usersCount
    jae bestUserFound
    imul edx,esi,USER_RECORD_BYTES
    cmp eax,-1
    je takeBestUser
    cmp DWORD PTR userTable[edx+USERNAME_BYTES],ebx
    jbe skipBestUser
takeBestUser:
    mov eax,esi
    mov ebx,DWORD PTR userTable[edx+USERNAME_BYTES]
skipBestUser:
    inc esi
    jmp nextBestUser
bestUserFound:
    ret
FindBestUser ENDP


; Insertion-sort record INDICES by best score, highest first.
; Keeping userTable unchanged preserves currentUser and username lookup.
BuildUserScoreOrder PROC USES eax ebx edx esi edi ebp
    mov esi,0
initializeUserOrder:
    cmp esi,usersCount
    jae sortUserOrder
    mov userOrder[esi*4],esi
    inc esi
    jmp initializeUserOrder
sortUserOrder:
    mov esi,1
nextUserToSort:
    cmp esi,usersCount
    jae userOrderReady
    mov ebp,userOrder[esi*4]
    imul eax,ebp,USER_RECORD_BYTES
    mov edx,DWORD PTR userTable[eax+USERNAME_BYTES]
    mov ebx,esi
shiftLowerUserScores:
    cmp ebx,0
    je insertUserScore
    mov edi,userOrder[ebx*4-4]
    imul eax,edi,USER_RECORD_BYTES
    cmp DWORD PTR userTable[eax+USERNAME_BYTES],edx
    jae insertUserScore
    mov userOrder[ebx*4],edi
    dec ebx
    jmp shiftLowerUserScores
insertUserScore:
    mov userOrder[ebx*4],ebp
    inc esi
    jmp nextUserToSort
userOrderReady:
    ret
BuildUserScoreOrder ENDP



; ======================================================================
; 14. PAUSE / RESUME: FREEZE THE RACE, THEN REPAINT THE SAME STATE
; ======================================================================

; No race updates run while ReadChar waits here. P/1 resumes; X/2 returns to Start.
; Pausing works even while the player is crashed or coasting after finishing.
PauseRace PROC USES eax ecx edx esi
    mov eax,AUDIO_SILENT
    push eax
    call SetAudioMode          ; audio stops while the race is paused
    mov pauseAction,0
    call GetTickCount
    mov pauseStarted,eax
    call DrawPauseBox
    call ReadKeyFlush          ; discard queued steering input on entering Pause
readPauseChoice:
    call ReadChar
    cmp al,"p"
    je resumePausedRace
    cmp al,"P"
    je resumePausedRace
    cmp al,"1"
    je resumePausedRace
    cmp al,"x"
    je leavePausedRace
    cmp al,"X"
    je leavePausedRace
    cmp al,"2"
    jne readPauseChoice
leavePausedRace:
    mov pauseAction,1
    ret                        ; Start clears the overlay; a new race will reset timers
resumePausedRace:
    call RedrawRace             ; paint only: no movement, pickups, scoring or countdown
    call ReadKeyFlush
    call ResumeRaceTimers       ; include pause AND redraw time in the frozen duration
    mov eax,AUDIO_RACE
    push eax
    call SetAudioMode
    call UpdateRaceAudio       ; restore boost audio only if its paused timer is active
    ret
PauseRace ENDP


DrawPauseBox PROC USES eax ecx edx esi
    mov eax,white + (blue * 16)
    call SetTextColor
    mov esi,OFFSET pauseBoxRows
    mov ecx,7
    mov dl,36
    mov dh,10
    push edx
    push ecx
    push esi
    call DrawAsciiRows
    mov eax,white + (black * 16)
    call SetTextColor
    ret
DrawPauseBox ENDP


; Advance the START times, rather than allowing the paused duration to count.
; Afterward: now - adjusted start = elapsed time just before Pause.
; DWORD addition/subtraction also handles GetTickCount wrapping.
ResumeRaceTimers PROC USES eax ebx ecx edx esi
    call GetTickCount
    sub eax,pauseStarted
    mov ebx,eax
    mov esi,0
shiftNextCarTimer:
    cmp boostActive[esi],0
    je shiftCrashTimer
    add boostStarted[esi*4],ebx
shiftCrashTimer:
    cmp crashActive[esi],0
    je nextPausedCarTimer
    add crashStarted[esi*4],ebx
nextPausedCarTimer:
    inc esi
    cmp esi,5
    jb shiftNextCarTimer
    mov esi,0
shiftNextPickupTimer:
    cmp boosterFlags[esi],0
    jne nextPausedPickupTimer
    add boosterPickedAt[esi*4],ebx ; collected pickups retain their respawn time left
nextPausedPickupTimer:
    inc esi
    cmp esi,boosterCount
    jb shiftNextPickupTimer
    ret
ResumeRaceTimers ENDP


; A complete repaint is done ONCE on resume, never on every animation update.
; Use drawing procedures only, so the underlying race state remains unchanged.
RedrawRace PROC USES eax ebx ecx edx esi edi
    call DrawTrack
    mov roadChar,"|"
    call DrawRoad
    call DrawStartLine
    call DrawFinishLine
    call DrawObstacle
    call DrawBooster
    call DrawCoins
    call DrawCPUCars
    call DrawPlayer
    call DrawScoreHUD
    call DrawLevelHUD
    call DrawLapHUD
    call DrawHitIndicator
    call DrawBoostIndicator
    call PaintCelebration       ; preserve the saved firework phase instead of advancing it
    ret
RedrawRace ENDP



; ======================================================================
; MP3 AUDIO: the game chooses a screen/boost state; the worker plays files
; Read SetAudioMode and UpdateRaceAudio first. Only the worker calls MCI.
; ======================================================================

InitializeSound PROC USES eax ecx edx
    INVOKE CreateEventA,0,0,0,0
    mov soundEvent,eax
    test eax,eax
    jz soundSetupDone
    INVOKE CreateThread,0,0,OFFSET SoundWorker,0,0,0
    mov soundThread,eax
    test eax,eax
    jnz soundSetupDone
    INVOKE CloseHandle,soundEvent
    mov soundEvent,0           ; audio setup failure must not prevent playing the game
soundSetupDone:
    ret
InitializeSound ENDP


; Stack: AUDIO_MENU, AUDIO_RACE, AUDIO_SILENT (Pause) or AUDIO_RESULTS.
; Called only when the screen changes, so menu pages do not restart the music.
SetAudioMode PROC USES eax ecx edx, argMode:DWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov eax,argMode
    cmp eax,AUDIO_RESULTS
    ja audioModeSet            ; reject invalid mode numbers without changing audio
    cmp eax,audioModeWanted
    je audioModeSet
    mov audioBoostWanted,0
    cmp eax,AUDIO_MENU
    jne keepEndingRequest
    mov audioEndingWanted,0    ; returning to Menu stops the final clip too
keepEndingRequest:
    mov audioModeWanted,eax
    cmp soundThread,0
    je audioModeSet
    INVOKE SetEvent,soundEvent
audioModeSet:
    ret 4
SetAudioMode ENDP


; The player boost flag is the source of truth: expiry, a hit or finishing clears it.
; This runs each frame but only wakes the worker when the sound state changes.
UpdateRaceAudio PROC USES eax ecx edx
    xor eax,eax
    cmp audioModeWanted,AUDIO_RACE
    jne compareBoostAudio
    cmp boostActive[0],0
    je compareBoostAudio
    cmp crashActive[0],0
    jne compareBoostAudio
    cmp finishPlace[0],0
    jne compareBoostAudio
    mov eax,1
compareBoostAudio:
    cmp eax,audioBoostWanted
    je raceAudioUpdated
    mov audioBoostWanted,eax
    cmp soundThread,0
    je raceAudioUpdated
    INVOKE SetEvent,soundEvent
raceAudioUpdated:
    ret
UpdateRaceAudio ENDP


; Stack: SOUND_COIN or SOUND_CRASH. Closely timed effects use a short queue.
; Background/boost stops use state flags instead, so they cannot get lost in a full queue.
QueueSound PROC USES eax ebx ecx edx, argCue:DWORD
    ; Inputs are named stack arguments; RET 4 removes them.
    mov eax,argCue
    cmp soundThread,0
    je soundNotQueued
    cmp eax,SOUND_CRASH
    ja soundNotQueued
    mov ebx,soundWrite
    mov ecx,ebx
    inc ecx
    and ecx,SOUND_QUEUE_SIZE - 1
    cmp ecx,soundRead
    je soundNotQueued
    mov soundQueue[ebx*4],eax
    mov soundWrite,ecx          ; publish only after the slot contains the complete cue
    INVOKE SetEvent,soundEvent
soundNotQueued:
    ret 4
QueueSound ENDP


; Stack: pointer to a command string. Never called from the game thread.
SendAudioCommand PROC USES ecx edx, argCommand:PTR BYTE
    ; Inputs are named stack arguments; RET 4 removes them.
    mov eax,argCommand
    test eax,eax
    jnz sendValidAudioCommand
    mov eax,267                ; MCIERR_MISSING_COMMAND_STRING (256 + 11)
    mov audioLastError,eax
    ret 4
sendValidAudioCommand:
    INVOKE mciSendStringA,eax,0,0,0
    test eax,eax
    jz audioCommandDone
    mov audioLastError,eax      ; missing/unsupported audio stays nonfatal
audioCommandDone:
    ret 4
SendAudioCommand ENDP


; Apply screen changes, then independently start/stop the boost layer.
SyncAudioState PROC USES eax ebx ecx edx esi
    mov ebx,audioModeWanted
    cmp ebx,audioModePlaying
    je syncBoostLayer
    xor esi,esi
stopPreviousAudio:
    mov eax,audioStopCommands[esi*4]
    push eax
    call SendAudioCommand
    inc esi
    cmp esi,5
    jb stopPreviousAudio
    mov audioBoostPlaying,0
    mov audioModePlaying,ebx
    cmp ebx,AUDIO_MENU
    jne checkEngineAudio
    mov eax,OFFSET audioPlayMenu
    push eax
    call SendAudioCommand
    jmp syncBoostLayer
checkEngineAudio:
    cmp ebx,AUDIO_RACE
    jne syncBoostLayer
    mov eax,OFFSET audioPlayEngine
    push eax
    call SendAudioCommand
syncBoostLayer:
    xor ebx,ebx
    cmp audioModePlaying,AUDIO_RACE
    jne comparePlayingBoost
    mov ebx,audioBoostWanted
comparePlayingBoost:
    cmp ebx,audioBoostPlaying
    je audioStateSynced
    mov audioBoostPlaying,ebx
    mov eax,OFFSET audioStopBoost
    test ebx,ebx
    jz sendBoostAudio
    mov eax,OFFSET audioPlayBoost
sendBoostAudio:
    push eax
    call SendAudioCommand
audioStateSynced:
    call SyncEndingAudio
    ret
SyncAudioState ENDP


; The final clip is independent of engine/boost audio and is never looped.
; Pause keeps its position; Results lets it finish; Menu/new race stops and rearms it.
SyncEndingAudio PROC USES eax ecx edx
    cmp audioEndingWanted,0
    je stopEndingAudio
    cmp audioModePlaying,AUDIO_SILENT
    je pauseEndingAudio
    cmp audioModePlaying,AUDIO_RACE
    je playEndingAudio
    cmp audioModePlaying,AUDIO_RESULTS
    jne stopEndingAudio
playEndingAudio:
    cmp audioEndingStarted,0
    jne resumeEndingAudio
    mov audioEndingStarted,1
    xor ecx,ecx
    cmp currentLevel,2
    jne endingTrackSelected
    inc ecx
endingTrackSelected:
    mov audioEndingTrack,ecx    ; retain the correct alias across pause/resume
    mov eax,audioEndingPlayCommands[ecx*4]
    push eax
    call SendAudioCommand
    ret
resumeEndingAudio:
    cmp audioEndingPaused,0
    je endingAudioSynced
    mov audioEndingPaused,0
    mov ecx,audioEndingTrack
    mov eax,audioEndingResumeCommands[ecx*4]
    push eax
    call SendAudioCommand
    ret
pauseEndingAudio:
    cmp audioEndingStarted,0
    je endingAudioSynced
    cmp audioEndingPaused,0
    jne endingAudioSynced
    mov audioEndingPaused,1
    mov ecx,audioEndingTrack
    mov eax,audioEndingPauseCommands[ecx*4]
    push eax
    call SendAudioCommand
    ret
stopEndingAudio:
    cmp audioEndingStarted,0
    je endingAudioSynced
    mov audioEndingStarted,0
    mov audioEndingPaused,0
    mov ecx,audioEndingTrack
    mov eax,audioEndingStopCommands[ecx*4]
    push eax
    call SendAudioCommand
endingAudioSynced:
    ret
SyncEndingAudio ENDP




; Open each MP3 ONCE, then sleep until a screen, boost or pickup/hit event changes.
; File loading and playback commands stay off the game thread.
SoundWorker PROC STDCALL USES ebx esi edi, unused:DWORD
    xor esi,esi
openNextAudioFile:
    cmp soundStop,0
    jne soundWorkerClose
    mov eax,audioOpenCommands[esi*4]
    push eax
    call SendAudioCommand
    mov eax,audioVolumeCommands[esi*4]
    push eax
    call SendAudioCommand
    inc esi
    cmp esi,AUDIO_FILE_COUNT
    jb openNextAudioFile
soundWorkerWait:
    INVOKE WaitForSingleObject,soundEvent,0FFFFFFFFh
    test eax,eax
    jnz soundWorkerClose
soundWorkerNext:
    cmp soundStop,0
    jne soundWorkerClose
    call SyncAudioState
    mov ebx,soundRead
    cmp ebx,soundWrite
    je soundWorkerWait
    mov edi,soundQueue[ebx*4]
    inc ebx
    and ebx,SOUND_QUEUE_SIZE - 1
    mov soundRead,ebx
    cmp audioModeWanted,AUDIO_RACE
    jne soundWorkerNext        ; discard stale cues after Pause, Results or Menu
    mov eax,audioCueCommands[edi*4]
    push eax
    call SendAudioCommand      ; each alias can play alongside the engine
    jmp soundWorkerNext
soundWorkerClose:
    xor esi,esi
closeNextAudioFile:
    mov eax,audioCloseCommands[esi*4]
    push eax
    call SendAudioCommand
    inc esi
    cmp esi,AUDIO_FILE_COUNT
    jb closeNextAudioFile
    xor eax,eax
    ret                        ; STDCALL removes the unused DWORD argument
SoundWorker ENDP


ShutdownSound PROC USES eax ecx edx
    cmp soundThread,0
    je soundShutdownDone
    mov soundStop,1
    INVOKE SetEvent,soundEvent
    INVOKE WaitForSingleObject,soundThread,0FFFFFFFFh
    INVOKE CloseHandle,soundThread
    INVOKE CloseHandle,soundEvent
    mov soundThread,0
    mov soundEvent,0
soundShutdownDone:
    ret
ShutdownSound ENDP

END main
