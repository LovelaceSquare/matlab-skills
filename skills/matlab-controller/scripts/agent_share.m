function agent_share(agentName,showPanel,lang)
% Connect only the desktop in which the owner runs this function.
% Usage: agent_share() | agent_share('Claude') | agent_share('Ada', true, 'es')
if nargin < 1 || isempty(agentName), agentName = 'Agent'; end
if nargin < 2 || isempty(showPanel), showPanel = true; end
if nargin < 3 || isempty(lang), lang = 'en'; end
agentName = char(string(agentName));
lang = lower(char(string(lang)));
assert(strcmpi(fileparts(which('agent_matlab')),fileparts(mfilename('fullpath'))), ...
    'Another agent_matlab is first on the path. Check which agent_matlab -all.');
if ~matlab.engine.isEngineShared
    matlab.engine.shareEngine;
end
req = struct('action','connect','panel',logical(showPanel),'agent',agentName,'lang',lang);
s = jsondecode(agent_matlab(jsonencode(req)));
if ~s.ok, error('AgentMatlab:Connect','%s',s.error); end
fprintf('%s | MATLAB   %s\n',agentName,matlab.engine.engineName);
if strcmp(lang,'es')
    fprintf('Pausar bloquea nuevas órdenes. Cierra el panel para desconectar a %s.\n',agentName);
    fprintf('El MATLAB Engine sigue compartido hasta que cierres MATLAB.\n');
else
    fprintf('Pause blocks new commands. Close the panel to disconnect %s.\n',agentName);
    fprintf('The MATLAB Engine remains shared until MATLAB exits.\n');
end
end
