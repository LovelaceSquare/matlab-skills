function out = agent_matlab(requestJson)
% JSON endpoint for an explicitly connected MATLAB desktop.
session = '';
summary = '';
try
    req = jsondecode(requestJson);
    action = req.action;
    state = currentState();
    switch action
        case 'connect'
            if ~state.disconnected
                error('AgentMatlab:Connected','Disconnect the current session first.');
            end
            state.sessionId = char(java.util.UUID.randomUUID());
            state.disconnected = false;
            state.agent = cleanAgent(req,'Agent');
            state.lang = cleanLang(req,'en');
            saveState(state);
            if isfield(req,'panel') && isequal(req.panel,true)
                try
                    makePanel(state.sessionId,state.agent,state.lang);
                catch err
                    live = currentState();
                    if strcmp(live.sessionId,state.sessionId), disconnect(); end
                    rethrow(err);
                end
            end
            tr = labels(state.lang,state.agent);
            record(state.sessionId,tr.connected);
            updateBanner(state.sessionId,'idle',tr.waiting);
            result = statusInfo();
        case 'status'
            result = statusInfo();
        otherwise
            if state.disconnected || ~isfield(req,'sessionId') || ...
                    ~isequal(state.sessionId,req.sessionId)
                error('AgentMatlab:Disconnected','Connect from MATLAB and refresh the session.');
            end
            if strcmp(action,'disconnect')
                disconnect();
                result = statusInfo();
            elseif state.paused
                error('AgentMatlab:Paused','Resume the session from the MATLAB panel.');
            else
                session = state.sessionId;
                tr = labels(state.lang,state.agent);
                if strcmp(action,'locate')
                    % Read only, right before an action: no history line of its own.
                    session = '';
                    out = jsonencode(locate(req,state,tr));
                    return;
                end
                summary = describe(req,tr);
                where = describeWhere(req,state,tr);
                updateBanner(session,'busy',where);
                record(session,[tr.running ' | ' summary]);
                result = dispatch(req,activeState(session));
            end
    end
    result.ok = true;
    out = jsonencode(result);
    if ~isempty(session)
        live = currentState();
        tr = labels(live.lang,live.agent);
        doneWhere = describeDoneWhere(req,result,live,tr);
        record(session,['OK | ' summary outcome(result,tr)]);
        updateBanner(session,'idle',doneWhere);
    end
catch err
    if ~isempty(session)
        live = currentState();
        tr = labels(live.lang,live.agent);
        record(session,[tr.errTag ' | ' summary ' | ' brief(err.message,140)]);
        updateBanner(session,'error',[tr.errTag ' · ' brief(err.message,70)]);
    end
    out = jsonencode(struct('ok',false,'error',err.message,'identifier',err.identifier));
end
end

function name = cleanAgent(req,fallback)
name = fallback;
if isfield(req,'agent') && ~isempty(req.agent)
    raw = strtrim(char(string(req.agent)));
    if ~isempty(raw)
        name = brief(raw,24);
    end
end
end

function lang = cleanLang(req,fallback)
lang = fallback;
if isfield(req,'lang') && ~isempty(req.lang)
    raw = lower(strtrim(char(string(req.lang))));
    if ismember(raw,{'en','es'})
        lang = raw;
    end
end
end

function tr = labels(lang,agent)
if strcmp(lang,'es')
    tr = struct( ...
        'connected','Conectado', ...
        'waiting','Esperando órdenes', ...
        'ready','● Listo', ...
        'busy',['● ' agent ' trabajando...'], ...
        'paused','● En pausa', ...
        'pausedByOwner','En pausa por el usuario', ...
        'resumed','Reanudado · listo', ...
        'errBadge','● Error', ...
        'errTag','Error', ...
        'running','En curso', ...
        'pauseBtn','Pausar', ...
        'speedWord','Velocidad del cursor', ...
        'resumeBtn','Reanudar', ...
        'disconnectBtn','Desconectar', ...
        'editWord','editar', ...
        'objectsWord','objetos', ...
        'varsWord','variables', ...
        'actionWord','Acción', ...
        'windowWord','ventana', ...
        'editingWord','editando', ...
        'readingWord','leyendo', ...
        'listingWord','listando scripts abiertos', ...
        'wsWord','consultando variables', ...
        'inspectWord','inspeccionando interfaz', ...
        'lineWord','línea', ...
        'linesWord','líneas');
else
    tr = struct( ...
        'connected','Connected', ...
        'waiting','Waiting for commands', ...
        'ready','● Ready', ...
        'busy',['● ' agent ' working...'], ...
        'paused','● Paused', ...
        'pausedByOwner','Paused by owner', ...
        'resumed','Resumed · ready', ...
        'errBadge','● Error', ...
        'errTag','Error', ...
        'running','Running', ...
        'pauseBtn','Pause', ...
        'speedWord','Pointer speed', ...
        'resumeBtn','Resume', ...
        'disconnectBtn','Disconnect', ...
        'editWord','edit', ...
        'objectsWord','objects', ...
        'varsWord','variables', ...
        'actionWord','Action', ...
        'windowWord','window', ...
        'editingWord','editing', ...
        'readingWord','reading', ...
        'listingWord','listing open scripts', ...
        'wsWord','reading variables', ...
        'inspectWord','inspecting interface', ...
        'lineWord','line', ...
        'linesWord','lines');
end
end

function state = currentState()
% Keep the pause switch alive across clear functions and engine reconnects.
state = getappdata(groot,'AgentMatlabControl');
if isempty(state)
    state = struct('sessionId','','paused',false,'disconnected',true, ...
        'agent','Agent','lang','en','panel',[],'handles',{{}},'ids',{{}});
end
end

function saveState(state)
setappdata(groot,'AgentMatlabControl',state);
end

function result = statusInfo()
s = currentState();
result = struct('sessionId',s.sessionId,'paused',s.paused, ...
    'disconnected',s.disconnected,'agent',s.agent,'lang',s.lang, ...
    'panel',~isempty(s.panel) && isgraphics(s.panel),'speed',pointerSpeed(s));
end

function s = activeState(session)
s = currentState();
if ~strcmp(session,s.sessionId) || s.paused
    error('AgentMatlab:Interrupted','MATLAB session changed or paused.');
end
end

function disconnect(src,~)
s = currentState();
if nargin && (~isgraphics(src) || ~isequal(ancestor(src,'figure'),s.panel)), return; end
if isappdata(groot,'AgentMatlabControl')
    rmappdata(groot,'AgentMatlabControl');
end
if ~isempty(s.panel) && isgraphics(s.panel)
    delete(s.panel);
end
end

function makePanel(session,agent,lang)
tr = labels(lang,agent);
f = uifigure('Name',[agent ' | MATLAB'],'Visible','off','Position',[100 100 420 396]);
try
    f.Tag = 'AgentMatlabControl';
    f.CloseRequestFcn = @disconnect;
    f.DeleteFcn = @panelDeleted;
    uilabel(f,'Text',tr.ready,'Tag','StatusBadge','Position',[14 364 260 22], ...
        'FontWeight','bold','FontSize',13,'FontColor',[0.09 0.56 0.30]);
    uilabel(f,'Text',tr.waiting,'Tag','WhereLabel','Position',[14 342 392 20], ...
        'FontSize',11,'FontColor',[0.25 0.28 0.34]);
    uibutton(f,'Text',tr.pauseBtn,'Tag','PauseBtn','Position',[14 300 190 32],'ButtonPushedFcn',@togglePause);
    uibutton(f,'Text',tr.disconnectBtn,'Tag','DisconnectBtn','Position',[216 300 190 32],'ButtonPushedFcn',@disconnect);
    speed = pointerSpeed(currentState());
    uilabel(f,'Text',sprintf('%s %.2gx',tr.speedWord,speed),'Tag','SpeedLabel', ...
        'Position',[14 256 180 22],'FontSize',11);
    uislider(f,'Tag','SpeedSlider','Limits',[0.25 3],'Value',speed,'Position',[206 272 186 3], ...
        'MajorTicks',[0.25 1 2 3],'MajorTickLabels',{'0.25x','1x','2x','3x'},'MinorTicks',[], ...
        'FontSize',10,'ValueChangedFcn',@speedChanged);
    uitextarea(f,'Editable','off','Tag','History','Position',[14 14 392 214]);
    f.WindowState = 'minimized';
    % Register the panel before showing it. A close during rendering must win.
    live = activeState(session);
    if ~isempty(live.panel), error('AgentMatlab:Panel','Panel already open.'); end
    live.panel = f;
    saveState(live);
    f.Visible = 'on';
catch err
    if isgraphics(f), delete(f); end
    rethrow(err);
end
end

function panelDeleted(src,~)
s = currentState();
if isequal(src,s.panel)
    rmappdata(groot,'AgentMatlabControl');
end
end

function togglePause(btn,~)
s = currentState();
if ~isgraphics(btn) || ~isequal(ancestor(btn,'figure'),s.panel), return; end
tr = labels(s.lang,s.agent);
s.paused = ~s.paused;
saveState(s);
if s.paused
    btn.Text = tr.resumeBtn;
    updateBanner(s.sessionId,'paused',tr.pausedByOwner);
    record(s.sessionId,tr.pausedByOwner);
else
    btn.Text = tr.pauseBtn;
    updateBanner(s.sessionId,'idle',tr.resumed);
    record(s.sessionId,tr.resumed);
end
end

function updateBanner(session,mode,whereText)
try
    s = currentState();
    if ~strcmp(session,s.sessionId) || isempty(s.panel) || ~isgraphics(s.panel), return; end
    tr = labels(s.lang,s.agent);
    badge = findall(s.panel,'Tag','StatusBadge');
    where = findall(s.panel,'Tag','WhereLabel');
    if ~isempty(badge)
        if s.paused || strcmp(mode,'paused')
            badge.Text = tr.paused;
            badge.FontColor = [0.85 0.47 0.02];
        elseif strcmp(mode,'busy')
            badge.Text = tr.busy;
            badge.FontColor = [0.15 0.39 0.92];
        elseif strcmp(mode,'error')
            badge.Text = tr.errBadge;
            badge.FontColor = [0.80 0.16 0.16];
        else
            badge.Text = tr.ready;
            badge.FontColor = [0.09 0.56 0.30];
        end
    end
    if ~isempty(where) && nargin >= 3 && ~isempty(whereText)
        where.Text = brief(whereText,72);
    end
    drawnow nocallbacks;
catch
    % Closing the panel cannot turn an already completed action into a failure.
end
end

function text = brief(text,limit)
text = strtrim(regexprep(text,'\s+',' '));
if numel(text)>limit, text = [text(1:limit) '...']; end
end

function text = describe(req,tr)
text = req.action;
switch req.action
    case 'eval'
        text = ['eval | ' brief(req.code,120)];
    case 'set'
        text = ['set | ' brief(req.property,40) ' | ' brief(req.id,8)];
    case 'invoke'
        if isfield(req,'callback'), text = [text ' | ' brief(req.callback,40)]; end
        text = [text ' | ' brief(req.id,8)];
    case {'capture','editor'}
        if isfield(req,'text'), text = [text ' | ' tr.editWord]; end
        if isfield(req,'path')
            [~,name,ext] = fileparts(req.path);
            text = [text ' | ' brief([name ext],64)];
        end
end
end

function text = describeWhere(req,s,tr)
text = [tr.actionWord ' · ' req.action];
switch req.action
    case 'editor'
        if isfield(req,'path')
            [~,name,ext] = fileparts(req.path);
            if isfield(req,'text')
                text = ['Editor · ' tr.editingWord ' ' name ext];
            else
                text = ['Editor · ' tr.readingWord ' ' name ext];
            end
        else
            text = ['Editor · ' tr.listingWord];
        end
    case 'eval'
        text = ['Command · ' brief(req.code,58)];
    case 'workspace'
        text = ['Workspace · ' tr.wsWord];
    case 'inspect'
        text = ['UI · ' tr.inspectWord];
    case {'set','invoke','capture'}
        text = [req.action ' · ' targetLabel(req,s,tr)];
end
end

function text = describeDoneWhere(req,result,s,tr)
text = describeWhere(req,s,tr);
if strcmp(req.action,'editor') && isfield(result,'changedLines') && numel(result.changedLines)==2
    [~,name,ext] = fileparts(result.path);
    if result.changedLines(1)==result.changedLines(2)
        text = sprintf('Editor · %s (%s %d)',[name ext],tr.lineWord,result.changedLines(1));
    else
        text = sprintf('Editor · %s (%s %d–%d)',[name ext],tr.linesWord,result.changedLines(1),result.changedLines(2));
    end
elseif strcmp(req.action,'invoke') && isfield(req,'data') && isstruct(req.data) && isfield(req.data,'action')
    text = [targetLabel(req,s,tr) ' · ' brief(char(string(req.data.action)),32)];
end
end

function label = targetLabel(req,s,tr)
label = tr.windowWord;
try
    if ~isfield(req,'id'), return; end
    idx = find(strcmp(s.ids,req.id),1);
    if isempty(idx) || ~isgraphics(s.handles{idx}), return; end
    obj = s.handles{idx};
    fig = ancestor(obj,'figure');
    winName = '';
    if ~isempty(fig) && isprop(fig,'Name') && ~isempty(fig.Name)
        winName = fig.Name;
    end
    detail = obj.Type;
    if isprop(obj,'Tag') && ~isempty(obj.Tag)
        detail = [detail ' #' obj.Tag];
    elseif strcmp(obj.Type,'uihtml') && isprop(obj,'HTMLSource') && ~isempty(obj.HTMLSource)
        [~,nm,ex] = fileparts(obj.HTMLSource);
        detail = [nm ex];
    end
    if ~isempty(winName)
        label = [winName ' → ' detail];
    else
        label = detail;
    end
catch
    % Keep default label.
end
end

function text = outcome(result,tr)
text = '';
if isfield(result,'objects')
    text = sprintf(' | %d %s',numel(result.objects),tr.objectsWord);
elseif isfield(result,'variables')
    text = sprintf(' | %d %s',numel(result.variables),tr.varsWord);
elseif isfield(result,'output') && ~isempty(result.output)
    text = [' | ' brief(result.output,100)];
elseif isfield(result,'callback')
    text = [' | ' result.callback];
end
end

function record(session,message)
% The text area owns the history. Never write a previous session back here.
try
    s = currentState();
    if ~strcmp(session,s.sessionId) || isempty(s.panel) || ~isgraphics(s.panel), return; end
    box = findall(s.panel,'Tag','History');
    lines = cellstr(box.Value);
    lines = lines(~cellfun(@isempty,lines));
    line = [char(datetime('now','Format','HH:mm:ss')) '  ' message];
    box.Value = [{line}; reshape(lines(1:min(99,end)),[],1)];
    drawnow nocallbacks;
catch
    % Closing the panel cannot turn an already completed action into a failure.
end
end

function result = dispatch(req,s)
tr = labels(s.lang,s.agent);
switch req.action
    case 'panel'
        if isempty(s.panel)
            makePanel(s.sessionId,s.agent,s.lang);
        end
        result = statusInfo();
    case 'speed'
        result.speed = setSpeed(req.value);
    case 'workspace'
        entries = evalin('base','whos');
        result.variables = arrayfun(@(v) struct('name',v.name,'class',v.class, ...
            'size',v.size,'bytes',v.bytes),entries,'UniformOutput',false);
    case 'eval'
        code = req.code; %#ok<NASGU> evalc
        result.output = evalc('evalin(''base'',code);');
        result.visual = struct('windowTitle','MATLAB','agent',s.agent, ...
            'label',[s.agent ' · Command'],'where',['Command · ' brief(req.code,44)]);
    case 'editor'
        result = editorAction(req);
        result.visual = editorVisual(req,result,s,tr);
    case 'inspect'
        result = inspectGraphics(s);
    case {'set','invoke','capture'}
        idx = find(strcmp(s.ids,req.id),1);
        if isempty(idx) || ~isgraphics(s.handles{idx})
            error('AgentMatlab:Stale','Object unavailable. Inspect again.');
        end
        obj = s.handles{idx};
        switch req.action
            case 'set'
                propertyName = req.property;
                if ~ismember(propertyName,allowedProperties()) || ~isprop(obj,propertyName)
                    error('AgentMatlab:Property','Unsupported property.');
                end
                value = req.value;
                if strcmp(propertyName,'SelectedTab')
                    tabs = obj.Children;
                    value = tabs(strcmp({tabs.Title},value));
                    if ~isscalar(value), error('AgentMatlab:Tab','Use the title of one tab.'); end
                elseif isdatetime(obj.(propertyName))
                    value = datetime(value);
                elseif isnumeric(value) && isvector(value) && isrow(obj.(propertyName))
                    value = value(:).';
                end
                if isfield(req,'motion')
                    applyValue(obj,propertyName,value,req.motion);
                else
                    obj.(propertyName) = value;
                end
                result.id = req.id;
                result.visual = objectVisual(obj,req,[s.agent ' · set ' brief(propertyName,22)],s,tr);
            case 'invoke'
                vis = objectVisual(obj,req,overlayInvokeLabel(req,s.agent),s,tr);
                result = invokeAction(obj,req);
                result.visual = vis;
            case 'capture'
                result = captureFigure(obj,req.path);
        end
    otherwise
        error('AgentMatlab:Action','Unknown MATLAB action.');
end
end

function result = locate(req,s,tr)
% What the pointer needs before acting: window, start and end points, speed.
idx = find(strcmp(s.ids,req.id),1);
if isempty(idx) || ~isgraphics(s.handles{idx})
    error('AgentMatlab:Stale','Object unavailable. Inspect again.');
end
obj = s.handles{idx};
if isfield(req,'callback') || ~isfield(req,'property')
    req.action = 'invoke';
    text = overlayInvokeLabel(req,s.agent);
else
    req.action = 'set';
    text = [s.agent ' · set ' brief(req.property,22)];
end
result = struct('ok',true,'speed',pointerSpeed(s),'pid',feature('getpid'), ...
    'visual',objectVisual(obj,req,text,s,tr));
if result.visual.visible
    result.motion = pointerMotion(obj,req);
end
end

function names = allowedProperties()
names = {'Name','Tag','Title','Text','String','Value','Items','ItemsData', ...
    'Enable','Visible','Position','Style','Min','Max','Limits','Color', ...
    'BackgroundColor','ForegroundColor','FontColor','FontSize','FontWeight', ...
    'LineWidth','LineStyle','Marker','DisplayName','XLim','YLim','ZLim', ...
    'XData','YData','ZData','Label','Checked','Editable','Tooltip', ...
    'HTMLSource','Data','Placeholder','ColumnName','RowName','View','SelectedTab', ...
    'FaceAlpha','FaceColor','EdgeColor'};
end

function names = callbacks(obj)
names = {};
for callbackField = {'ButtonPushedFcn','ValueChangedFcn','ValueChangingFcn', ...
        'DataChangedFcn','HTMLEventReceivedFcn','SelectionChangedFcn', ...
        'Callback','MenuSelectedFcn','ClickedCallback', ...
        'CellEditCallback','CellSelectionCallback', ...
        'NodeExpandedFcn','NodeCollapsedFcn'}
    if ~isprop(obj,callbackField{1}), continue; end
    cb = obj.(callbackField{1});
    if iscell(cb) && ~isempty(cb), cb = cb{1}; end
    if isa(cb,'function_handle'), names{end+1} = callbackField{1}; end %#ok<AGROW>
end
end

function info = callbackSources(obj,names)
info = struct();
for i = 1:numel(names)
    name = names{i};
    try
        cb = obj.(name);
        if iscell(cb) && ~isempty(cb), cb = cb{1}; end
        if ~isa(cb,'function_handle'), continue; end
        meta = functions(cb);
        entry = struct();
        if isfield(meta,'function') && ischar(meta.function) && ~isempty(meta.function)
            entry.function = brief(meta.function,160);
        end
        if isfield(meta,'file') && ischar(meta.file) && ~isempty(meta.file)
            entry.file = meta.file;
        end
        info.(name) = entry;
    catch
        % Ignore callbacks whose metadata cannot be inspected.
    end
end
end

function result = invokeAction(obj,req)
names = callbacks(obj);
if isfield(req,'callback') && ismember(req.callback,names)
    name = req.callback;
elseif ~isfield(req,'callback') && isscalar(names)
    name = names{1};
else
    error('AgentMatlab:Callback','Specify one of the callbacks reported by inspect.');
end
if isprop(obj,'Enable') && ~strcmp(obj.Enable,'on')
    error('AgentMatlab:Disabled','Control disabled.');
end
cb = obj.(name);
if ~iscell(cb), cb = {cb}; end %#ok<NASGU> evalc
evt = []; %#ok<NASGU> evalc
if strcmp(name,'ValueChangedFcn')
    previous = obj.Value;
    if isfield(req,'previousValue'), previous = req.previousValue; end
    evt = matlab.ui.eventdata.ValueChangedData(obj.Value,previous); %#ok<NASGU> evalc
elseif strcmp(name,'ButtonPushedFcn')
    evt = matlab.ui.eventdata.ButtonPushedData(); %#ok<NASGU> evalc
elseif strcmp(name,'DataChangedFcn')
    previous = obj.Data;
    if isfield(req,'data')
        obj.Data = req.data;
    end
    if isfield(req,'previousData'), previous = req.previousData; end
    evt = struct('Source',obj,'EventName','DataChanged', ...
        'Data',obj.Data,'PreviousData',previous); %#ok<NASGU> evalc
elseif strcmp(name,'HTMLEventReceivedFcn')
    eventName = '';
    if isfield(req,'eventName'), eventName = char(string(req.eventName)); end
    eventData = struct();
    if isfield(req,'eventData'), eventData = req.eventData; end
    evt = struct('Source',obj,'EventName','HTMLEventReceived', ...
        'HTMLEventName',eventName,'HTMLEventData',eventData); %#ok<NASGU> evalc
elseif strcmp(name,'SelectionChangedFcn')
    evt = struct('Source',obj,'EventName','SelectionChanged'); %#ok<NASGU> evalc
end
result.output = evalc('feval(cb{1},obj,evt,cb{2:end});');
result.id = req.id;
result.callback = name;
end

function result = captureFigure(obj,path)
[~,~,ext] = fileparts(path);
if ~strcmpi(ext,'.png') || isfile(path) || isfolder(path)
    error('AgentMatlab:Path','Specify a new PNG file.');
end
fig = ancestor(obj,'figure');
if isempty(fig), error('AgentMatlab:Figure','Figure unavailable.'); end
drawnow nocallbacks;
try
    exportapp(fig,path);
    result.method = 'exportapp';
catch err
    if isfile(path), rethrow(err); end
    print(fig,path,'-dpng','-r120');
    result.method = 'print';
end
result.path = path;
end

function result = inspectGraphics(s)
% Include hidden-handle figures (App Designer), but skip the control panel.
figs = allchild(groot);
queue = num2cell(figs(isgraphics(figs,'figure')));
queue = queue(~cellfun(@(h) isequal(h,s.panel),queue));
parents = repmat({''},size(queue));
objects = {};
start = 1;
valid = cellfun(@isgraphics,s.handles);
s.handles = s.handles(valid);
s.ids = s.ids(valid);
while start <= numel(queue) && numel(objects)<500
    obj = queue{start};
    parent = parents{start};
    start = start+1;
    if ~isgraphics(obj) || isequal(obj,s.panel), continue; end
    idx = find(cellfun(@(h) isequal(h,obj),s.handles),1);
    if isempty(idx)
        idx = numel(s.ids)+1;
        s.handles{idx} = obj;
        s.ids{idx} = char(java.util.UUID.randomUUID());
    end
    id = s.ids{idx};
    props = struct();
    for propertyField = allowedProperties()
        name = propertyField{1};
        if ~isprop(obj,name), continue; end
        try
            value = obj.(name);
            if isa(value,'matlab.lang.OnOffSwitchState'), value = char(value); end
            if strcmp(name,'SelectedTab') && isprop(value,'Title'), value = value.Title; end
            if ischar(value) && numel(value)<=512
                props.(name) = value;
            elseif strcmp(name,'Data') && isstruct(value)
                encoded = jsonencode(value);
                if numel(encoded)<=1024
                    props.(name) = value;
                else
                    props.(name) = ['<struct: ' brief(strjoin(fieldnames(value),', '),220) '>'];
                end
            elseif numel(value)<=256 && (islogical(value) || ...
                    (isnumeric(value) && isreal(value) && ~issparse(value)) || ...
                    ((isstring(value) || iscellstr(value)) && sum(strlength(string(value)),'all')<=1024))
                props.(name) = value;
            end
        catch
            % Some graphics properties are unavailable until rendering.
        end
    end
    cbNames = callbacks(obj);
    objects{end+1} = struct('id',id,'parent',parent,'type',obj.Type, ...
        'class',class(obj),'properties',props,'callbacks',{cbNames}, ...
        'callbackSources',callbackSources(obj,cbNames)); %#ok<AGROW>
    if ismember(obj.Type,{'figure','uipanel','uitabgroup','uitab','uigridlayout','uibuttongroup'})
        children = allchild(obj);
    elseif isprop(obj,'Children')
        children = obj.Children;
    else
        children = [];
    end
    for i = 1:min(numel(children),501-numel(queue))
        queue{end+1} = children(i); %#ok<AGROW>
        parents{end+1} = id; %#ok<AGROW>
    end
end
% Callbacks may have paused or disconnected while reading the figures.
live = currentState();
if ~isequal(live.sessionId,s.sessionId) || live.paused
    error('AgentMatlab:Interrupted','Session changed during inspection.');
end
visible = ismember(s.ids,cellfun(@(o) o.id,objects,'UniformOutput',false));
live.handles = s.handles(visible);
live.ids = s.ids(visible);
saveState(live);
result.objects = objects;
result.truncated = start<=numel(queue);
end

function result = editorAction(req)
docs = matlab.desktop.editor.getAll();
files = arrayfun(@(d) d.Filename,docs,'UniformOutput',false);
keep = endsWith(files,'.m','IgnoreCase',true);
if ~isfield(req,'path')
    result.documents = arrayfun(@(d) struct('path',d.Filename,'modified',d.Modified), ...
        docs(keep),'UniformOutput',false);
    return;
end
idx = find(keep & strcmp(files,req.path));
if numel(idx)~=1
    error('AgentMatlab:Editor','Specify the full path of a single open .m file.');
end
doc = docs(idx);
if isfield(req,'text')
    if ~isfield(req,'expectedText') || ~isequal(doc.Text,req.expectedText)
        error('AgentMatlab:Conflict','The editor text changed. Read the document again.');
    end
    changed = changedLineRange(req.expectedText,req.text);
    doc.Text = req.text;
    % A newly opened desktop editor may publish the old buffer for one tick.
    started = tic;
    while ~isequal(doc.Text,req.text) && toc(started)<1
        pause(0.02);
    end
    if ~isequal(doc.Text,req.text)
        error('AgentMatlab:Readback','Editor text differs after the edit. Read again before continuing.');
    end
    try
        doc.goToLine(changed(1));
        doc.Selection = [changed(1) 1 changed(2) 1];
    catch
        % Selection highlight is visual feedback only.
    end
    result.changedLines = changed;
end
result.path = doc.Filename;
result.text = doc.Text;
result.modified = doc.Modified;
end

function range = changedLineRange(oldText,newText)
oldLines = splitlines(string(oldText));
newLines = splitlines(string(newText));
nOld = numel(oldLines);
nNew = numel(newLines);
nMin = min(nOld,nNew);
firstDiff = 1;
while firstDiff <= nMin && oldLines(firstDiff) == newLines(firstDiff)
    firstDiff = firstDiff + 1;
end
if firstDiff > nNew
    firstDiff = max(1,nNew);
end
lastOld = nOld;
lastNew = nNew;
while lastOld >= firstDiff && lastNew >= firstDiff && oldLines(lastOld) == newLines(lastNew)
    lastOld = lastOld - 1;
    lastNew = lastNew - 1;
end
lastDiff = max(firstDiff,lastNew);
range = [firstDiff lastDiff];
end

function text = overlayInvokeLabel(req,agent)
if isfield(req,'data') && isstruct(req.data) && isfield(req.data,'action')
    text = [agent ' · ' brief(char(string(req.data.action)),26)];
elseif isfield(req,'eventName') && ~isempty(req.eventName)
    text = [agent ' · ' brief(char(string(req.eventName)),26)];
elseif isfield(req,'callback') && ~isempty(req.callback)
    text = [agent ' · ' brief(char(string(req.callback)),26)];
else
    text = [agent ' · invoke'];
end
end

function vis = editorVisual(req,result,s,tr)
vis = struct('windowTitle','MATLAB','agent',s.agent,'label',[s.agent ' · Editor'],'where','Editor');
if isfield(result,'path') && ~isempty(result.path)
    [~,nm,ex] = fileparts(result.path);
    vis.label = [s.agent ' · ' brief([nm ex],26)];
    if isfield(result,'changedLines') && numel(result.changedLines)==2
        vis.where = sprintf('Editor · %s (L%d–L%d)',[nm ex],result.changedLines(1),result.changedLines(2));
    elseif isfield(req,'text')
        vis.where = ['Editor · ' nm ex];
    else
        vis.where = ['Editor · ' tr.readingWord ' ' nm ex];
    end
end
end

function vis = objectVisual(obj,req,labelText,s,tr)
vis = struct('windowTitle','MATLAB','agent',s.agent,'label',labelText,'where',targetLabel(req,s,tr));
try
    fig = ancestor(obj,'figure');
    if isempty(fig) || ~isgraphics(fig) || ~strcmp(fig.Visible,'on')
        vis.visible = false;
        return;
    end
    vis.visible = true;
    if isprop(fig,'Name') && ~isempty(fig.Name)
        vis.windowTitle = fig.Name;
    end
    vis.figureSize = figurePixels(fig);
catch
    % Visual metadata is best-effort only.
end
end

function motion = pointerMotion(obj,req)
% Where a person would press to do this, in figure pixels from the bottom left.
% kind: 'drag' (press at from, release at to), 'type' or 'click'.
motion = struct('from',[0 0],'to',[0 0],'kind','click','fraction',0);
box = pixelBox(obj);
centre = box(1:2)+box(3:4)/2;
from = centre;
to = centre;
isSet = strcmp(req.action,'set') || (isfield(req,'property') && ~isfield(req,'callback'));
name = '';
if isSet && isfield(req,'property'), name = req.property; end
type = lower(obj.Type);
at = [];
if isfield(req,'point') && numel(req.point)==2
    % Fractions from the top left corner, as read on a capture (uihtml pages).
    at = min(1,max(0,double(req.point(:).')));
end
if ~isempty(at)
    from = [box(1)+at(1)*box(3), box(2)+(1-at(2))*box(4)];
    to = from;
elseif contains(type,'slider')
    old = double(obj.Value);
    new = old;
    if strcmp(name,'Value') && isnumeric(req.value) && numel(req.value)==numel(old)
        new = reshape(double(req.value),size(old));
    end
    [~,k] = max(abs(new-old));
    limits = double(obj.Limits);
    vertical = strcmp(obj.Orientation,'vertical');
    from = trackPoint(box,(old(k)-limits(1))/diff(limits),vertical,0);
    to = trackPoint(box,(new(k)-limits(1))/diff(limits),vertical,0);
    motion.fraction = min(1,abs(new(k)-old(k))/diff(limits));
elseif strcmp(type,'uicontrol') && strcmp(obj.Style,'slider')
    span = obj.Max-obj.Min;
    new = obj.Value;
    if strcmp(name,'Value'), new = double(req.value); end
    vertical = box(4)>box(3);
    from = trackPoint(box,(obj.Value-obj.Min)/span,vertical,24);
    to = trackPoint(box,(new-obj.Min)/span,vertical,24);
    motion.fraction = min(1,abs(new-obj.Value)/span);
elseif strcmp(name,'View')
    % Turning a 3D plot: drag across it by the angle it turns.
    turn = double(req.value(:).')-obj.View;
    reach = [box(3) box(4)]*0.35;
    step = max(-reach,min(reach,[-turn(1) -turn(2)]*1.5));
    from = centre-step/2;
    to = centre+step/2;
    motion.fraction = min(1,norm(turn)/90);
elseif ismember(name,{'XLim','YLim','ZLim'})
    motion.fraction = 0.5;
elseif contains(type,'dropdown') || contains(type,'spinner') || contains(type,'datepicker')
    from(1) = box(1)+box(3)-11;
    to = from;
elseif contains(type,'checkbox') || contains(type,'radiobutton')
    from(1) = box(1)+min(8,box(3)/2);
    to = from;
elseif contains(type,'tabgroup') && strcmp(name,'SelectedTab')
    from = tabPoint(obj,req.value,box);
    to = from;
elseif contains(type,'listbox') && strcmp(name,'Value')
    from = listPoint(obj,req.value,box);
    to = from;
elseif strcmp(type,'line')
    from = curvePoint(obj,box);
    to = from;
elseif contains(type,'editfield') || contains(type,'textarea') || ...
        (strcmp(type,'uicontrol') && strcmp(obj.Style,'edit'))
    from(1) = box(1)+min(30,box(3)/2);
    to = from;
end
if ~isequal(from,to)
    motion.kind = 'drag';
elseif motion.fraction>0
    motion.kind = 'drag';
elseif isTyping(obj,name)
    motion.kind = 'type';
    motion.fraction = min(1,numel(char(string(req.value)))/40);
end
motion.from = from;
motion.to = to;
end

function tf = isTyping(obj,name)
tf = (strcmp(name,'Value') && contains(lower(obj.Type),'editfield') && ischar(obj.Value)) || ...
    (strcmp(name,'String') && strcmp(obj.Type,'uicontrol') && strcmp(obj.Style,'edit') && ischar(obj.String));
end

function p = trackPoint(box,fraction,vertical,arrow)
fraction = min(1,max(0,fraction));
if vertical
    p = [box(1)+box(3)/2, box(2)+arrow+fraction*(box(4)-2*arrow)];
else
    p = [box(1)+arrow+fraction*(box(3)-2*arrow), box(2)+box(4)/2];
end
end

function p = listPoint(obj,value,box)
% Rows have no public position either: their height follows the font size.
p = box(1:2)+box(3:4)/2;
items = obj.Items;
if ~isempty(obj.ItemsData), items = obj.ItemsData; end
if ~iscell(items), items = num2cell(items); end
if iscell(value) && ~isempty(value), value = value{1}; end
row = find(cellfun(@(item) isequal(string(item),string(value)),items),1);
if ~isempty(row)
    p(2) = box(2)+box(4)-min((row-0.5)*1.5*obj.FontSize,box(4)-6);
end
end

function p = curvePoint(obj,box)
% The visible point of a flat curve nearest the middle of its axes.
p = box(1:2)+box(3:4)/2;
ax = ancestor(obj,'axes');
if isempty(ax) || ~isequal(ax.View,[0 90]) || ~isnumeric(obj.XData) || ~isnumeric(obj.YData), return; end
fx = axisFraction(obj.XData,ax.XLim,ax.XScale,ax.XDir);
fy = axisFraction(obj.YData,ax.YLim,ax.YScale,ax.YDir);
away = hypot((fx-0.5)*box(3),(fy-0.5)*box(4));
away(fx<0 | fx>1 | fy<0 | fy>1) = NaN;
[nearest,k] = min(away);
if ~isempty(nearest) && ~isnan(nearest)
    p = box(1:2)+[fx(k) fy(k)].*box(3:4);
end
end

function f = axisFraction(data,limits,scale,direction)
data = double(data(:).');
limits = double(limits);
if strcmp(scale,'log')
    data(data<=0) = NaN;
    data = log10(data);
    limits = log10(limits);
end
f = (data-limits(1))/diff(limits);
if strcmp(direction,'reverse'), f = 1-f; end
end

function p = tabPoint(group,title,box)
% Tab headers have no public position: estimate it from the titles before it.
tabs = group.Children;
x = box(1)+2;
p = [x+20, box(2)+box(4)-12];
for k = 1:numel(tabs)
    width = 20+6.2*strlength(string(tabs(k).Title));
    if strcmp(tabs(k).Title,title)
        p(1) = x+width/2;
        return;
    end
    x = x+width;
end
end

function box = pixelBox(obj)
% Lines, surfaces and labels have no box of their own: use their axes.
if isa(obj,'matlab.ui.Figure')
    size = figurePixels(obj);
    box = [0 0 size];
    return;
end
while ~isprop(obj,'Position') || isempty(ancestor(obj,'figure')) || ...
        isa(obj,'matlab.graphics.primitive.Text') || isa(obj,'matlab.ui.container.Menu')
    obj = obj.Parent;
end
box = double(getpixelposition(obj,true));
end

function size = figurePixels(fig)
p = double(getpixelposition(fig));
size = p(3:4);
end

function applyValue(obj,name,value,motion)
% Moves the value along the same eased clock the pointer uses, then sets it exactly.
% Intermediate values never fire the control's own callbacks.
% Time MATLAB takes to paint a web control: aim that far ahead. Before R2025a it is
% slower, and drawnow alone already sets the pace.
lead = 0.05;
rest = 0.02;
if verLessThan('matlab','25.1'), lead = 0.12; rest = 0; end
old = obj.(name);
typed = strcmp(motion.kind,'type') && ischar(value);
numericDrag = strcmp(motion.kind,'drag') && isnumeric(value) && isnumeric(old) && ...
    isequal(size(old),size(value)) && all(isfinite(double([old(:);value(:)])));
try
    if typed || numericDrag
        wait = min(3,motion.startAt-clockNow());
        if wait>0, nap(wait); end
        while true
            u = (clockNow()+lead-motion.startAt)/motion.duration;
            if u>=1, break; end
            if typed
                obj.(name) = value(1:max(0,floor(u*numel(value))));
            else
                obj.(name) = old+(value-old)*easeInOut(u);
            end
            drawnow nocallbacks;
            if rest>0, nap(rest); end
        end
    end
    obj.(name) = value;
catch err
    if ~isequal(obj.(name),old), obj.(name) = old; end
    rethrow(err);
end
end

function y = easeInOut(u)
% Same curve as ease in overlay.py.
u = min(1,max(0,u));
y = u*u*(3-2*u);
end

function t = clockNow()
t = posixtime(datetime('now','TimeZone','UTC'));
end

function nap(seconds)
% pause would run queued callbacks in the middle of a drag.
try
    java.lang.Thread.sleep(round(1000*seconds));
catch
    started = tic;
    while toc(started)<seconds, end
end
end

function speed = pointerSpeed(s)
speed = 1;
if isfield(s,'speed') && ~isempty(s.speed)
    speed = s.speed;
elseif ispref('AgentMatlab','speed')
    speed = getpref('AgentMatlab','speed');
end
speed = min(3,max(0.25,double(speed)));
end

function speed = setSpeed(value)
validateattributes(value,{'numeric'},{'scalar','finite','>=',0.25,'<=',3});
s = currentState();
s.speed = double(value);
saveState(s);
setpref('AgentMatlab','speed',s.speed);
speed = s.speed;
if ~isempty(s.panel) && isgraphics(s.panel)
    tr = labels(s.lang,s.agent);
    set(findall(s.panel,'Tag','SpeedSlider'),'Value',speed);
    set(findall(s.panel,'Tag','SpeedLabel'),'Text',sprintf('%s %.2gx',tr.speedWord,speed));
end
end

function speedChanged(src,evt)
s = currentState();
if isgraphics(src) && isequal(ancestor(src,'figure'),s.panel), setSpeed(evt.Value); end
end
