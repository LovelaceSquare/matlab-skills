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

Use a compatible Python environment with MathWorks matlabengine for this release
(for example Python 3.11 with `matlabengine==24.1.*` for R2024a, or Python 3.12 with
`matlabengine==25.2.*` for R2025b) in a virtual environment. Reuse an existing one.
Run `python "<this folder>/scripts/controller.py" --list`. This never launches MATLAB.

Two modes use the exact same controller:

- **Shared owner desktop:** to work on the owner's already open MATLAB (their loaded
  variables, figures or GUIs), give them the line below with the actual absolute scripts
  directory (double any embedded apostrophes) and your own assistant name (for example
  `Claude`, `Codex`, `Gemini`, `Ada`) plus optional panel language (`'en'` or `'es'`).
  They run it once in that desktop:

```matlab
addpath('FULL_PATH_TO_SCRIPTS'); agent_share('AGENT_NAME')
```

- **Dedicated assistant desktop:** when the owner wants a separate MATLAB window with its
  own Command Window, Editor tabs and workspace, run
  `python "<this folder>/scripts/controller.py" --launch --agent AGENT_NAME` (optional
  `--lang es` and `--name SESSION_NAME`). Only launch a new MATLAB when the owner asks
  for one or agrees to open it.

The panel (`<Agent> | MATLAB`) starts minimized. Restore it to watch the live status
header (state, active script/line or window), the last 100 activity lines, and pause,
resume or disconnect. On Windows, controller.py also shows a transparent, click-through
overlay anchored only to the active MATLAB window (glowing frame, agent pointer and
bottom pill; pass `--no-overlay` to disable). Pausing blocks subsequent calls. It cannot
stop code in flight. Opening windows, dialogs and arbitrary callbacks can take focus.
Prefer existing handles, explicit parents, and drawnow nocallbacks. Avoid mouse and
keyboard automation, figure(n), gcf, cd, clear, close all, modal dialogs and waits.

## Commands

Use the exact session name printed by agent_share. Ask if the target is ambiguous.
Run `python "<this folder>/scripts/controller.py" --session NAME --agent AGENT_NAME --file REQUEST.json`
or send a UTF-8 JSON object on stdin. Begin with `{"action":"status"}`.
Check ok, paused and disconnected. Include the returned sessionId in each subsequent
request. The client deadline is 120 seconds (override with `--timeout SECONDS`).
Never silently refresh a stale id or replay a failed mutation. If a call
times out, check the panel and actual state before doing anything else.
Some new Engine connections never answer their first call; the controller detects it and
reconnects by itself, so a call may take several seconds longer. `AgentMatlab:Unreachable`
means MATLAB never answered (busy, or showing a dialog) and nothing was executed: that
request can be sent again. `AgentMatlab:Timeout` means it may have run: check first.

- workspace returns names, classes, sizes and bytes. Check names before creating variables.
- eval takes code in the base workspace and returns output. Use short steps. Protect
  existing variables, including ans. Only execute code the task calls for.
- inspect returns objects with id, parent, properties, callbacks and callbackSources
  (the .m file and function implementing each callback when known). Up to 500 objects,
  with large property values omitted. Match by hierarchy and Tag. Resolve ambiguity first.
- set takes id, property and value. Verify with inspect. Setting Value or Data does not
  fire an event. Numeric values of sliders, axis limits and View (3D rotation) move in
  small steps while the pointer drags them; text is typed letter by letter. No callback
  runs during the animation. Pass dates as text ("2026-12-20") and SelectedTab as the tab
  title. Lines and surfaces also accept Color, LineWidth, FaceAlpha, FaceColor, EdgeColor.
- speed takes value from 0.25 (slow) to 3 (fast) and sets how fast the pointer moves in
  that session. The owner can change it with the slider in the panel. `--speed N` changes
  one call only. Follow the owner's setting unless they ask for another.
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
  Check the result visually with capture. Pass `point:[x,y]` (fractions from the top left
  of the component, read on a capture) so the pointer lands on the right button. It only
  places the pointer: the action still goes through the app's protocol, not a physical click.
- Native OS and modal dialogs (uigetfile, uiputfile, uigetdir, uiimport, uialert,
  uiconfirm, inputdlg, listdlg): these block MATLAB's main thread until closed, causing
  AgentMatlab:Timeout on the call and AgentMatlab:Unreachable on later ones while open. Before invoking a
  button or action, check its label and callback source (callbackSources) to ensure it
  does not open a modal dialog. For file imports, pass the file path directly to the
  app's loader or load the variable into the workspace instead; if a native dialog is
  unavoidable, tell the owner to interact with it rather than triggering it blindly.
- capture takes a figure or descendant id and a new absolute PNG path. Inspect the PNG
  visually. A print fallback may omit controls. No desktop screenshot is taken.
- editor lists open .m documents. Supply path to read one. Supply that path, the exact
  expectedText and new text to replace the buffer without saving (also highlights the
  edited line range in MATLAB's Editor and reports changedLines). Re-read on conflict.
- Live Scripts (all modern releases): check `isMATLABReleaseOlderThan("R2025a")` first.
  - On R2025a+: plain-text Live Code `.m` files (`%[text]` blocks and the
    `%[appendix]{"version":"1.0"}` footer) open natively in the Live Editor (`open(path)`),
    can be edited section by section via `editor`, and run inline with
    `matlab.internal.liveeditor.executeAndSave(path)`.
  - On R2024b and earlier (e.g. R2024a): write a standard sectioned `.m` (`%%` headings
    and comments), convert it with `matlab.internal.liveeditor.openAndSave(srcM, dstMlx)`
    with two different paths (`openAndConvert` is the reverse: from `.mlx` to other formats)
    (or `matlab.desktop.editor.openDocument` + Save As `.mlx`), execute inline with
    `matlab.internal.liveeditor.executeAndSave(dstMlx)`, and open with `open(dstMlx)`.
- panel shows the controls if connected without them. disconnect ends controller access.

Report what changed and what remains open. Never put secrets in panel-visible code.
