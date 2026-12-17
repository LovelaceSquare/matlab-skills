"""Modern 32-bit ARGB (GDI+) click-through overlay owned by a single MATLAB window (Windows)."""
import ctypes
from ctypes import wintypes
import json
from pathlib import Path
import sys
import time

# Win32 constants
WS_POPUP = 0x80000000
WS_EX_LAYERED = 0x00080000
WS_EX_TRANSPARENT = 0x00000020
WS_EX_TOOLWINDOW = 0x00000080
WS_EX_NOACTIVATE = 0x08000000
GWLP_HWNDPARENT = -8
SW_SHOWNOACTIVATE = 4
SW_HIDE = 0
SWP_NOMOVE = 0x0002
SWP_NOSIZE = 0x0001
SWP_NOACTIVATE = 0x0010
SWP_NOOWNERZORDER = 0x0200
GW_HWNDPREV = 3
ULW_ALPHA = 0x00000002
AC_SRC_OVER = 0x00
AC_SRC_ALPHA = 0x01
DIB_RGB_COLORS = 0
BI_RGB = 0
PM_REMOVE = 0x0001

# GDI+ constants
SMOOTHING_ANTIALIAS = 4
TEXT_HINT_ANTIALIAS_GRIDFIT = 3
UNIT_PIXEL = 2
FONT_STYLE_REGULAR = 0
FONT_STYLE_BOLD = 1
STRING_ALIGN_NEAR = 0
STRING_ALIGN_CENTER = 1
PIXEL_FORMAT_32BPP_PARGB = 0x000E200B
HWND_TOP = 0

user32 = ctypes.windll.user32
gdi32 = ctypes.windll.gdi32
kernel32 = ctypes.windll.kernel32
gdiplus = ctypes.windll.gdiplus
dwmapi = ctypes.windll.dwmapi
DWMWA_EXTENDED_FRAME_BOUNDS = 9

# Proper 64-bit signatures
LRESULT = ctypes.c_ssize_t
WNDPROC = ctypes.WINFUNCTYPE(LRESULT, wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM)

user32.DefWindowProcW.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]
user32.DefWindowProcW.restype = LRESULT
user32.CreateWindowExW.argtypes = [
    wintypes.DWORD, wintypes.LPCWSTR, wintypes.LPCWSTR, wintypes.DWORD,
    ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
    wintypes.HWND, wintypes.HMENU, wintypes.HINSTANCE, wintypes.LPVOID,
]
user32.CreateWindowExW.restype = wintypes.HWND
user32.SetWindowLongPtrW.argtypes = [wintypes.HWND, ctypes.c_int, ctypes.c_ssize_t]
user32.SetWindowLongPtrW.restype = ctypes.c_ssize_t
user32.GetWindowLongW.argtypes = [wintypes.HWND, ctypes.c_int]
user32.GetWindowLongW.restype = wintypes.LONG
user32.IsWindowVisible.argtypes = [wintypes.HWND]
user32.IsWindowVisible.restype = wintypes.BOOL
user32.IsIconic.argtypes = [wintypes.HWND]
user32.IsIconic.restype = wintypes.BOOL
user32.GetWindowTextLengthW.argtypes = [wintypes.HWND]
user32.GetWindowTextLengthW.restype = ctypes.c_int
user32.GetWindowTextW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
user32.GetWindowTextW.restype = ctypes.c_int
user32.GetWindowRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
user32.GetWindowRect.restype = wintypes.BOOL
user32.GetWindow.argtypes = [wintypes.HWND, wintypes.UINT]
user32.GetWindow.restype = wintypes.HWND
user32.SetWindowPos.argtypes = [
    wintypes.HWND, wintypes.HWND, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, wintypes.UINT
]
user32.SetWindowPos.restype = wintypes.BOOL
user32.UpdateLayeredWindow.argtypes = [
    wintypes.HWND, wintypes.HDC, ctypes.POINTER(wintypes.POINT), ctypes.POINTER(wintypes.SIZE),
    wintypes.HDC, ctypes.POINTER(wintypes.POINT), wintypes.COLORREF, ctypes.c_void_p, wintypes.DWORD
]
user32.UpdateLayeredWindow.restype = wintypes.BOOL
dwmapi.DwmGetWindowAttribute.argtypes = [wintypes.HWND, wintypes.DWORD, ctypes.c_void_p, wintypes.DWORD]
dwmapi.DwmGetWindowAttribute.restype = ctypes.c_long
gdi32.CreateCompatibleDC.argtypes = [wintypes.HDC]
gdi32.CreateCompatibleDC.restype = wintypes.HDC
gdi32.CreateDIBSection.argtypes = [
    wintypes.HDC, ctypes.c_void_p, wintypes.UINT, ctypes.POINTER(ctypes.c_void_p), wintypes.HANDLE, wintypes.DWORD
]
gdi32.CreateDIBSection.restype = wintypes.HBITMAP
gdi32.SelectObject.argtypes = [wintypes.HDC, wintypes.HGDIOBJ]
gdi32.SelectObject.restype = wintypes.HGDIOBJ
gdi32.DeleteObject.argtypes = [wintypes.HGDIOBJ]
gdi32.DeleteDC.argtypes = [wintypes.HDC]
user32.GetDC.argtypes = [wintypes.HWND]
user32.GetDC.restype = wintypes.HDC
user32.ReleaseDC.argtypes = [wintypes.HWND, wintypes.HDC]
user32.DestroyWindow.argtypes = [wintypes.HWND]
user32.ShowWindow.argtypes = [wintypes.HWND, ctypes.c_int]
user32.UnregisterClassW.argtypes = [wintypes.LPCWSTR, wintypes.HINSTANCE]
gdiplus.GdiplusShutdown.argtypes = [ctypes.c_void_p]
gdiplus.GdipCreateBitmapFromScan0.argtypes = [
    ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)
]
gdiplus.GdipGetImageGraphicsContext.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)]
gdiplus.GdipDisposeImage.argtypes = [ctypes.c_void_p]
user32.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
kernel32.GetModuleHandleW.argtypes = [wintypes.LPCWSTR]
kernel32.GetModuleHandleW.restype = wintypes.HMODULE


class WNDCLASSEXW(ctypes.Structure):
    _fields_ = [
        ("cbSize", wintypes.UINT),
        ("style", wintypes.UINT),
        ("lpfnWndProc", WNDPROC),
        ("cbClsExtra", ctypes.c_int),
        ("cbWndExtra", ctypes.c_int),
        ("hInstance", wintypes.HINSTANCE),
        ("hIcon", wintypes.HICON),
        ("hCursor", wintypes.HANDLE),
        ("hbrBackground", wintypes.HBRUSH),
        ("lpszMenuName", wintypes.LPCWSTR),
        ("lpszClassName", wintypes.LPCWSTR),
        ("hIconSm", wintypes.HICON),
    ]


class BITMAPINFOHEADER(ctypes.Structure):
    _fields_ = [
        ("biSize", wintypes.DWORD),
        ("biWidth", wintypes.LONG),
        ("biHeight", wintypes.LONG),
        ("biPlanes", wintypes.WORD),
        ("biBitCount", wintypes.WORD),
        ("biCompression", wintypes.DWORD),
        ("biSizeImage", wintypes.DWORD),
        ("biXPelsPerMeter", wintypes.LONG),
        ("biYPelsPerMeter", wintypes.LONG),
        ("biClrUsed", wintypes.DWORD),
        ("biClrImportant", wintypes.DWORD),
    ]


class BITMAPINFO(ctypes.Structure):
    _fields_ = [("bmiHeader", BITMAPINFOHEADER), ("bmiColors", wintypes.DWORD * 3)]


class BLENDFUNCTION(ctypes.Structure):
    _fields_ = [
        ("BlendOp", ctypes.c_byte),
        ("BlendFlags", ctypes.c_byte),
        ("SourceConstantAlpha", ctypes.c_byte),
        ("AlphaFormat", ctypes.c_byte),
    ]


class GdiplusStartupInput(ctypes.Structure):
    _fields_ = [
        ("GdiplusVersion", wintypes.UINT),
        ("DebugEventCallback", ctypes.c_void_p),
        ("SuppressBackgroundThread", wintypes.BOOL),
        ("SuppressExternalCodecs", wintypes.BOOL),
    ]


class RectF(ctypes.Structure):
    _fields_ = [
        ("X", ctypes.c_float),
        ("Y", ctypes.c_float),
        ("Width", ctypes.c_float),
        ("Height", ctypes.c_float),
    ]


class PointF(ctypes.Structure):
    _fields_ = [("X", ctypes.c_float), ("Y", ctypes.c_float)]


def argb(a: int, r: int, g: int, b: int) -> int:
    return ((a & 0xFF) << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF)


def enable_dpi_awareness():
    try:
        ctypes.windll.shcore.SetProcessDpiAwareness(2)
    except Exception:
        try:
            user32.SetProcessDPIAware()
        except Exception:
            pass


def get_visible_window_rect(hwnd):
    rect = wintypes.RECT()
    try:
        if dwmapi.DwmGetWindowAttribute(
            hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, ctypes.byref(rect), ctypes.sizeof(rect)
        ) == 0:
            w = rect.right - rect.left
            h = rect.bottom - rect.top
            if w >= 180 and h >= 120:
                return (rect.left, rect.top, w, h)
    except Exception:
        pass
    if user32.GetWindowRect(hwnd, ctypes.byref(rect)):
        w = rect.right - rect.left
        h = rect.bottom - rect.top
        if w >= 180 and h >= 120:
            return (rect.left, rect.top, w, h)
    return None


def add_rounded_rect(path, x: float, y: float, w: float, h: float, r: float):
    r = max(1.0, min(r, w / 2.0, h / 2.0))
    d = r * 2.0
    gdiplus.GdipAddPathArc(path, ctypes.c_float(x), ctypes.c_float(y), ctypes.c_float(d), ctypes.c_float(d), ctypes.c_float(180), ctypes.c_float(90))
    gdiplus.GdipAddPathArc(path, ctypes.c_float(x + w - d), ctypes.c_float(y), ctypes.c_float(d), ctypes.c_float(d), ctypes.c_float(270), ctypes.c_float(90))
    gdiplus.GdipAddPathArc(path, ctypes.c_float(x + w - d), ctypes.c_float(y + h - d), ctypes.c_float(d), ctypes.c_float(d), ctypes.c_float(0), ctypes.c_float(90))
    gdiplus.GdipAddPathArc(path, ctypes.c_float(x), ctypes.c_float(y + h - d), ctypes.c_float(d), ctypes.c_float(d), ctypes.c_float(90), ctypes.c_float(90))
    gdiplus.GdipClosePathFigure(path)


def fill_rounded_rect(gfx, x, y, w, h, r, fill_color, border_color=None, border_width=1.0):
    path = ctypes.c_void_p()
    gdiplus.GdipCreatePath(0, ctypes.byref(path))
    add_rounded_rect(path, x, y, w, h, r)
    if fill_color is not None:
        brush = ctypes.c_void_p()
        gdiplus.GdipCreateSolidFill(wintypes.DWORD(fill_color), ctypes.byref(brush))
        gdiplus.GdipFillPath(gfx, brush, path)
        gdiplus.GdipDeleteBrush(brush)
    if border_color is not None:
        pen = ctypes.c_void_p()
        gdiplus.GdipCreatePen1(wintypes.DWORD(border_color), ctypes.c_float(border_width), UNIT_PIXEL, ctypes.byref(pen))
        gdiplus.GdipDrawPath(gfx, pen, path)
        gdiplus.GdipDeletePen(pen)
    gdiplus.GdipDeletePath(path)


def measure_text(gfx, text: str, font, fmt):
    layout = RectF(0, 0, 2000, 200)
    bounds = RectF()
    gdiplus.GdipMeasureString(
        gfx, ctypes.c_wchar_p(text), len(text), font,
        ctypes.byref(layout), fmt, ctypes.byref(bounds), None, None
    )
    return float(bounds.Width), float(bounds.Height)


def draw_text(gfx, text: str, font, fmt, x: float, y: float, w: float, h: float, color: int):
    brush = ctypes.c_void_p()
    gdiplus.GdipCreateSolidFill(wintypes.DWORD(color), ctypes.byref(brush))
    rect = RectF(x, y, w, h)
    gdiplus.GdipDrawString(gfx, ctypes.c_wchar_p(text), len(text), font, ctypes.byref(rect), fmt, brush)
    gdiplus.GdipDeleteBrush(brush)


def fill_ellipse(gfx, cx: float, cy: float, r: float, color: int):
    brush = ctypes.c_void_p()
    gdiplus.GdipCreateSolidFill(wintypes.DWORD(color), ctypes.byref(brush))
    gdiplus.GdipFillEllipse(
        gfx, brush,
        ctypes.c_float(cx - r), ctypes.c_float(cy - r),
        ctypes.c_float(r * 2.0), ctypes.c_float(r * 2.0)
    )
    gdiplus.GdipDeleteBrush(brush)


kernel32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
kernel32.OpenProcess.restype = wintypes.HANDLE
kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
kernel32.QueryFullProcessImageNameW.argtypes = [
    wintypes.HANDLE, wintypes.DWORD, wintypes.LPWSTR, ctypes.POINTER(wintypes.DWORD)
]
user32.GetClientRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
user32.ClientToScreen.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.POINT)]
user32.IsWindow.argtypes = [wintypes.HWND]
WS_EX_TOPMOST = 0x00000008
GWL_EXSTYLE = -20

ACCENTS = {
    "busy": (79, 124, 255),
    "writing": (124, 92, 255),
    "idle": (16, 185, 129),
    "paused": (245, 158, 11),
    "error": (239, 68, 68),
}


def accent(state):
    return ACCENTS.get(state.get("mode", "busy"), ACCENTS["busy"])


def window_scale(hwnd) -> float:
    try:
        user32.GetDpiForWindow.argtypes = [wintypes.HWND]
        return max(1.0, user32.GetDpiForWindow(hwnd) / 96.0)
    except Exception:
        return 1.0


def client_rect(hwnd):
    """Content area in physical screen pixels: what MATLAB's figure Position describes."""
    r = wintypes.RECT()
    origin = wintypes.POINT(0, 0)
    if not user32.GetClientRect(hwnd, ctypes.byref(r)) or r.right < 40 or r.bottom < 40:
        return None
    user32.ClientToScreen(hwnd, ctypes.byref(origin))
    return origin.x, origin.y, r.right, r.bottom


_image_names = {}


def process_image(pid: int) -> str:
    if pid not in _image_names:
        name = ""
        handle = kernel32.OpenProcess(0x1000, False, pid)
        if handle:
            buf = ctypes.create_unicode_buffer(1024)
            size = wintypes.DWORD(1024)
            if kernel32.QueryFullProcessImageNameW(handle, 0, buf, ctypes.byref(size)):
                name = Path(buf.value).name.lower()
            kernel32.CloseHandle(handle)
        _image_names[pid] = name
    return _image_names[pid]


class PROCESSENTRY32W(ctypes.Structure):
    _fields_ = [
        ("dwSize", wintypes.DWORD), ("cntUsage", wintypes.DWORD),
        ("th32ProcessID", wintypes.DWORD), ("th32DefaultHeapID", ctypes.c_size_t),
        ("th32ModuleID", wintypes.DWORD), ("cntThreads", wintypes.DWORD),
        ("th32ParentProcessID", wintypes.DWORD), ("pcPriClassBase", wintypes.LONG),
        ("dwFlags", wintypes.DWORD), ("szExeFile", wintypes.WCHAR * 260),
    ]


_families = {}


def process_family(pid: int) -> set:
    """The MATLAB engine, its launcher and its window processes (windows may belong to any)."""
    if pid in _families:
        return _families[pid]
    parents = {}
    kernel32.CreateToolhelp32Snapshot.restype = wintypes.HANDLE
    snap = kernel32.CreateToolhelp32Snapshot(2, 0)
    entry = PROCESSENTRY32W()
    entry.dwSize = ctypes.sizeof(entry)
    kernel32.Process32FirstW.argtypes = kernel32.Process32NextW.argtypes = [
        wintypes.HANDLE, ctypes.POINTER(PROCESSENTRY32W)]
    more = kernel32.Process32FirstW(snap, ctypes.byref(entry))
    while more:
        parents[entry.th32ProcessID] = (entry.th32ParentProcessID, entry.szExeFile.lower())
        more = kernel32.Process32NextW(snap, ctypes.byref(entry))
    kernel32.CloseHandle(snap)
    # Windows reuses process numbers: a closed launcher's can come back as a child of MATLAB,
    # and the chain of parents then goes round in a circle.
    root, seen = pid, set()
    while (root in parents and root not in seen
           and parents.get(parents[root][0], (0, ""))[1].startswith("matlab")):
        seen.add(root)
        root = parents[root][0]
    family = {root}
    grew = True
    while grew:
        extra = {p for p, (parent, exe) in parents.items()
                 if parent in family and exe.startswith("matlab")} - family
        grew = bool(extra)
        family |= extra
    _families[pid] = family
    return family


def find_target_window(state: dict):
    """The MATLAB window named in the state. Never a browser or folder that mentions MATLAB."""
    hint = (state.get("windowTitle") or "MATLAB").strip().lower()
    family = process_family(int(state["pid"])) if state.get("pid") else None
    fig = state.get("figureSize")
    matches = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def enum_proc(hwnd, _lparam):
        if not user32.IsWindowVisible(hwnd) or user32.IsIconic(hwnd):
            return True
        length = user32.GetWindowTextLengthW(hwnd)
        if length <= 0:
            return True
        buf = ctypes.create_unicode_buffer(length + 1)
        user32.GetWindowTextW(hwnd, buf, length + 1)
        low = buf.value.lower()
        if low.endswith("| matlab") or hint not in low:
            return True
        pid = wintypes.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        if family is not None:
            if pid.value not in family:
                return True
        elif not process_image(pid.value).startswith("matlab"):
            return True
        box = client_rect(hwnd)
        if not box:
            return True
        score = 100.0 if low == hint else (90.0 if low.startswith(hint) else 80.0)
        if isinstance(fig, list) and len(fig) == 2 and fig[0] > 0:
            # Same name twice: the one whose size matches the figure wins.
            score -= min(9.0, abs(box[2] / window_scale(hwnd) - fig[0]) / 20.0)
        matches.append((score, hwnd))
        return True

    user32.EnumWindows(enum_proc, 0)
    return max(matches)[1] if matches else None


class Canvas:
    """One premultiplied 32-bit frame for a layered window, drawn in logical (96 dpi) units."""

    def __init__(self, w: int, h: int, scale: float):
        self.w, self.h = w, h
        self.screen_dc = user32.GetDC(0)
        self.mem_dc = gdi32.CreateCompatibleDC(self.screen_dc)
        bmi = BITMAPINFO()
        bmi.bmiHeader.biSize = ctypes.sizeof(BITMAPINFOHEADER)
        bmi.bmiHeader.biWidth = w
        bmi.bmiHeader.biHeight = -h
        bmi.bmiHeader.biPlanes = 1
        bmi.bmiHeader.biBitCount = 32
        bmi.bmiHeader.biCompression = BI_RGB
        bits = ctypes.c_void_p()
        self.hbmp = gdi32.CreateDIBSection(
            self.mem_dc, ctypes.byref(bmi), DIB_RGB_COLORS, ctypes.byref(bits), None, 0)
        self.old_bmp = gdi32.SelectObject(self.mem_dc, self.hbmp)
        self.image = ctypes.c_void_p()
        self.gfx = ctypes.c_void_p()
        gdiplus.GdipCreateBitmapFromScan0(
            w, h, w * 4, PIXEL_FORMAT_32BPP_PARGB, bits, ctypes.byref(self.image))
        gdiplus.GdipGetImageGraphicsContext(self.image, ctypes.byref(self.gfx))
        gdiplus.GdipSetSmoothingMode(self.gfx, SMOOTHING_ANTIALIAS)
        gdiplus.GdipSetTextRenderingHint(self.gfx, TEXT_HINT_ANTIALIAS_GRIDFIT)
        gdiplus.GdipGraphicsClear(self.gfx, wintypes.DWORD(0))
        gdiplus.GdipScaleWorldTransform(self.gfx, ctypes.c_float(scale), ctypes.c_float(scale), 0)

    def text(self, text, size, align, x, y, h, color, pad=0.0, measure_only=False):
        family, font, fmt = ctypes.c_void_p(), ctypes.c_void_p(), ctypes.c_void_p()
        gdiplus.GdipCreateFontFamilyFromName(ctypes.c_wchar_p("Segoe UI"), None, ctypes.byref(family))
        gdiplus.GdipCreateFont(family, ctypes.c_float(size), FONT_STYLE_BOLD, UNIT_PIXEL, ctypes.byref(font))
        gdiplus.GdipCreateStringFormat(0x1000, 0, ctypes.byref(fmt))  # no wrap
        gdiplus.GdipSetStringFormatAlign(fmt, align)
        gdiplus.GdipSetStringFormatLineAlign(fmt, STRING_ALIGN_CENTER)
        width, _ = measure_text(self.gfx, text, font, fmt)
        if not measure_only:
            draw_text(self.gfx, text, font, fmt, x, y, width + pad, h, color)
        gdiplus.GdipDeleteStringFormat(fmt)
        gdiplus.GdipDeleteFont(font)
        gdiplus.GdipDeleteFontFamily(family)
        return width

    def commit(self, hwnd, left: int, top: int):
        gdiplus.GdipDeleteGraphics(self.gfx)
        gdiplus.GdipDisposeImage(self.image)
        dst, size, src = wintypes.POINT(left, top), wintypes.SIZE(self.w, self.h), wintypes.POINT(0, 0)
        blend = BLENDFUNCTION(AC_SRC_OVER, 0, -1, AC_SRC_ALPHA)
        user32.UpdateLayeredWindow(
            hwnd, self.screen_dc, ctypes.byref(dst), ctypes.byref(size),
            self.mem_dc, ctypes.byref(src), 0, ctypes.byref(blend), ULW_ALPHA)
        gdi32.SelectObject(self.mem_dc, self.old_bmp)
        gdi32.DeleteObject(self.hbmp)
        gdi32.DeleteDC(self.mem_dc)
        user32.ReleaseDC(0, self.screen_dc)


def render_frame(hwnd, rect, state: dict, scale: float):
    """Glowing border and bottom bar. Redrawn only when the text or the window changes."""
    left, top, pw, ph = rect
    canvas = Canvas(pw, ph, scale)
    gfx = canvas.gfx
    w, h = pw / scale, ph / scale
    ar, ag, ab = accent(state)
    for inset, alpha, width in ((1.5, 215, 2.5), (4.5, 65, 3.0), (8.0, 26, 4.0)):
        pen = ctypes.c_void_p()
        gdiplus.GdipCreatePen1(wintypes.DWORD(argb(alpha, ar, ag, ab)), ctypes.c_float(width), UNIT_PIXEL, ctypes.byref(pen))
        gdiplus.GdipDrawRectangle(
            gfx, pen, ctypes.c_float(inset), ctypes.c_float(inset),
            ctypes.c_float(max(1.0, w - inset * 2.0)), ctypes.c_float(max(1.0, h - inset * 2.0)))
        gdiplus.GdipDeletePen(pen)
    where = state.get("where") or "MATLAB"
    limit = max(12, min(54, int(w / 9) - 12))
    if len(where) > limit:
        where = where[:limit - 3] + "..."
    text = f"{state.get('agent') or 'Agent'}  ·  {where}"
    bar_w = min(canvas.text(text, 14.0, STRING_ALIGN_NEAR, 0, 0, 0, 0, measure_only=True) + 52.0, w - 24.0)
    bar_h = 36.0
    bx, by = (w - bar_w) / 2.0, h - bar_h - 14.0
    fill_rounded_rect(gfx, bx, by + 3.0, bar_w, bar_h, bar_h / 2.0, argb(75, 0, 0, 0))
    fill_rounded_rect(gfx, bx, by, bar_w, bar_h, bar_h / 2.0, argb(236, 17, 24, 39), argb(42, 255, 255, 255), 1.0)
    fill_ellipse(gfx, bx + 20.0, by + bar_h / 2.0, 8.5, argb(65, ar, ag, ab))
    fill_ellipse(gfx, bx + 20.0, by + bar_h / 2.0, 4.5, argb(255, ar, ag, ab))
    canvas.text(text, 14.0, STRING_ALIGN_NEAR, bx + 34.0, by, bar_h, argb(245, 248, 250, 252), pad=4.0)
    canvas.commit(hwnd, left, top)


CURSOR_W, CURSOR_H, HOT_X, HOT_Y = 640.0, 124.0, 320.0, 44.0


def render_cursor(hwnd, sx: float, sy: float, state: dict, scale: float, press: float, flip: bool):
    """Small window that follows the pointer, so it can move at full frame rate."""
    canvas = Canvas(int(CURSOR_W * scale), int(CURSOR_H * scale), scale)
    gfx = canvas.gfx
    ar, ag, ab = accent(state)
    cx, cy = HOT_X, HOT_Y
    for radius, alpha in ((24.0, 22), (17.0, 38), (11.0, 62)):
        fill_ellipse(gfx, cx, cy, radius, argb(alpha, ar, ag, ab))
    if press > 0.0:
        # Pressed: a solid ring that closes around the tip.
        ring = 30.0 - 14.0 * press
        pen = ctypes.c_void_p()
        gdiplus.GdipCreatePen1(wintypes.DWORD(argb(235, ar, ag, ab)), ctypes.c_float(3.0), UNIT_PIXEL, ctypes.byref(pen))
        gdiplus.GdipDrawEllipse(gfx, pen, ctypes.c_float(cx - ring), ctypes.c_float(cy - ring),
                                ctypes.c_float(ring * 2), ctypes.c_float(ring * 2))
        gdiplus.GdipDeletePen(pen)
    k = 1.25 - 0.15 * press
    shape = [(0, 0), (17.0, 12.5), (9.5, 13.5), (4.5, 22.0)]
    tip = (PointF * 4)(*[PointF(cx + x * k, cy + y * k) for x, y in shape])
    shadow = (PointF * 4)(*[PointF(p.X + 1.2, p.Y + 2.2) for p in tip])
    for points, color in ((shadow, argb(80, 15, 23, 42)), (tip, argb(255, ar, ag, ab))):
        brush = ctypes.c_void_p()
        gdiplus.GdipCreateSolidFill(wintypes.DWORD(color), ctypes.byref(brush))
        gdiplus.GdipFillPolygon(gfx, brush, points, 4, 0)
        gdiplus.GdipDeleteBrush(brush)
    pen = ctypes.c_void_p()
    gdiplus.GdipCreatePen1(wintypes.DWORD(argb(255, 255, 255, 255)), ctypes.c_float(1.8), UNIT_PIXEL, ctypes.byref(pen))
    gdiplus.GdipDrawPolygon(gfx, pen, tip, 4)
    gdiplus.GdipDeletePen(pen)

    tag = state.get("label") or state.get("agent") or "Agent"
    if len(tag) > 34:
        tag = tag[:31] + "..."
    tag_w = canvas.text(tag, 13.0, STRING_ALIGN_NEAR, 0, 0, 0, 0, measure_only=True) + 22.0
    tx = cx - tag_w - 10.0 if flip else cx + 20.0
    ty, tag_h = cy + 30.0, 27.0
    fill_rounded_rect(gfx, tx, ty + 2.0, tag_w, tag_h, tag_h / 2.0, argb(55, 15, 23, 42))
    fill_rounded_rect(gfx, tx, ty, tag_w, tag_h, tag_h / 2.0, argb(242, ar, ag, ab), argb(190, 255, 255, 255), 1.0)
    canvas.text(tag, 13.0, STRING_ALIGN_NEAR, tx + 10.0, ty, tag_h, argb(255, 255, 255, 255), pad=4.0)
    canvas.commit(hwnd, int(round(sx - HOT_X * scale)), int(round(sy - HOT_Y * scale)))


def ease(u: float) -> float:
    # Same curve as easeInOut in agent_matlab.m: pointer and control share one clock.
    u = max(0.0, min(1.0, u))
    return u * u * (3.0 - 2.0 * u)


def lerp(a, b, u):
    return a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u


def to_client(point, fig, box):
    """Figure units (origin bottom left) to physical pixels from the content corner.

    Measured from the bottom because classic figures keep their menus on top.
    """
    k = box[2] / float(fig[0])
    return point[0] * k, box[3] - point[1] * k


def motion_position(motion, fig, box, start, now):
    """Where the pointer is at this instant, and how pressed it is (0 to 1)."""
    a = to_client(motion["from"], fig, box)
    b = to_client(motion["to"], fig, box)
    t0, t1 = motion["travelStart"], motion["travelEnd"]
    d0, d1 = motion["dragStart"], motion["dragEnd"]
    if now < t1:
        pos = lerp(start, a, ease((now - t0) / max(0.001, t1 - t0)))
    elif d1 > d0 and now >= d0:
        pos = lerp(a, b, ease((now - d0) / (d1 - d0)))
    else:
        pos = a if d1 > d0 else b
    down, up = motion["pressAt"], motion["releaseAt"]
    press = 0.0
    if down <= now <= up:
        press = min(1.0, (now - down) / 0.08)
    elif up < now < up + 0.15:
        press = 1.0 - (now - up) / 0.15
    return pos, press


def keep_above(target, frame, cursor):
    """Order: cursor, frame, MATLAB window. Anything over MATLAB also covers the overlay."""
    if (user32.GetWindow(target, GW_HWNDPREV) == frame
            and user32.GetWindow(frame, GW_HWNDPREV) == cursor):
        return
    prev = user32.GetWindow(target, GW_HWNDPREV)
    while prev and prev in (frame, cursor):
        prev = user32.GetWindow(prev, GW_HWNDPREV)
    if prev and user32.GetWindowLongW(prev, GWL_EXSTYLE) & WS_EX_TOPMOST:
        prev = None
    flags = SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER
    user32.SetWindowPos(cursor, prev or HWND_TOP, 0, 0, 0, 0, flags)
    user32.SetWindowPos(frame, cursor, 0, 0, 0, 0, flags)


IDLE_EXIT = 180.0


def run_loop(state_path: Path):
    token = ctypes.c_void_p()
    startup = GdiplusStartupInput(1, None, False, False)
    if gdiplus.GdiplusStartup(ctypes.byref(token), ctypes.byref(startup), None) != 0:
        return 1
    ctypes.windll.winmm.timeBeginPeriod(1)

    hinst = kernel32.GetModuleHandleW(None)
    cls_name = f"AgentMatlabOverlay_{time.time_ns()}"
    wnd_proc = WNDPROC(lambda h, m, wp, lp: user32.DefWindowProcW(h, m, wp, lp))
    wc = WNDCLASSEXW()
    wc.cbSize = ctypes.sizeof(WNDCLASSEXW)
    wc.lpfnWndProc = wnd_proc
    wc.hInstance = hinst
    wc.lpszClassName = cls_name
    user32.RegisterClassExW(ctypes.byref(wc))
    ex_style = WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE
    frame, cursor = [
        user32.CreateWindowExW(ex_style, cls_name, "agent_matlab_overlay", WS_POPUP,
                               0, 0, 10, 10, None, None, hinst, None)
        for _ in range(2)
    ]
    ready_path = state_path.with_suffix(".ready")
    trace_path = state_path.with_suffix(".trace")
    ready_path.write_text("ready", encoding="ascii")

    visible = False
    state, stamp = None, None
    target, looked_at, looked_for = None, 0.0, None
    pos = start = None
    motion_id = None
    frame_key = None
    last_active = time.time()
    msg = wintypes.MSG()

    def hide():
        for h in (frame, cursor):
            user32.ShowWindow(h, SW_HIDE)

    try:
        while True:
            while user32.PeekMessageW(ctypes.byref(msg), None, 0, 0, PM_REMOVE):
                user32.TranslateMessage(ctypes.byref(msg))
                user32.DispatchMessageW(ctypes.byref(msg))

            try:
                current = state_path.stat().st_mtime_ns
                if current != stamp:
                    state = json.loads(state_path.read_text(encoding="utf-8"))
                    stamp = current
            except FileNotFoundError:
                break
            except (OSError, ValueError):
                pass  # Being replaced: keep the last good state.
            if state is None:
                time.sleep(0.02)
                continue
            if state.get("mode") == "off":
                break

            now = time.time()
            if now > float(state.get("expiresAt", 0)):
                if visible:
                    hide()
                    visible = False
                if now - last_active > IDLE_EXIT:
                    break
                time.sleep(0.03)
                continue
            last_active = now

            wanted = (state.get("windowTitle"), state.get("pid"), str(state.get("figureSize")))
            if wanted != looked_for or now - looked_at > 0.3 or not user32.IsWindow(target):
                found = find_target_window(state)
                looked_at, looked_for = now, wanted
                if found != target:
                    target, pos, frame_key = found, None, None
            box = client_rect(target) if target else None
            rect = get_visible_window_rect(target) if box else None
            if not rect:
                if visible:
                    hide()
                    visible = False
                time.sleep(0.03)
                continue

            scale = window_scale(target)
            motion, fig = state.get("motion"), state.get("figureSize")
            press = 0.0
            if pos is None:
                pos = (box[2] * 0.5, box[3] * 0.5)
            if motion and fig:
                if motion["id"] != motion_id:
                    motion_id, start = motion["id"], pos
                pos, press = motion_position(motion, fig, box, start, now)
            elif not fig:
                # Desktop actions have no known point: rest near the top right corner.
                rest = (max(60.0, box[2] - 260.0 * scale), 76.0 * scale)
                pos = lerp(pos, rest, 0.12)

            sx, sy = box[0] + pos[0], box[1] + pos[1]
            key = (rect, scale, state.get("mode"), state.get("agent"), state.get("where"))
            if key != frame_key:
                render_frame(frame, rect, state, scale)
                frame_key = key
            flip = pos[0] > box[2] - 230.0 * scale
            render_cursor(cursor, sx, sy, state, scale, press, flip)
            if not visible:
                for h in (frame, cursor):
                    user32.ShowWindow(h, SW_SHOWNOACTIVATE)
                visible = True
            keep_above(target, frame, cursor)
            if state.get("trace"):
                with trace_path.open("a", encoding="ascii") as log:
                    log.write(f"{now:.4f} {sx:.1f} {sy:.1f} {press:.2f} {motion_id}\n")
            moving = motion and now < motion["releaseAt"] + 0.3
            time.sleep(0.008 if moving or not fig else 0.03)
    finally:
        try:
            ready_path.unlink()
        except OSError:
            pass
        for h in (frame, cursor):
            user32.DestroyWindow(h)
        user32.UnregisterClassW(cls_name, hinst)
        gdiplus.GdiplusShutdown(token)
        ctypes.windll.winmm.timeEndPeriod(1)
    return 0


def main():
    if sys.platform != "win32" or len(sys.argv) < 2:
        return 0
    enable_dpi_awareness()
    try:
        return run_loop(Path(sys.argv[1]))
    except Exception:
        import traceback
        try:
            Path(sys.argv[1]).with_suffix(".err.log").write_text(
                traceback.format_exc(), encoding="utf-8"
            )
        except Exception:
            pass
        return 1


if __name__ == "__main__":
    sys.exit(main())
