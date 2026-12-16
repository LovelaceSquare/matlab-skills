function out = ada_matlab(requestJson)
% JSON endpoint for the owner's explicitly connected MATLAB desktop.
session = '';
summary = '';
try
    req = jsondecode(requestJson);
    action = req.action;
    state = currentState();
    switch action
        case 'connect'
            if ~state.disconnected
                error('Ada:Connected','Disconnect the current session first.');
            end
            state.sessionId = char(java.util.UUID.randomUUID());
            state.disconnected = false;
            saveState(state);
            if isfield(req,'panel') && isequal(req.panel,true)
                try
                    makePanel(state.sessionId);
                catch err
                    live = currentState();
                    if strcmp(live.sessionId,state.sessionId), disconnect(); end
                    rethrow(err);
                end
            end
            record(state.sessionId,'Conectado');
            result = statusInfo();
        case 'status'
            result = statusInfo();
        otherwise
            if state.disconnected || ~isfield(req,'sessionId') || ...
                    ~isequal(state.sessionId,req.sessionId)
                error('Ada:Disconnected','Connect from MATLAB and refresh the session.');
            end
            if strcmp(action,'disconnect')
                disconnect();
                result = statusInfo();
            elseif state.paused
                error('Ada:Paused','Resume the session from the MATLAB panel.');
            else
                session = state.sessionId;
                summary = describe(req);
                record(session,['En curso | ' summary]);
                result = dispatch(req,activeState(session));
            end
    end
    result.ok = true;
    out = jsonencode(result);
    if ~isempty(session)
        record(session,['OK | ' summary outcome(result)]);
    end
catch err
    if ~isempty(session)
        record(session,['Error | ' summary ' | ' brief(err.message,140)]);
    end
    out = jsonencode(struct('ok',false,'error',err.message,'identifier',err.identifier));
end
end

function state = currentState()
% Keep the pause switch alive across clear functions and engine reconnects.
state = getappdata(groot,'AdaMatlabControl');
if isempty(state)
    state = struct('sessionId','','paused',false,'disconnected',true, ...
        'panel',[],'handles',{{}},'ids',{{}});
end
end

function saveState(state)
setappdata(groot,'AdaMatlabControl',state);
end

function result = statusInfo()
s = currentState();
result = struct('sessionId',s.sessionId,'paused',s.paused, ...
    'disconnected',s.disconnected,'panel',~isempty(s.panel) && isgraphics(s.panel));
end

function s = activeState(session)
s = currentState();
if ~strcmp(session,s.sessionId) || s.paused
    error('Ada:Interrupted','MATLAB session changed or paused.');
end
end

function disconnect(src,~)
s = currentState();
if nargin && (~isgraphics(src) || ~isequal(ancestor(src,'figure'),s.panel)), return; end
if isappdata(groot,'AdaMatlabControl')
    rmappdata(groot,'AdaMatlabControl');
end
if ~isempty(s.panel) && isgraphics(s.panel)
    delete(s.panel);
end
end

function makePanel(session)
f = uifigure('Name','Ada | MATLAB','Visible','off','Position',[100 100 380 280]);
try
    f.Tag = 'AdaMatlabControl';
    f.CloseRequestFcn = @disconnect;
    f.DeleteFcn = @panelDeleted;
    uibutton(f,'Text','Pausar','Position',[12 236 170 32],'ButtonPushedFcn',@togglePause);
    uibutton(f,'Text','Desconectar','Position',[196 236 170 32],'ButtonPushedFcn',@disconnect);
    uitextarea(f,'Editable','off','Tag','History','Position',[12 12 354 212]);
    f.WindowState = 'minimized';
    % Register the panel before showing it. A close during rendering must win.
    live = activeState(session);
    if ~isempty(live.panel), error('Ada:Panel','Panel already open.'); end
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
    rmappdata(groot,'AdaMatlabControl');
end
end

function togglePause(btn,~)
s = currentState();
if ~isgraphics(btn) || ~isequal(ancestor(btn,'figure'),s.panel), return; end
s.paused = ~s.paused;
saveState(s);
if s.paused
    btn.Text = 'Reanudar';
    record(s.sessionId,'En pausa');
else
    btn.Text = 'Pausar';
    record(s.sessionId,'Reanudado');
end
end

function text = brief(text,limit)
text = strtrim(regexprep(text,'\s+',' '));
if numel(text)>limit, text = [text(1:limit) '...']; end
end

function text = describe(req)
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
        if isfield(req,'text'), text = [text ' | editar']; end
        if isfield(req,'path')
            [~,name,ext] = fileparts(req.path);
            text = [text ' | ' brief([name ext],64)];
        end
end
end

function text = outcome(result)
text = '';
if isfield(result,'objects')
    text = sprintf(' | %d objetos',numel(result.objects));
elseif isfield(result,'variables')
    text = sprintf(' | %d variables',numel(result.variables));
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
switch req.action
    case 'panel'
        if isempty(s.panel)
            makePanel(s.sessionId);
        end
        result = statusInfo();
    case 'workspace'
        entries = evalin('base','whos');
        result.variables = arrayfun(@(v) struct('name',v.name,'class',v.class, ...
            'size',v.size,'bytes',v.bytes),entries,'UniformOutput',false);
    case 'eval'
        code = req.code; %#ok<NASGU> evalc
        result.output = evalc('evalin(''base'',code);');
    case 'editor'
        result = editorAction(req);
    case 'inspect'
        result = inspectGraphics(s);
    case {'set','invoke','capture'}
        idx = find(strcmp(s.ids,req.id),1);
        if isempty(idx) || ~isgraphics(s.handles{idx})
            error('Ada:Stale','Object unavailable. Inspect again.');
        end
        obj = s.handles{idx};
        switch req.action
            case 'set'
                propertyName = req.property;
                if ~ismember(propertyName,allowedProperties()) || ~isprop(obj,propertyName)
                    error('Ada:Property','Unsupported property.');
                end
                value = req.value;
                if isnumeric(value) && isvector(value) && isrow(obj.(propertyName))
                    value = value(:).';
                end
                obj.(propertyName) = value;
                result.id = req.id;
            case 'invoke'
                result = invokeAction(obj,req);
            case 'capture'
                result = captureFigure(obj,req.path);
        end
    otherwise
        error('Ada:Action','Unknown MATLAB action.');
end
end

function names = allowedProperties()
names = {'Name','Tag','Title','Text','String','Value','Items','ItemsData', ...
    'Enable','Visible','Position','Style','Min','Max','Limits','Color', ...
    'BackgroundColor','ForegroundColor','FontColor','FontSize','FontWeight', ...
    'LineWidth','LineStyle','Marker','DisplayName','XLim','YLim','ZLim', ...
    'XData','YData','ZData','Label','Checked','Editable','Tooltip', ...
    'HTMLSource','Data','Placeholder','ColumnName','RowName'};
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
    error('Ada:Callback','Specify one of the callbacks reported by inspect.');
end
if isprop(obj,'Enable') && ~strcmp(obj.Enable,'on')
    error('Ada:Disabled','Control disabled.');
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
    error('Ada:Path','Specify a new PNG file.');
end
fig = ancestor(obj,'figure');
if isempty(fig), error('Ada:Figure','Figure unavailable.'); end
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
    error('Ada:Interrupted','Session changed during inspection.');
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
    error('Ada:Editor','Specify the full path of a single open .m file.');
end
doc = docs(idx);
if isfield(req,'text')
    if ~isfield(req,'expectedText') || ~isequal(doc.Text,req.expectedText)
        error('Ada:Conflict','The editor text changed. Read the document again.');
    end
    doc.Text = req.text;
    % A newly opened desktop editor may publish the old buffer for one tick.
    started = tic;
    while ~isequal(doc.Text,req.text) && toc(started)<1
        pause(0.02);
    end
    if ~isequal(doc.Text,req.text)
        error('Ada:Readback','Editor text differs after the edit. Read again before continuing.');
    end
end
result.path = doc.Filename;
result.text = doc.Text;
result.modified = doc.Modified;
end
