---
name: matlab-controller
description: Use when working in an open shared MATLAB desktop, including live figures, App Designer controls, the editor and workspace.
---

# MATLAB controller

Use the scripts next to this guide. Work only in a desktop the owner has chosen.
The controller uses shell commands and MATLAB Engine with the owner's local permissions.
Sharing gives local Engine clients full access to the user's MATLAB session. The panel
gates requests through this controller only. Closing it disconnects this controller.
The Engine stays shared until MATLAB exits. Do not bypass pause or reconnect yourself.

## Connect

Use a compatible Python environment with MathWorks matlabengine for this release.
For Windows R2024a, use Python 3.11 in a virtual environment and install
`matlabengine==24.1.*` there if needed. Reuse an existing one where available.
Run `python "<this folder>/scripts/controller.py" --list`. This never launches MATLAB.

If not connected, give the owner the following line with the actual absolute scripts
directory (double any embedded apostrophes). They run it once in the intended desktop.

```matlab
addpath('FULL_PATH_TO_SCRIPTS'); ada_share
```

The panel starts minimized. Restore Ada | MATLAB to watch the last 100 activity
lines and pause, resume or disconnect. Pausing blocks subsequent calls. It cannot
stop code in flight. Opening windows, dialogs and arbitrary callbacks can take focus.
Prefer existing handles, explicit parents, and drawnow nocallbacks. Avoid mouse and
keyboard automation, figure(n), gcf, cd, clear, close all, modal dialogs and waits.

## Commands

Use the exact name printed by ada_share. Ask if the target is ambiguous.
Run `python "<this folder>/scripts/controller.py" --session NAME --file REQUEST.json`
or send a UTF-8 JSON object on stdin. Begin with `{"action":"status"}`.
Check ok, paused and disconnected. Include the returned sessionId in each subsequent
request. The client deadline is 120 seconds (override with `--timeout SECONDS`).
Never silently refresh a stale id or replay a failed mutation. If a call
times out, check the panel and actual state before doing anything else.

- workspace returns names, classes, sizes and bytes. Check names before creating variables.
- eval takes code in the base workspace and returns output. Use short steps. Protect
  existing variables, including ans. Only execute code the task calls for.
- inspect returns objects with id, parent, properties, callbacks and callbackSources
  (the .m file and function implementing each callback when known). Up to 500 objects,
  with large property values omitted. Match by hierarchy and Tag. Resolve ambiguity first.
- set takes id, property and value. Verify with inspect. Setting Value or Data does not
  fire an event.
- invoke takes id and a reported callback name, e.g. ButtonPushedFcn, ValueChangedFcn,
  DataChangedFcn or HTMLEventReceivedFcn. Pass previousValue for ValueChangedFcn; pass
  data (and optional previousData) for DataChangedFcn; pass eventName and optional
  eventData for HTMLEventReceivedFcn. Only function handles and cell callbacks work.
  Synthetic events may lack fields that depend on a physical interaction. Do not retry
  automatically. Treat the side effects like a real button press.
- uihtml apps (matlab.ui.control.HTML): MATLAB Engine cannot read the HTML DOM inside a
  uihtml component. When inspect reports a uihtml object, read its HTMLSource and the .m
  files reported in callbackSources before acting so you know the exact action protocol
  and confirm the app can be driven natively via DataChangedFcn or HTMLEventReceivedFcn.
  Check the result visually with capture.
- Native OS and modal dialogs (uigetfile, uiputfile, uigetdir, uiimport, uialert,
  uiconfirm, inputdlg, listdlg): these block MATLAB's main thread until closed, causing
  Ada:Timeout on the call and on every subsequent request while open. Before invoking a
  button or action, check its label and callback source (callbackSources) to ensure it
  does not open a modal dialog. For file imports, pass the file path directly to the
  app's loader or load the variable into the workspace instead; if a native dialog is
  unavoidable, tell the owner to interact with it rather than triggering it blindly.
- capture takes a figure or descendant id and a new absolute PNG path. Inspect the PNG
  visually. A print fallback may omit controls. No desktop screenshot is taken.
- editor lists open .m documents. Supply path to read one. Supply that path, the exact
  expectedText and new text to replace the buffer without saving. Re-read on conflict.
- panel shows the controls if connected without them. disconnect ends controller access.

Report what changed and what remains open. Never put secrets in panel-visible code.
