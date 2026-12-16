function ada_share(showPanel)
% Connect only the desktop in which the owner runs this function.
if nargin < 1, showPanel = true; end
assert(strcmpi(fileparts(which('ada_matlab')),fileparts(mfilename('fullpath'))), ...
    'Another ada_matlab is first on the path. Check which ada_matlab -all.');
if ~matlab.engine.isEngineShared
    matlab.engine.shareEngine;
end
s = jsondecode(ada_matlab(jsonencode(struct('action','connect','panel',showPanel))));
if ~s.ok, error('Ada:Connect','%s',s.error); end
fprintf('Ada | MATLAB   %s\n',matlab.engine.engineName);
fprintf('Pause blocks new commands. Close the panel to disconnect Ada.\n');
fprintf('The MATLAB Engine remains shared until MATLAB exits.\n');
end
