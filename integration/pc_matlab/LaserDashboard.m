
function fig = LaserDashboard()
% LASERDASHBOARD
% 레이저 사격 시스템 - 네온 아케이드 대시보드
% 실행: LaserDashboard
% 단일 파일 버전: 모든 기능 및 통신 보조 함수 포함
% MCU 명령: S, E, 1~5
% 순위: 같은 SPEED의 정상 종료 게임끼리 비교

%% ================= 설정값 =================

BAUD = 115200;
GAME_SEC = 30;
COUNTDOWN_SEC = 3;

SFX_FS = 44100;
SFX_VOLUME = 0.30;

SCORE_CENTER = 30;
SCORE_EDGE = 10;

MIRROR_LR = false;
HIT_SHOW_S = 0.7;

STATE_NAMES = {'IDLE','PATROL','HIT','DOWN','RECOVER','GAME OVER'};

FRAME_TIMEOUT = 2;
START_TIMEOUT = 20;
STOP_TIMEOUT = 3;

FONT = 'Consolas';

C_BG    = [0.04 0.02 0.12];
C_PANEL = [0.09 0.05 0.20];
C_CELL  = [0.16 0.13 0.32];
C_CYAN  = [0.00 0.95 1.00];
C_PINK  = [1.00 0.20 0.65];
C_YEL   = [1.00 0.90 0.10];
C_GRN   = [0.20 1.00 0.45];
C_RED   = [1.00 0.15 0.30];
C_DIM   = [0.60 0.60 0.80];
C_WHITE = [1 1 1];

STATE_COLORS = {C_DIM,C_GRN,C_RED,C_PINK,C_CYAN,C_YEL};

DEMO_PORT = '(데모: 가짜 MCU)';
rankPath = fullfile(prefdir,'LaserDashboard_gameLog.mat');

T = struct('BG',C_BG,'PANEL',C_PANEL,'CELL',C_CELL, ...
    'CYAN',C_CYAN,'PINK',C_PINK,'YEL',C_YEL, ...
    'GRN',C_GRN,'RED',C_RED,'DIM',C_DIM, ...
    'WHITE',C_WHITE,'FONT',FONT,'MIRROR_LR',MIRROR_LR);

ui = struct('place',@place,'panel',@panel, ...
    'label',@mkLabel,'button',@styleBtn,'zone',@zoneToCell);

ranking = ls_ranking();

%% ================= 상태 변수 =================

sp = [];
tmr = [];
rxBuf = [];

nRx = 0;
nBad = 0;
nLost = 0;
nDup = 0;
nMissHit = 0;

lastSeq = [];
lastHit = [];
lastFrameAt = [];

curState = -1;

% idle / countdown / homing / playing / stopping
phase = 'idle';
phaseT0 = [];
gameT0 = [];

remainSec = GAME_SEC;
stopReason = '';

gameNo = 0;
roundSpeed = 3;
roundName = '';
roundDemo = false;

roundValid = true;
roundMiss0 = 0;

hitOnTime = [];
hitZone = 0;
cellShown = -1;

dirty = true;

resultFig = [];
resultRank = NaN;
closing = false;

hitLog = table('Size',[0 6], ...
    'VariableTypes', ...
    {'datetime','double','double','double','double','double'}, ...
    'VariableNames', ...
    {'Time','Game','HitNo','Zone','ReactionSec','Score'});

[gameLog,gameNo,rankPath] = ranking.load(rankPath);

stats = ls_game_stats(hitLog,gameNo,MIRROR_LR);
statsDirty = false;

demo = struct('on',false,'seq',0,'state',0,'tState',0, ...
    'hit',0,'zone',0,'rt',0,'speed',3,'ms',0, ...
    'next',2000,'clock',[]);

%% ================= 메인 UI =================

fig = uifigure( ...
    'Name','Laser Shooting Dashboard', ...
    'Position',[100 100 1180 720], ...
    'Color',C_BG);

gl = uigridlayout(fig,[3 3]);

gl.ColumnWidth = {270,'1x',330};
gl.RowHeight = {64,'1x','1x'};
gl.BackgroundColor = C_BG;
gl.Padding = [12 10 12 12];
gl.RowSpacing = 10;
gl.ColumnSpacing = 12;

lblBanner = uilabel(gl, ...
    'Text','LASER  SHOOTING', ...
    'FontName',FONT, ...
    'FontSize',38, ...
    'FontWeight','bold', ...
    'FontColor',C_YEL, ...
    'HorizontalAlignment','center');

place(lblBanner,1,[1 3]);

%% ---------------- CONTROL ----------------

pCtl = panel(gl,'CONTROL',C_CYAN);
place(pCtl,[2 3],1);

g1 = uigridlayout(pCtl,[14 2]);

g1.RowHeight = {32,32,32,32,32,32,32,32,30,30,30,24,30,30};
g1.ColumnWidth = {'1x','1x'};
g1.BackgroundColor = C_PANEL;
g1.RowSpacing = 6;
g1.Padding = [8 8 8 8];

place(mkLabel(g1,'PORT',15,C_CYAN),1,1);

ddPort = place(uidropdown(g1, ...
    'Items',{'(없음)'}, ...
    'ValueChangedFcn',@(~,~) refreshRank()),1,2);

styleDd(ddPort);

btnRefresh = place(uibutton(g1, ...
    'Text','포트 새로고침', ...
    'ButtonPushedFcn',@(~,~) refreshPorts()),2,[1 2]);

styleBtn(btnRefresh,C_CYAN);

btnConn = place(uibutton(g1, ...
    'Text','Connect', ...
    'ButtonPushedFcn',@(~,~) onConnect()),3,1);

styleBtn(btnConn,C_YEL);

lamp = place(uilamp(g1,'Color',C_DIM),3,2);

btnStart = place(uibutton(g1, ...
    'Text','게임 시작 (S)', ...
    'Enable','off', ...
    'ButtonPushedFcn',@(~,~) beginCountdown()),4,1);

styleBtn(btnStart,C_GRN);

btnEnd = place(uibutton(g1, ...
    'Text','게임 종료 (E)', ...
    'Enable','off', ...
    'ButtonPushedFcn',@(~,~) manualEnd()),4,2);

styleBtn(btnEnd,C_RED);

place(mkLabel(g1,'SPEED',15,C_CYAN),5,1);

ddSpeed = place(uidropdown(g1, ...
    'Items',{'1','2','3','4','5'}, ...
    'Value','3', ...
    'Enable','off', ...
    'ValueChangedFcn',@(~,~) speedChanged()),5,2);

styleDd(ddSpeed);

btnReset = place(uibutton(g1, ...
    'Text','기록 초기화', ...
    'ButtonPushedFcn',@(~,~) resetSession()),6,1);

styleBtn(btnReset,C_PINK);

btnCsv = place(uibutton(g1, ...
    'Text','CSV 저장', ...
    'ButtonPushedFcn',@(~,~) saveHitCsv()),6,2);

styleBtn(btnCsv,C_CYAN);

place(mkLabel(g1,'PLAYER',14,C_CYAN),7,1);

edName = place(uieditfield(g1,'text', ...
    'Value','', ...
    'Placeholder','이름 (선택)', ...
    'FontName',FONT, ...
    'FontColor',C_CYAN, ...
    'BackgroundColor',C_CELL),7,2);

lblState = place(mkLabel(g1,'STATE: -',16,C_DIM),8,[1 2]);
lblGame = place(mkLabel(g1,'GAME 0',17,C_YEL),9,[1 2]);
lblRt = place(mkLabel(g1,'LAST  -.-- s',15,C_CYAN),10,[1 2]);
lblAvg = place(mkLabel(g1,'AVG   -.-- s',15,C_CYAN),11,[1 2]);

lblStat = place(mkLabel(g1, ...
    'RX 0 / CRC 0 / LOST 0',11,C_DIM),12,[1 2]);

lblStat.FontWeight = 'normal';

btnDev = place(uibutton(g1, ...
    'Text','DEVELOPER MODE', ...
    'ButtonPushedFcn',@(~,~) openDeveloper()),13,[1 2]);

styleBtn(btnDev,C_CYAN);

btnSound = place(uibutton(g1, ...
    'Text','SOUND: ON', ...
    'ButtonPushedFcn',@(~,~) toggleSound()),14,[1 2]);

styleBtn(btnSound,C_GRN);

%% ---------------- TARGET ----------------

pAim = panel(gl,'TARGET',C_PINK);
place(pAim,2,2);

gAim = uigridlayout(pAim,[3 3], ...
    'RowSpacing',6,'ColumnSpacing',6);

gAim.BackgroundColor = C_PANEL;
gAim.Padding = [8 8 8 8];

cells = gobjects(1,9);

for z = 1:9
    cells(z) = uilabel(gAim, ...
        'Text',cellText(z), ...
        'FontName',FONT, ...
        'FontSize',24, ...
        'FontWeight','bold', ...
        'HorizontalAlignment','center', ...
        'BackgroundColor',C_CELL, ...
        'FontColor',cellColor(z));

    [r,c] = zoneToCell(z);
    place(cells(z),r,c);
end

lblCount = place(uilabel(gAim, ...
    'Text','', ...
    'FontName',FONT, ...
    'FontSize',68, ...
    'FontWeight','bold', ...
    'HorizontalAlignment','center', ...
    'FontColor',C_YEL, ...
    'BackgroundColor',C_PANEL, ...
    'Visible','off'),[1 3],[1 3]);

%% ---------------- HIT MAP ----------------

axHeat = uiaxes(gl);
place(axHeat,3,2);

axHeat.BackgroundColor = C_PANEL;
axHeat.Color = C_PANEL;

heatImg = imagesc(axHeat,zeros(3,3));

axis(axHeat,'image');

axHeat.XTick = [];
axHeat.YTick = [];
axHeat.XColor = C_PANEL;
axHeat.YColor = C_PANEL;

title(axHeat,'HIT MAP', ...
    'Color',C_PINK, ...
    'FontName',FONT, ...
    'FontSize',15);

cmap = interp1([0 0.5 1], ...
    [C_CELL; C_PINK; C_YEL],linspace(0,1,64));

colormap(axHeat,cmap);
clim(axHeat,[0 1]);

heatTxt = gobjects(3,3);

for r = 1:3
    for c = 1:3
        heatTxt(r,c) = text(axHeat,c,r,'0', ...
            'HorizontalAlignment','center', ...
            'FontName',FONT, ...
            'FontWeight','bold', ...
            'FontSize',16, ...
            'Color',C_WHITE);
    end
end

%% ---------------- TIME / SCORE / RANKING ----------------

gRight = uigridlayout(gl,[3 1]);
place(gRight,[2 3],3);

gRight.RowHeight = {'1x','1x','1.35x'};
gRight.ColumnWidth = {'1x'};
gRight.Padding = [0 0 0 0];
gRight.RowSpacing = 10;
gRight.BackgroundColor = C_BG;

% TIME

pTime = panel(gRight,'TIME',C_CYAN);
place(pTime,1,1);

gT = uigridlayout(pTime,[2 1]);

gT.BackgroundColor = C_PANEL;
gT.RowHeight = {'1x',12};
gT.Padding = [8 4 8 6];

lblTime = place(uilabel(gT, ...
    'Text',sprintf('%05.2f',GAME_SEC), ...
    'FontName',FONT, ...
    'FontSize',58, ...
    'FontWeight','bold', ...
    'FontColor',C_GRN, ...
    'HorizontalAlignment','center'),1,1);

gBar = uigridlayout(gT,[1 2]);
place(gBar,2,1);

gBar.Padding = [0 0 0 0];
gBar.ColumnSpacing = 0;
gBar.RowSpacing = 0;
gBar.BackgroundColor = C_CELL;
gBar.ColumnWidth = {'1x',1};

timeBar = place(uilabel(gBar, ...
    'Text','','BackgroundColor',C_GRN),1,1);

% SCORE

pScore = panel(gRight,'SCORE',C_YEL);
place(pScore,2,1);

gS = uigridlayout(pScore,[2 1]);

gS.BackgroundColor = C_PANEL;
gS.RowHeight = {'1x',30};
gS.Padding = [8 2 8 4];

lblScore = place(uilabel(gS, ...
    'Text','0000', ...
    'FontName',FONT, ...
    'FontSize',58, ...
    'FontWeight','bold', ...
    'FontColor',C_YEL, ...
    'HorizontalAlignment','center'),1,1);

lblHits = place(uilabel(gS, ...
    'Text','HITS  0', ...
    'FontName',FONT, ...
    'FontSize',20, ...
    'FontWeight','bold', ...
    'FontColor',C_CYAN, ...
    'HorizontalAlignment','center'),2,1);

% RANKING

pRank = panel(gRight,'RANKING (TOP 5)',C_YEL);
place(pRank,3,1);

gRank = uigridlayout(pRank,[7 5]);

gRank.BackgroundColor = C_PANEL;
gRank.RowHeight = {21,22,'1x','1x','1x','1x','1x'};
gRank.ColumnWidth = {24,'1x',55,36,50};
gRank.Padding = [5 4 5 4];
gRank.RowSpacing = 2;
gRank.ColumnSpacing = 3;

lblRankMode = place(mkLabel(gRank, ...
    'SPEED 3 | MCU',11,C_DIM),1,[1 5]);

headers = {'#','PLAYER','SCORE','HITS','AVG(s)'};

rankCells = gobjects(5,5);

for c = 1:5
    h = place(mkLabel(gRank,headers{c},11,C_CYAN),2,c);
    h.HorizontalAlignment = 'center';

    for r = 1:5
        h = place(mkLabel(gRank,'-',12,C_WHITE),r+2,c);
        h.HorizontalAlignment = 'center';
        rankCells(r,c) = h;
    end
end

%% ---------------- 초기화 ----------------

sound = ls_sound(btnSound,T,SFX_FS,SFX_VOLUME);
developer = ls_developer(T,ui,BAUD);

fig.CloseRequestFcn = @onClose;
fig.DeleteFcn = @onDelete;

refreshPorts();
refreshRank();
syncControls();
updateView();

%% ================= UI 유틸리티 =================

    function h = place(h,r,c)
        h.Layout.Row = r;
        h.Layout.Column = c;
    end

    function h = panel(parent,txt,clr)
        h = uipanel(parent, ...
            'Title',txt, ...
            'BackgroundColor',C_PANEL, ...
            'ForegroundColor',clr, ...
            'FontName',FONT, ...
            'FontSize',15, ...
            'FontWeight','bold');
    end

    function h = mkLabel(parent,txt,sz,clr)
        h = uilabel(parent, ...
            'Text',txt, ...
            'FontName',FONT, ...
            'FontSize',sz, ...
            'FontWeight','bold', ...
            'FontColor',clr);
    end

    function styleBtn(h,bg)
        h.BackgroundColor = bg;
        h.FontColor = C_BG;
        h.FontName = FONT;
        h.FontWeight = 'bold';
        h.FontSize = 14;
    end

    function styleDd(h)
        h.BackgroundColor = C_CELL;
        h.FontColor = C_CYAN;
        h.FontName = FONT;
        h.FontWeight = 'bold';
        h.FontSize = 14;
    end

    function setTxt(h,s)
        if ~strcmp(h.Text,s)
            h.Text = s;
        end
    end

    function setClr(h,c)
        if ~isequal(h.FontColor,c)
            h.FontColor = c;
        end
    end

    function setProp(h,prop,value)
        if any(strcmp(prop,{'Enable','Visible'}))
            same = strcmp(char(h.(prop)),value);
        else
            same = isequal(h.(prop),value);
        end

        if ~same
            h.(prop) = value;
        end
    end

    function en(h,yes)
        if yes
            value = 'on';
        else
            value = 'off';
        end

        setProp(h,'Enable',value);
    end

    function p = zonePoints(z)
        if z == 5
            p = SCORE_CENTER;
        else
            p = SCORE_EDGE;
        end
    end

    function t = cellText(z)
        t = {sprintf('%d',z),sprintf('+%d',zonePoints(z))};
    end

    function c = cellColor(z)
        if z == 5
            c = C_YEL;
        else
            c = C_CYAN;
        end
    end

    function [r,c] = zoneToCell(z)
        r = ceil(z/3);
        c = mod(z-1,3)+1;

        if MIRROR_LR
            c = 4-c;
        end
    end

    function yes = freshFrame()
        yes = ~isempty(lastFrameAt) && ...
            toc(lastFrameAt) <= FRAME_TIMEOUT;
    end

    function syncControls()
        connected = ~isempty(sp);
        idle = strcmp(phase,'idle');
        ready = connected && freshFrame() && any(curState == [0 5]);

        en(btnStart,idle && ready);

        en(btnEnd,connected && ...
            (~idle || ~any(curState == [-1 0 5])) && ...
            ~strcmp(phase,'stopping'));

        en(ddSpeed,idle && (~connected || ready));
        en(edName,idle);
        en(btnReset,idle);
        en(btnCsv,idle);
        en(ddPort,~connected);
        en(btnRefresh,~connected);

        if ~connected
            setProp(lamp,'Color',C_DIM);
        elseif freshFrame()
            setProp(lamp,'Color',C_GRN);
        else
            setProp(lamp,'Color',C_YEL);
        end
    end

%% ================= 연결 및 통신 =================

    function refreshPorts()
        if ~isempty(sp), return; end

        old = ddPort.Value;
        p = cellstr(serialportlist('available'));

        ddPort.Items = [p(:)',{DEMO_PORT}];

        if any(strcmp(ddPort.Items,old))
            ddPort.Value = old;
        end

        refreshRank();
    end

    function onConnect()
        if ~isempty(sp)
            disconnect(true);
            return;
        end

        port = ddPort.Value;

        try
            if strcmp(port,DEMO_PORT)
                sp = 'demo';

                demo.on = true;
                demo.seq = 0;
                demo.hit = 0;
                demo.zone = 0;
                demo.rt = 0;
                demo.ms = 0;
                demo.tState = 0;
                demo.state = 0;
                demo.clock = tic;
            else
                sp = serialport(port,BAUD);
                flush(sp);
            end

            rxBuf = [];
            lastSeq = [];
            lastHit = [];
            lastFrameAt = [];
            curState = -1;

            developer.reset();

            tmr = timer( ...
                'ExecutionMode','fixedSpacing', ...
                'Period',0.05, ...
                'BusyMode','drop', ...
                'TimerFcn',@(~,~) onTick());

            start(tmr);

            btnConn.Text = 'Disconnect';

            syncControls();
            refreshRank();

        catch err
            disconnect(false);
            uialert(fig,err.message,'연결 실패');
        end
    end

    function stopTimer()
        old = tmr;
        tmr = [];

        if ~isempty(old) && isvalid(old)
            try, stop(old); catch, end
            try, delete(old); catch, end
        end
    end

    function releaseConnection()
        stopTimer();
        sound.stop();

        if ~isempty(sp) && ...
                (any(strcmp(phase,{'homing','playing','stopping'})) ...
                || any(curState == 1:4))
            try, sendCmd('E'); catch, end
        end

        old = sp;
        sp = [];
        demo.on = false;

        if ~isempty(old) && ~ischar(old)
            try, delete(old); catch, end
        end

        lastFrameAt = [];
        curState = -1;
        lastSeq = [];
        lastHit = [];
        rxBuf = [];

        developer.reset();
    end

    function disconnect(showResult)
        releaseConnection();

        if any(strcmp(phase,{'playing','stopping'})) && ...
                ~isempty(gameT0)
            finalizeRound('DISCONNECTED',false,showResult);
        else
            phase = 'idle';
            gameT0 = [];

            if ~closing
                hideCountdown();
            end
        end

        if isvalid(fig) && ~closing
            btnConn.Text = 'Connect';
            syncControls();
            refreshRank();
            updateView();
        end
    end

    function sendCmd(ch)
        if isempty(sp)
            error('MCU가 연결되지 않았습니다.');
        end

        if demo.on
            demoCommand(ch(1));
        else
            write(sp,uint8(ch(1)),'uint8');
        end
    end

    function speedChanged()
        if ~strcmp(phase,'idle'), return; end

        if ~isempty(sp) && freshFrame()
            try
                sendCmd(ddSpeed.Value);
            catch err
                commFailure(err);
            end
        end

        refreshRank();
    end

    function commFailure(err)
        disconnect(true);

        if isvalid(fig) && ~closing
            uialert(fig,err.message,'통신 오류');
        end
    end

    function onTick()
        if closing || ~isvalid(fig)
            stopTimer();
            return;
        end

        try
            if demo.on
                rxBuf = [rxBuf,demoBytes()];
            else
                n = sp.NumBytesAvailable;

                if n > 0
                    data = read(sp,n,'uint8');
                    rxBuf = [rxBuf,double(data(:).')];
                end
            end

            [frames,rxBuf,bad] = ls_parse_frames(rxBuf);
            nBad = nBad + bad;

            for j = 1:numel(frames)
                handleFrame(frames(j));
            end

            advancePhase();
            syncControls();
            updateView();

        catch err
            commFailure(err);
        end
    end

    function handleFrame(f)
        nRx = nRx + 1;

        if ~isempty(lastSeq)
            delta = mod(double(f.seq)-lastSeq,256);

            if delta == 0
                nDup = nDup + 1;
                return;
            end

            nLost = nLost + delta-1;
        end

        lastSeq = double(f.seq);
        lastFrameAt = tic;
        curState = double(f.state);

        % 실제 파서의 ADC 필드를 사용
        developer.read(f);

        newHit = false;
        jump = 0;

        if ~isempty(lastHit)
            jump = double(f.hitCnt)-lastHit;
            newHit = jump > 0;
        end

        lastHit = double(f.hitCnt);

        if strcmp(phase,'homing') && curState == 1
            startGame();
            return;
        end

        if strcmp(phase,'playing')

            if jump < 0
                roundValid = false;

            elseif newHit && toc(gameT0) < GAME_SEC

                if jump > 1
                    nMissHit = nMissHit + jump-1;
                    roundValid = false;
                end

                if f.zone >= 1 && f.zone <= 9 && ...
                        f.zone == floor(f.zone)

                    idx = sum(hitLog.Game == gameNo)+1;

                    hitLog(end+1,:) = { ...
                        datetime('now'), ...
                        gameNo,idx,double(f.zone), ...
                        double(f.rt)/1000,zonePoints(f.zone)};

                    hitZone = double(f.zone);
                    hitOnTime = tic;

                    dirty = true;
                    statsDirty = true;

                    if hitZone == 5
                        sound.play('center');
                    else
                        sound.play('hit');
                    end

                else
                    nMissHit = nMissHit + 1;
                    roundValid = false;
                end

            elseif newHit
                % 시간 경계를 넘긴 피격은 시각을 확인할 수 없음
                roundValid = false;
                nMissHit = nMissHit + jump;
            end

            if any(curState == [0 5])

                timed = toc(gameT0) >= GAME_SEC;

                if timed && curState == 5
                    finalizeRound('TIME UP',true,true);
                else
                    finalizeRound('MCU STOP',false,true);
                end
            end

        elseif strcmp(phase,'stopping')

            if jump ~= 0
                roundValid = false;
                nMissHit = nMissHit + max(0,jump);
            end

            if any(curState == [0 5])
                finalizeRound(stopReason, ...
                    strcmp(stopReason,'TIME UP') && curState == 5,true);
            end

        elseif strcmp(phase,'countdown') && ...
                ~any(curState == [0 5])

            phase = 'idle';
            hideCountdown();
        end
    end

%% ================= 게임 제어 =================

    function beginCountdown()
        if ~strcmp(phase,'idle') || isempty(sp) || ...
                ~freshFrame() || ~any(curState == [0 5])
            return;
        end

        closeResult();

        roundName = strtrim(edName.Value);

        if numel(roundName) > 20
            roundName = roundName(1:20);
        end

        roundSpeed = str2double(ddSpeed.Value);
        roundDemo = demo.on;

        remainSec = GAME_SEC;
        phase = 'countdown';
        phaseT0 = tic;

        resultRank = NaN;

        hitZone = 0;
        hitOnTime = [];
        cellShown = -1;

        showCountdown(COUNTDOWN_SEC);

        sound.play('count');

        syncControls();
        updateView();
    end

    function showCountdown(n)
        for z = 1:9
            cells(z).Visible = 'off';
        end

        lblCount.Text = {'GET READY',sprintf('%d',n)};
        lblCount.Visible = 'on';
    end

    function hideCountdown()
        if ~isvalid(fig), return; end

        lblCount.Visible = 'off';

        for z = 1:9
            cells(z).Visible = 'on';
        end
    end

    function setTxtCount(n)
        txt = {'GET READY',sprintf('%d',n)};

        if ~isequal(lblCount.Text,txt)
            lblCount.Text = txt;
            sound.play('count');
        end
    end

    function advancePhase()
        switch phase

            case 'countdown'

                if ~freshFrame()
                    phase = 'idle';
                    hideCountdown();
                    return;
                end

                left = COUNTDOWN_SEC-toc(phaseT0);

                if left > 0
                    setTxtCount(ceil(left));
                else
                    hideCountdown();

                    sendCmd(num2str(roundSpeed));
                    sendCmd('S');

                    phase = 'homing';
                    phaseT0 = tic;
                end

            case 'homing'

                if toc(phaseT0) > START_TIMEOUT || ~freshFrame()

                    sendCmd('E');
                    phase = 'idle';

                    uialert(fig, ...
                        'PATROL 상태에 진입하지 못했습니다. MCU 상태와 연결을 확인하세요.', ...
                        '게임 시작 실패');
                end

            case 'playing'

                if ~freshFrame()
                    roundValid = false;
                    requestStop('NO FRAME');

                elseif toc(gameT0) >= GAME_SEC
                    remainSec = 0;
                    requestStop('TIME UP');
                end

            case 'stopping'

                if toc(phaseT0) >= STOP_TIMEOUT
                    finalizeRound('STOP TIMEOUT',false,true);
                end
        end
    end

    function startGame()
        gameNo = gameNo+1;

        if isempty(roundName)
            roundName = sprintf('GAME %d',gameNo);
        end

        phase = 'playing';
        gameT0 = tic;
        remainSec = GAME_SEC;
        stopReason = '';

        roundValid = true;
        roundMiss0 = nMissHit;

        sound.play('start');

        hitZone = 0;
        hitOnTime = [];
        cellShown = -1;

        dirty = true;
        statsDirty = true;

        refreshRank();
    end

    function manualEnd()
        try
            switch phase

                case 'countdown'
                    phase = 'idle';
                    hideCountdown();

                case 'homing'
                    sendCmd('E');
                    phase = 'idle';

                case 'playing'
                    requestStop('MANUAL END');

                case 'idle'
                    if ~isempty(sp)
                        sendCmd('E');
                    end
            end

            syncControls();
            updateView();

        catch err
            commFailure(err);
        end
    end

    function requestStop(reason)
        if ~strcmp(phase,'playing'), return; end

        remainSec = max(0,GAME_SEC-toc(gameT0));

        stopReason = reason;
        phase = 'stopping';
        phaseT0 = tic;

        sendCmd('E');
    end

    function finalizeRound(reason,completed,showResult)

        if isempty(gameT0)
            phase = 'idle';
            return;
        end

        if strcmp(phase,'playing')
            remainSec = max(0,GAME_SEC-toc(gameT0));
        end

        elapsed = GAME_SEC-remainSec;

        phase = 'idle';
        gameT0 = [];

        if ~closing
            hideCountdown();
        end

        st = currentStats();

        % 패킷 유실 자체가 아닌 실제 점수의 유효성을 검사
        eligible = ranking.eligible( ...
            completed,roundValid,nMissHit-roundMiss0);

        previous = ranking.sort(gameLog,roundSpeed,roundDemo);

        newHigh = eligible && ...
            (isempty(previous) || st.score > previous.Score(1));

        gameLog(end+1,:) = { ...
            datetime('now'), ...
            gameNo,string(roundName),roundSpeed,roundDemo, ...
            st.score,st.n,st.avg,st.best,st.center, ...
            elapsed,eligible,string(reason)};

        resultRank = NaN;

        if eligible
            ranks = ranking.sort(gameLog,roundSpeed,roundDemo);
            resultRank = find(ranks.Game == gameNo,1);

            if isempty(resultRank)
                resultRank = NaN;
            end
        end

        saveOK = ranking.save(gameLog,rankPath);

        dirty = true;

        if ~closing && isvalid(fig)
            refreshRank();
        end

        if showResult && isvalid(fig) && ~closing

            if eligible && resultRank == 1
                sound.play('record');
            else
                sound.play('over');
            end

            info = struct( ...
                'reason',reason, ...
                'eligible',eligible, ...
                'saveOK',saveOK, ...
                'rank',resultRank, ...
                'speed',roundSpeed, ...
                'demo',roundDemo, ...
                'name',roundName, ...
                'elapsed',elapsed, ...
                'newHigh',newHigh);

            closeResult();

            resultFig = ls_result( ...
                st,info,T,ui,@playAgain,@saveGameCsv);
        end
    end

%% ================= 순위 및 통계 =================

    function refreshRank()
        speed = str2double(ddSpeed.Value);

        isDemo = demo.on || ...
            (isempty(sp) && strcmp(ddPort.Value,DEMO_PORT));

        ranking.render(gameLog,speed,isDemo,gameNo, ...
            resultRank,lblRankMode,rankCells,T);
    end

    function st = currentStats()
        if statsDirty
            stats = ls_game_stats(hitLog,gameNo,MIRROR_LR);
            statsDirty = false;
        end

        st = stats;
    end

%% ================= 화면 갱신 =================

    function updateView()
        if closing || ~isvalid(fig), return; end

        if strcmp(phase,'playing')
            remainSec = max(0,GAME_SEC-toc(gameT0));
        end

        setTxt(lblTime,sprintf('%05.2f',remainSec));

        if any(strcmp(phase,{'playing','stopping'})) && remainSec <= 10
            setClr(lblTime,C_RED);
            setProp(timeBar,'BackgroundColor',C_RED);
        else
            setClr(lblTime,C_GRN);
            setProp(timeBar,'BackgroundColor',C_GRN);
        end

        % 시간 진행 바

        if remainSec <= 0
            setProp(gBar,'ColumnWidth',{1,'1x'});
            setProp(timeBar,'Visible','off');

        elseif remainSec >= GAME_SEC
            setProp(gBar,'ColumnWidth',{'1x',1});
            setProp(timeBar,'Visible','on');

        else
            setProp(gBar,'ColumnWidth',{ ...
                sprintf('%.4fx',max(0.0001,remainSec)), ...
                sprintf('%.4fx',max(0.0001,GAME_SEC-remainSec))});

            setProp(timeBar,'Visible','on');
        end

        % 상태 표시

        if strcmp(phase,'countdown')
            setTxt(lblState,'STATE: GET READY');
            setClr(lblState,C_YEL);

        elseif strcmp(phase,'homing')
            setTxt(lblState,'STATE: HOMING');
            setClr(lblState,C_CYAN);

        elseif strcmp(phase,'stopping')
            setTxt(lblState,'STATE: ENDING');
            setClr(lblState,C_YEL);

        elseif isempty(sp)
            setTxt(lblState,'STATE: -');
            setClr(lblState,C_DIM);

        elseif ~freshFrame()
            setTxt(lblState,'STATE: NO FRAME');
            setClr(lblState,C_RED);

        elseif curState >= 0 && ...
                curState < numel(STATE_NAMES) && ...
                curState == floor(curState)

            setTxt(lblState,['STATE: ' STATE_NAMES{curState+1}]);
            setClr(lblState,STATE_COLORS{curState+1});

        else
            setTxt(lblState,'STATE: UNKNOWN');
            setClr(lblState,C_DIM);
        end

        % 표적 피격 표시

        shown = 0;

        if hitZone > 0 && ~isempty(hitOnTime) && ...
                (toc(hitOnTime) < HIT_SHOW_S || ...
                (curState >= 2 && curState <= 4))

            shown = hitZone;
        end

        if shown ~= cellShown

            for k = 1:9
                if k == shown

                    if k == 5
                        cells(k).BackgroundColor = C_YEL;
                        cells(k).FontColor = C_BG;
                        cells(k).Text = {'BULLSEYE!','+30'};
                    else
                        cells(k).BackgroundColor = C_RED;
                        cells(k).FontColor = C_WHITE;
                        cells(k).Text = {sprintf('%d',k),'+10'};
                    end

                else
                    cells(k).BackgroundColor = C_CELL;
                    cells(k).FontColor = cellColor(k);
                    cells(k).Text = cellText(k);
                end
            end

            cellShown = shown;
        end

        % 점수 및 통계는 변경 시에만 재계산

        if dirty

            st = currentStats();
            nHit = st.n;

            setTxt(lblGame,sprintf('GAME %d',gameNo));
            setTxt(lblScore,sprintf('%04d',st.score));
            setTxt(lblHits,sprintf('HITS  %d',nHit));

            if nHit > 0
                setTxt(lblRt,sprintf('LAST  %.2f s',st.last));
                setTxt(lblAvg,sprintf('AVG   %.2f s',st.avg));
            else
                setTxt(lblRt,'LAST  -.-- s');
                setTxt(lblAvg,'AVG   -.-- s');
            end

            cnt = st.counts;

            setProp(heatImg,'CData',cnt);
            setProp(axHeat,'CLim',[0 max(1,max(cnt(:)))]);

            for rr = 1:3
                for cc = 1:3

                    setProp(heatTxt(rr,cc), ...
                        'String',num2str(cnt(rr,cc)));

                    if cnt(rr,cc) > 0 && ...
                            cnt(rr,cc) >= max(cnt(:))*0.85

                        setProp(heatTxt(rr,cc),'Color',C_BG);
                    else
                        setProp(heatTxt(rr,cc),'Color',C_WHITE);
                    end
                end
            end

            dirty = false;
        end

        setTxt(lblStat,sprintf( ...
            'RX %d / CRC %d / LOST %d',nRx,nBad,nLost));

        developer.update(curState,phase,nRx,nBad, ...
            nLost,nDup,nMissHit,freshFrame());

        drawnow limitrate nocallbacks;
    end

%% ================= 부가 기능 =================

    function openDeveloper()
        developer.open();
    end

    function toggleSound()
        sound.toggle();
    end

    function saveHitCsv()
        exportCsv(hitLog,'shot_log','피격 기록 CSV 저장');
    end

    function saveGameCsv()
        exportCsv(gameLog,'game_log','게임 결과 CSV 저장');
    end

    function exportCsv(data,prefix,dialogTitle)

        name = sprintf('%s_%s.csv',prefix, ...
            char(datetime('now','Format','yyyyMMdd_HHmmss')));

        [file,path] = uiputfile('*.csv',dialogTitle,name);

        if isequal(file,0), return; end

        try
            writetable(data,fullfile(path,file));

        catch err
            if isvalid(fig)
                uialert(fig,err.message,'CSV 저장 실패');
            end
        end
    end

    function resetSession()

        if ~strcmp(phase,'idle'), return; end

        hitLog = hitLog([], :);

        nRx = 0;
        nBad = 0;
        nLost = 0;
        nDup = 0;
        nMissHit = 0;

        lastSeq = [];

        hitZone = 0;
        hitOnTime = [];
        cellShown = -1;

        remainSec = GAME_SEC;

        dirty = true;
        statsDirty = true;

        updateView();
    end

    function closeResult()

        if ~isempty(resultFig) && isvalid(resultFig)
            delete(resultFig);
        end

        resultFig = [];
    end

    function playAgain()
        closeResult();
        beginCountdown();
    end

%% ================= 데모 MCU =================

    function demoCommand(c)
        switch c

            case 'S'
                if any(demo.state == [0 5])
                    demoSet(1);
                end

            case 'E'
                demoSet(5);

            otherwise
                if c >= '1' && c <= '5'
                    demo.speed = double(c)-double('0');
                end
        end
    end

    function demoSet(st)

        demo.state = st;
        demo.tState = demo.ms;

        if st == 1
            demo.next = 2250-250*demo.speed+randi(800);
        end
    end

    function bytes = demoBytes()

        target = floor(toc(demo.clock)*100)*10;
        bytes = [];

        if target-demo.ms > 2000

            demo.ms = target-2000;
            demo.tState = demo.ms;

            if strcmp(phase,'playing')
                roundValid = false;
            end
        end

        while demo.ms < target

            demo.ms = demo.ms+10;
            dt = demo.ms-demo.tState;

            switch demo.state

                case 1

                    if dt >= demo.next
                        demo.zone = randi(9);
                        demo.rt = dt;
                        demo.hit = demo.hit+1;
                        demoSet(2);
                    end

                case 2
                    if dt >= 100, demoSet(3); end

                case 3
                    if dt >= 1500, demoSet(4); end

                case 4
                    if dt >= 300, demoSet(1); end
            end

            ph = mod(demo.ms/10+(0:8)*11,100);
            adc = 1000+min(ph,100-ph)*8;

            if demo.state == 2 && demo.zone > 0
                adc(demo.zone) = 3800;
            end

            demo.seq = mod(demo.seq+1,256);

            b = ls_build_frame( ...
                demo.seq,demo.state,demo.hit, ...
                demo.zone,demo.rt,adc);

            bytes = [bytes,double(b(:).')]; %#ok<AGROW>
        end
    end

%% ================= 자원 정리 =================

    function shutdown()

        if closing, return; end

        closing = true;

        releaseConnection();
        developer.close();
        closeResult();

        if any(strcmp(phase,{'playing','stopping'})) && ...
                ~isempty(gameT0)

            finalizeRound('DISCONNECTED',false,false);
        end
    end

    function onClose(~,~)

        shutdown();

        if isvalid(fig)
            delete(fig);
        end
    end

    function onDelete(~,~)
        shutdown();
    end
end

%% ============================================================
%                    순위 관리 로컬 함수
% =============================================================

function api = ls_ranking()

api = struct( ...
    'load',@loadLog, ...
    'save',@persistRanks, ...
    'sort',@sortedRanks, ...
    'render',@renderRank, ...
    'eligible',@isEligible);

    function yes = isEligible(completed,roundValid,missedHits)
        yes = completed && roundValid && missedHits == 0;
    end

    function [gameLog,gameNo,rankPath] = loadLog(rankPath)

        gameLog = emptyGameLog();
        gameNo = 0;

        try
            if isfile(rankPath)

                loaded = load(rankPath,'gameLog');

                if isfield(loaded,'gameLog') && ...
                        istable(loaded.gameLog) && ...
                        isequal(loaded.gameLog.Properties.VariableNames, ...
                        gameLog.Properties.VariableNames) && ...
                        isequal(varfun(@class,loaded.gameLog, ...
                        'OutputFormat','cell'), ...
                        varfun(@class,gameLog,'OutputFormat','cell'))

                    gameLog = loaded.gameLog;

                    if ~isempty(gameLog)
                        gameNo = max(gameLog.Game);
                    end

                else
                    warning('LaserDashboard:RankingFormat', ...
                        '순위 파일 형식이 다릅니다. 기존 파일을 덮어쓰지 않습니다.');

                    rankPath = fullfile(fileparts(rankPath), ...
                        ['LaserDashboard_gameLog_recovery_' ...
                        datestr(now,'yyyymmdd_HHMMSS') '.mat']);
                end
            end

        catch err

            warning('LaserDashboard:RankingLoad', ...
                '순위 파일 읽기 실패: %s',err.message);

            rankPath = fullfile(fileparts(rankPath), ...
                ['LaserDashboard_gameLog_recovery_' ...
                datestr(now,'yyyymmdd_HHMMSS') '.mat']);
        end
    end

    function t = emptyGameLog()

        t = table('Size',[0 13], ...
            'VariableTypes', ...
            {'datetime','double','string','double','logical', ...
            'double','double','double','double','double', ...
            'double','logical','string'}, ...
            'VariableNames', ...
            {'Time','Game','Player','Speed','Demo','Score', ...
            'Hits','AvgSec','BestSec','Center','ElapsedSec', ...
            'Ranked','Reason'});
    end

    function ranks = sortedRanks(gameLog,speed,isDemo)

        ranks = gameLog(gameLog.Ranked & ...
            gameLog.Speed == speed & ...
            gameLog.Demo == isDemo,:);

        ranks.SortAvg = ranks.AvgSec;
        ranks.SortAvg(isnan(ranks.SortAvg)) = Inf;

        ranks = sortrows(ranks, ...
            {'Score','SortAvg','Game'}, ...
            {'descend','ascend','ascend'});
    end

    function ok = persistRanks(gameLog,rankPath)

        ok = false;
        tempPath = '';

        try
            tempPath = [tempname(fileparts(rankPath)) '.mat'];

            save(tempPath,'gameLog');

            [ok,msg] = movefile(tempPath,rankPath,'f');

            if ~ok
                error('%s',msg);
            end

        catch err

            ok = false;

            if ~isempty(tempPath) && isfile(tempPath)
                try, delete(tempPath); catch, end
            end

            warning('LaserDashboard:RankingSave', ...
                '순위 저장 실패: %s',err.message);
        end
    end

    function renderRank(gameLog,speed,isDemo, ...
            gameNo,resultRank,lblRankMode,rankCells,T)

        C_YEL = T.YEL;
        C_WHITE = T.WHITE;
        C_DIM = T.DIM;
        C_PANEL = T.PANEL;

        if isDemo
            mode = 'DEMO';
        else
            mode = 'MCU';
        end

        setTxt(lblRankMode,sprintf('SPEED %d | %s',speed,mode));

        ranks = sortedRanks(gameLog,speed,isDemo);

        medals = { ...
            C_YEL, ...
            [0.82 0.85 0.92], ...
            [0.94 0.57 0.30], ...
            C_WHITE,C_WHITE};

        for r = 1:5

            values = {num2str(r),'-','----','-','-'};
            color = C_DIM;
            bg = C_PANEL;

            if r <= height(ranks)

                name = char(ranks.Player(r));

                if numel(name) > 12
                    name = [name(1:11) '…'];
                end

                values = {num2str(r),name, ...
                    sprintf('%04d',ranks.Score(r)), ...
                    num2str(ranks.Hits(r)), ...
                    fmtSec(ranks.AvgSec(r))};

                color = medals{r};

                if ranks.Game(r) == gameNo && ~isnan(resultRank)
                    bg = [0.27 0.11 0.36];
                end
            end

            for c = 1:5

                h = rankCells(r,c);

                setTxt(h,values{c});
                setClr(h,color);

                if ~isequal(h.BackgroundColor,bg)
                    h.BackgroundColor = bg;
                end
            end
        end
    end

    function s = fmtSec(v)

        if isfinite(v)
            s = sprintf('%.2f',v);
        else
            s = '--';
        end
    end

    function setTxt(h,s)
        if ~strcmp(h.Text,s), h.Text = s; end
    end

    function setClr(h,c)
        if ~isequal(h.FontColor,c), h.FontColor = c; end
    end
end

%% ============================================================
%                     아케이드 효과음
% =============================================================

function api = ls_sound(btnSound,T,SFX_FS,SFX_VOLUME)

soundEnabled = true;
sfx = struct();
audio = [];

C_BG = T.BG;
C_DIM = T.DIM;
C_GRN = T.GRN;
FONT = T.FONT;

initSound();

api = struct( ...
    'play',@playSfx, ...
    'stop',@stopSound, ...
    'toggle',@toggleSound);

    function initSound()

        gap = zeros(round(0.035*SFX_FS),1);

        % 일반 명중: 피융!
        sfx.hit = zap(0.15,2200,330,0.65);

        % 중앙 명중: 피융! 삐링!
        sfx.center = [ ...
            zap(0.12,2600,620,0.75); gap; ...
            zap(0.19,1100,2800,0.50)];

        % 카운트다운
        sfx.count = zap(0.105,780,730,0.25);

        % 게임 시작
        sfx.start = [ ...
            zap(0.08,520,650,0.3); gap; ...
            zap(0.10,780,980,0.35); gap; ...
            zap(0.20,1170,1560,0.4)];

        % 게임 종료
        sfx.over = [ ...
            zap(0.13,880,720,0.4); gap; ...
            zap(0.15,620,420,0.4); gap; ...
            zap(0.23,380,160,0.5)];

        % 최고 기록
        sfx.record = [ ...
            zap(0.10,660,880,0.4); gap; ...
            zap(0.10,880,1100,0.4); gap; ...
            zap(0.10,1100,1320,0.4); gap; ...
            zap(0.28,1320,1760,0.45)];
    end

    function y = zap(dur,f0,f1,grit)

        t = (0:round(dur*SFX_FS)-1)'/SFX_FS;

        k = (f1-f0)/dur;
        ph = 2*pi*(f0*t+0.5*k*t.^2);

        wave = sin(ph) + ...
            grit*0.45*sin(2*ph) + ...
            grit*0.22*sin(3*ph);

        wave = wave.*(0.80+0.20*cos(2*pi*58*t));

        env = min(1,t/0.004).* ...
            min(1,max(0,(dur-t)/0.018)).* ...
            exp(-2.3*t/dur);

        y = wave.*env;
        y = y/max(1,max(abs(y)));
    end

    function playSfx(kind)

        if ~soundEnabled, return; end

        try
            stopSound();

            audio = audioplayer(SFX_VOLUME*sfx.(kind),SFX_FS);

            % 비동기 재생
            play(audio);

        catch err

            stopSound();
            soundEnabled = false;

            if isvalid(btnSound)
                btnSound.Text = 'SOUND: ERROR';
                styleBtn(btnSound,C_DIM);
            end

            warning('LaserDashboard:Audio', ...
                '효과음 재생 실패: %s',err.message);
        end
    end

    function stopSound()

        if ~isempty(audio)
            try, stop(audio); catch, end
            audio = [];
        end
    end

    function toggleSound()

        if soundEnabled

            soundEnabled = false;
            stopSound();

            btnSound.Text = 'SOUND: OFF';
            styleBtn(btnSound,C_DIM);

        else

            soundEnabled = true;

            btnSound.Text = 'SOUND: ON';
            styleBtn(btnSound,C_GRN);

            playSfx('hit');
        end
    end

    function styleBtn(h,bg)

        h.BackgroundColor = bg;
        h.FontColor = C_BG;
        h.FontName = FONT;
        h.FontWeight = 'bold';
        h.FontSize = 14;
    end
end

%% ============================================================
%                     게임 결과 화면
% =============================================================

function resultFig = ls_result(stats,info,T,ui,onAgain,onCsv)

score = stats.score;
n = stats.n;
avg = stats.avg;
best = stats.best;
center = stats.center;

reason = info.reason;
eligible = info.eligible;
saveOK = info.saveOK;

resultRank = info.rank;
roundSpeed = info.speed;
roundDemo = info.demo;
roundName = info.name;

C_BG = T.BG;
C_PINK = T.PINK;
C_YEL = T.YEL;
C_CYAN = T.CYAN;
C_WHITE = T.WHITE;
C_GRN = T.GRN;
C_PANEL = T.PANEL;
C_CELL = T.CELL;
C_DIM = T.DIM;
C_RED = T.RED;

resultFig = uifigure( ...
    'Name','GAME OVER', ...
    'Position',[180 140 640 570], ...
    'Color',C_BG);

resultFig.CloseRequestFcn = @(src,~) delete(src);

g = uigridlayout(resultFig,[8 2]);

g.BackgroundColor = C_BG;
g.RowHeight = {48,75,28,38,38,'1x',48,32};
g.ColumnWidth = {'1x','1x'};

h = ui.place(ui.label(g,'GAME OVER',36,C_PINK),1,[1 2]);
h.HorizontalAlignment = 'center';

h = ui.place(ui.label(g,sprintf('%04d',score),64,C_YEL),2,[1 2]);
h.HorizontalAlignment = 'center';

if eligible

    status = sprintf('RANK #%d  |  SPEED %d',resultRank,roundSpeed);

    if info.newHigh
        status = ['NEW HIGH SCORE!  |  ' status];
    end

    if roundDemo
        status = [status ' | DEMO'];
    end

else

    status = ['UNRANKED  |  ' reason];

    if strcmp(reason,'TIME UP')
        status = 'UNRANKED  |  통신/피격 기록 오류';
    end
end

h = ui.place(ui.label(g,status,15,C_CYAN),3,[1 2]);
h.HorizontalAlignment = 'center';

ui.place(ui.label(g, ...
    sprintf('PLAYER: %s',roundName),15,C_WHITE),4,1);

ui.place(ui.label(g, ...
    sprintf('HITS: %d',n),15,C_CYAN),4,2);

ui.place(ui.label(g, ...
    ['AVG: ' fmtSec(avg) ' s'],15,C_WHITE),5,1);

ui.place(ui.label(g, ...
    ['BEST: ' fmtSec(best) ' s'],15,C_GRN),5,2);

% 탄착 분포

p = ui.panel(g,'HIT MAP',C_PINK);
ui.place(p,6,1);

gg = uigridlayout(p,[3 3]);

gg.BackgroundColor = C_PANEL;
gg.RowSpacing = 3;
gg.ColumnSpacing = 3;

cnt = stats.counts;
maxCnt = max(cnt(:));

for r = 1:3
    for c = 1:3

        h = ui.place(ui.label(gg, ...
            num2str(cnt(r,c)),19,C_WHITE),r,c);

        h.HorizontalAlignment = 'center';
        h.BackgroundColor = C_CELL;

        if cnt(r,c) > 0

            h.BackgroundColor = interp1( ...
                [0 .5 1],[C_CELL;C_PINK;C_YEL], ...
                cnt(r,c)/maxCnt);

            if cnt(r,c)/maxCnt >= .85
                h.FontColor = C_BG;
            end
        end
    end
end

% 통계

p = ui.panel(g,'STATISTICS',C_CYAN);
ui.place(p,6,2);

gg = uigridlayout(p,[4 1]);
gg.BackgroundColor = C_PANEL;

ui.place(ui.label(gg, ...
    sprintf('CENTER HITS: %d',center),16,C_YEL),1,1);

ratioText = '--';

if n > 0
    ratioText = sprintf('%.1f%%',100*center/n);
end

ui.place(ui.label(gg, ...
    ['CENTER RATIO: ' ratioText],15,C_CYAN),2,1);

ui.place(ui.label(gg, ...
    sprintf('SPEED: %d',roundSpeed),15,C_WHITE),3,1);

ui.place(ui.label(gg, ...
    sprintf('TIME: %.2f s',info.elapsed),15,C_WHITE),4,1);

b = ui.place(uibutton(g, ...
    'Text','다시 플레이', ...
    'ButtonPushedFcn',@(~,~) onAgain()),7,1);

ui.button(b,C_GRN);

b = ui.place(uibutton(g, ...
    'Text','게임 결과 CSV 저장', ...
    'ButtonPushedFcn',@(~,~) onCsv()),7,2);

ui.button(b,C_CYAN);

if saveOK
    msg = '게임 결과 자동 저장 완료';
    clr = C_DIM;
else
    msg = '자동 저장 실패: 게임 결과 CSV를 저장하세요.';
    clr = C_RED;
end

h = ui.place(ui.label(g,msg,13,clr),8,[1 2]);
h.HorizontalAlignment = 'center';

end

function s = fmtSec(v)
if isfinite(v)
    s = sprintf('%.2f',v);
else
    s = '--';
end
end

%% ============================================================
%                      개발자 모드
% =============================================================

function api = ls_developer(T,ui,BAUD)

C_BG = T.BG;
C_PANEL = T.PANEL;
C_CELL = T.CELL;
C_CYAN = T.CYAN;
C_PINK = T.PINK;
C_WHITE = T.WHITE;
C_YEL = T.YEL;
C_RED = T.RED;
C_DIM = T.DIM;
FONT = T.FONT;

lastAdc = nan(1,9);
peakAdc = nan(1,9);

devFig = [];
devCells = [];
devStat = [];
devSource = [];
devRef = [];

debug = struct( ...
    'state',-1,'phase','idle', ...
    'rx',0,'bad',0,'lost',0, ...
    'dup',0,'miss',0,'baud',BAUD,'fresh',false);

api = struct( ...
    'read',@readAdc, ...
    'reset',@reset, ...
    'open',@openDeveloper, ...
    'update',@update, ...
    'close',@closeDeveloper);

    function readAdc(f)

        % 실제 ls_parse_frames의 ADC 필드명
        lastAdc = double(reshape(f.adc,1,9));

        take = isfinite(lastAdc) & ...
            (isnan(peakAdc) | lastAdc > peakAdc);

        peakAdc(take) = lastAdc(take);
    end

    function reset()
        lastAdc(:) = NaN;
        peakAdc(:) = NaN;
    end

    function update(state,phase,rx,bad,lost,dup,miss,fresh)

        debug = struct('state',state,'phase',phase, ...
            'rx',rx,'bad',bad,'lost',lost,'dup',dup, ...
            'miss',miss,'baud',BAUD,'fresh',fresh);

        render();
    end

    function setBg(h,c)
        if ~isequal(h.BackgroundColor,c)
            h.BackgroundColor = c;
        end
    end

    function openDeveloper()

        if ~isempty(devFig) && isvalid(devFig)
            devFig.Visible = 'on';
            return;
        end

        devFig = uifigure( ...
            'Name','DEVELOPER MODE', ...
            'Position',[220 180 780 490], ...
            'Color',C_BG);

        devFig.CloseRequestFcn = @(~,~) closeDeveloper();

        g = uigridlayout(devFig,[3 2]);

        g.BackgroundColor = C_BG;
        g.RowHeight = {42,'1x',55};
        g.ColumnWidth = {'1x',270};

        h = ui.place(ui.label(g, ...
            'DEVELOPER MODE',28,C_CYAN),1,[1 2]);

        h.HorizontalAlignment = 'center';

        p = ui.panel(g,'SENSOR MONITOR (ADC / PEAK)',C_PINK);
        ui.place(p,2,1);

        gg = uigridlayout(p,[3 3]);
        gg.BackgroundColor = C_PANEL;

        devCells = gobjects(1,9);

        for z = 1:9

            [r,c] = ui.zone(z);

            h = ui.place(ui.label(gg, ...
                sprintf('CH%d',z),15,C_CYAN),r,c);

            h.HorizontalAlignment = 'center';
            h.BackgroundColor = C_CELL;

            devCells(z) = h;
        end

        p = ui.panel(g,'UART / FSM DEBUG',C_CYAN);
        ui.place(p,2,2);

        gg = uigridlayout(p,[10 1]);

        gg.BackgroundColor = C_PANEL;
        gg.RowHeight = repmat({'1x'},1,10);

        devStat = gobjects(1,7);

        for j = 1:7
            devStat(j) = ui.place( ...
                ui.label(gg,'-',14,C_WHITE),j,1);
        end

        devSource = ui.place( ...
            ui.label(gg,'ADC: -',11,C_DIM),8,1);

        ui.place(ui.label(gg, ...
            '표시용 기준값 (MCU 미변경)',11,C_YEL),9,1);

        devRef = ui.place(uieditfield(gg,'numeric', ...
            'Value',0, ...
            'Limits',[0 Inf], ...
            'FontName',FONT, ...
            'FontColor',C_CYAN, ...
            'BackgroundColor',C_CELL, ...
            'ValueChangedFcn',@(~,~) render()),10,1);

        b = ui.place(uibutton(g, ...
            'Text','PEAK 초기화', ...
            'ButtonPushedFcn',@(~,~) resetPeak()),3,1);

        ui.button(b,C_PINK);

        b = ui.place(uibutton(g, ...
            'Text','닫기', ...
            'ButtonPushedFcn',@(~,~) closeDeveloper()),3,2);

        ui.button(b,C_CYAN);

        render();
    end

    function resetPeak()
        peakAdc = lastAdc;
        render();
    end

    function render()

        if isempty(devFig) || ~isvalid(devFig), return; end

        ref = devRef.Value;

        for j = 1:9

            if isfinite(lastAdc(j))
                a = sprintf('ADC %g',lastAdc(j));
                p = sprintf('PEAK %g',peakAdc(j));
            else
                a = 'ADC --';
                p = 'PEAK --';
            end

            txt = {sprintf('CH%d',j),a,p};

            if ~isequal(devCells(j).Text,txt)
                devCells(j).Text = txt;
            end

            if ref > 0 && lastAdc(j) >= ref
                setBg(devCells(j),C_RED);
                setClr(devCells(j),C_WHITE);
            else
                setBg(devCells(j),C_CELL);
                setClr(devCells(j),C_CYAN);
            end
        end

        s = sprintf('FSM: %d | %s',debug.state,debug.phase);

        texts = { ...
            sprintf('RX: %d',debug.rx), ...
            sprintf('CRC: %d',debug.bad), ...
            sprintf('LOST: %d',debug.lost), ...
            sprintf('DUP: %d',debug.dup), ...
            sprintf('MISSED HIT: %d',debug.miss), ...
            s,sprintf('BAUD: %d',debug.baud)};

        for j = 1:7
            setTxt(devStat(j),texts{j});
        end

        if ~debug.fresh
            setTxt(devSource,'ADC: NO LIVE FRAME');
        else
            setTxt(devSource,'ADC FIELD: adc');
        end
    end

    function closeDeveloper()

        if ~isempty(devFig) && isvalid(devFig)
            delete(devFig);
        end

        devFig = [];
        devCells = [];
        devStat = [];
        devSource = [];
        devRef = [];
    end

    function setTxt(h,s)
        if ~strcmp(h.Text,s), h.Text = s; end
    end

    function setClr(h,c)
        if ~isequal(h.FontColor,c), h.FontColor = c; end
    end
end

%% ============================================================
%                      공통 게임 통계
% =============================================================

function stats = ls_game_stats(hitLog,gameNo,mirrorLR)

cur = hitLog(hitLog.Game == gameNo,:);

stats = struct( ...
    'n',height(cur), ...
    'score',sum(cur.Score), ...
    'center',sum(cur.Zone == 5), ...
    'avg',NaN, ...
    'best',NaN, ...
    'last',NaN, ...
    'counts',zeros(3,3));

if stats.n == 0, return; end

stats.avg = mean(cur.ReactionSec);
stats.best = min(cur.ReactionSec);
stats.last = cur.ReactionSec(end);

for k = 1:stats.n

    z = cur.Zone(k);
    r = ceil(z/3);
    c = mod(z-1,3)+1;

    if mirrorLR
        c = 4-c;
    end

    stats.counts(r,c) = stats.counts(r,c)+1;
end
end

%% ============================================================
%                    UART 프레임 파서
% =============================================================

function [frames,buf,nBad] = ls_parse_frames(buf)

% 27바이트 프레임
% A5 | Seq | State | HitCnt | Zone | RT_H | RT_L
% ADC 9채널(18바이트) | CRC8 | 5A

HEAD = 165;
TAIL = 90;
LEN = 27;

frames = struct( ...
    'seq',{},'state',{},'hitCnt',{}, ...
    'zone',{},'rt',{},'adc',{});

nBad = 0;

while true

    k = find(buf == HEAD,1);

    if isempty(k)
        buf = [];
        return;
    end

    buf = buf(k:end);

    if numel(buf) < LEN
        return;
    end

    f = buf(1:LEN);

    if f(LEN) == TAIL && ls_crc8(f(2:25)) == f(26)

        s.seq = f(2);
        s.state = f(3);
        s.hitCnt = f(4);
        s.zone = f(5);

        s.rt = f(6)*256+f(7);

        s.adc = f(8:2:25)*256+f(9:2:25);

        frames(end+1) = s; %#ok<AGROW>

        buf = buf(LEN+1:end);

    else

        nBad = nBad+1;
        buf = buf(2:end);
    end
end
end

%% ============================================================
%                       CRC-8 검증
% =============================================================

function crc = ls_crc8(data)

% CRC-8 polynomial 0x07, init 0x00

crc = 0;
data = double(data);

for k = 1:numel(data)

    crc = bitxor(crc,data(k));

    for b = 1:8

        if bitand(crc,128)
            crc = bitand(bitxor(crc*2,7),255);
        else
            crc = bitand(crc*2,255);
        end
    end
end
end

%% ============================================================
%                   데모 프레임 생성
% =============================================================

function f = ls_build_frame(seq,state,hitCnt,zone,rt,adc)

adc = double(adc(:)');

f = zeros(1,27);

f(1) = 165;
f(2) = mod(seq,256);
f(3) = state;
f(4) = mod(hitCnt,256);
f(5) = zone;

f(6) = floor(rt/256);
f(7) = mod(rt,256);

f(8:2:25) = floor(adc/256);
f(9:2:25) = mod(adc,256);

f(26) = ls_crc8(f(2:25));
f(27) = 90;

end
