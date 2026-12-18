/*
 * Input Sequence for Nextpad++ (macOS)
 *
 * Numbers every selection / caret from a one-line pattern such as "0+1",
 * "001+5", "A+1" or "5+1:4:16", previewing the result live in the document.
 * Port of dasu88/NPPInputSequence v1.5.3 (inspired by tomoki1207/
 * vscode-input-sequence). The grammar lives in SequenceSpec.cpp; this file is
 * the macOS side: the input window and the live preview, which mirror the
 * Windows plugin:
 *
 *   - the preview edits the document inside ONE undo action, so Apply keeps
 *     it as a single undo step and Cancel undoes it;
 *   - while the window is open, mouse and keyboard input to the editor
 *     window is held back (scrolling still works), as the Windows message
 *     loop does;
 *   - the editor's scroll position is restored after each preview step.
 *
 * Only the published plugin interface is used; no host changes.
 */

#include "NppPluginInterfaceMac.h"
#include "Scintilla.h"
#include "SequenceSpec.h"

#import <Cocoa/Cocoa.h>
#include <algorithm>
#include <string>
#include <vector>

#ifndef ISQ_VERSION_STR
#define ISQ_VERSION_STR "dev"
#endif

static const char *PLUGIN_NAME = "Input Sequence";
enum { kCmdInput = 0, kCmdAbout, NB_FUNC };
static FuncItem funcItem[NB_FUNC];
NppData nppData;

// Windows: Ctrl+Alt+0. Ctrl+Option+0 here (the host wires chords with Cmd or Ctrl).
static ShortcutKey skInput = { true, true, false, false, '0' };

// ── Editor access ───────────────────────────────────────────────────────

static intptr_t npp(uint32_t msg, uintptr_t w = 0, intptr_t l = 0)
{
    return nppData._sendMessage(nppData._nppHandle, msg, w, l);
}

static NppHandle curSci()
{
    int which = -1;
    npp(NPPM_GETCURRENTSCINTILLA, 0, (intptr_t)&which);
    if (which == -1) return 0;
    return (which == 1) ? nppData._scintillaSecondHandle : nppData._scintillaMainHandle;
}

static intptr_t sciOn(NppHandle h, uint32_t msg, uintptr_t w = 0, intptr_t l = 0)
{
    return h ? nppData._sendMessage(h, msg, w, l) : 0;
}

static std::string textRange(NppHandle h, intptr_t a, intptr_t b)
{
    if (b <= a) return {};
    std::string buf((size_t)(b - a) + 1, '\0');
    Sci_TextRangeFull tr;
    tr.chrg.cpMin = a;
    tr.chrg.cpMax = b;
    tr.lpstrText = buf.data();
    sciOn(h, SCI_GETTEXTRANGEFULL, 0, (intptr_t)&tr);
    buf.resize((size_t)(b - a));
    return buf;
}

// ── The preview session (Windows PreviewSession) ────────────────────────

struct Viewport { intptr_t firstVisibleLine = 0, xOffset = 0; };

struct Range {
    intptr_t position;
    size_t sequenceIndex;   // the selection's own index: numbers follow selection order
    std::string original;
    std::string preview;
};

static struct {
    NppHandle editor = 0;
    intptr_t doc = 0;            // SCI_GETDOCPOINTER of the document being edited
    Viewport viewport;
    std::vector<Range> ranges;
    bool undoActionOpen = false;
    bool previewApplied = false;
} gSession;

// A document whose undo action is still open because the user left it while
// the window was up (e.g. via the menu bar); closed when it is shown again.
static intptr_t gDetachedDoc = 0;

static Viewport captureViewport(NppHandle h)
{
    return { sciOn(h, SCI_GETFIRSTVISIBLELINE), sciOn(h, SCI_GETXOFFSET) };
}

static void restoreViewport(NppHandle h, const Viewport &v)
{
    sciOn(h, SCI_SETFIRSTVISIBLELINE, (uintptr_t)v.firstVisibleLine);
    sciOn(h, SCI_SETXOFFSET, (uintptr_t)v.xOffset);
}

static bool startPreviewSession()
{
    gSession = {};
    NppHandle h = curSci();
    if (!h) return false;
    gSession.editor = h;
    gSession.doc = sciOn(h, SCI_GETDOCPOINTER);
    gSession.viewport = captureViewport(h);
    if (sciOn(h, SCI_GETREADONLY)) return false;

    const int n = (int)sciOn(h, SCI_GETSELECTIONS);
    for (int i = 0; i < n; ++i) {
        intptr_t a = sciOn(h, SCI_GETSELECTIONNSTART, (uintptr_t)i);
        intptr_t b = sciOn(h, SCI_GETSELECTIONNEND, (uintptr_t)i);
        std::string original = textRange(h, a, b);
        gSession.ranges.push_back({a, (size_t)i, original, original});
    }
    std::stable_sort(gSession.ranges.begin(), gSession.ranges.end(), [](const Range &x, const Range &y) {
        if (x.position != y.position) return x.position < y.position;
        return x.original.size() < y.original.size();
    });
    sciOn(h, SCI_BEGINUNDOACTION);
    gSession.undoActionOpen = true;
    return true;
}

static bool sessionIsOnScreen()
{
    return gSession.undoActionOpen && curSci() == gSession.editor &&
           sciOn(gSession.editor, SCI_GETDOCPOINTER) == gSession.doc;
}

static void renderPreview(NSString *pattern)
{
    if (!sessionIsOnScreen()) return;
    NSData *u32 = [pattern dataUsingEncoding:NSUTF32LittleEndianStringEncoding] ?: [NSData data];
    std::wstring input((const wchar_t *)u32.bytes, u32.length / sizeof(wchar_t));
    isq::SequenceSpec spec{};
    std::wstring error;
    const bool valid = isq::parseSpec(input, spec, error);
    // Earlier replacements shift the byte positions of later selections.
    intptr_t offset = 0;
    for (auto &range : gSession.ranges) {
        const intptr_t position = range.position + offset;
        range.position = position;
        const intptr_t oldLength = (intptr_t)range.preview.size();
        std::string value = range.original;
        if (valid)
            value = spec.literalOnly ? spec.suffix
                                     : isq::formatNumber(spec.start + spec.step * (long long)range.sequenceIndex, spec);
        if (value == range.preview) continue;
        sciOn(gSession.editor, SCI_SETTARGETRANGE, (uintptr_t)position, position + oldLength);
        const intptr_t newLength = sciOn(gSession.editor, SCI_REPLACETARGET, value.size(), (intptr_t)value.data());
        offset += newLength - oldLength;
        range.preview.swap(value);
        gSession.previewApplied = true;
    }
    restoreViewport(gSession.editor, gSession.viewport);
}

static void finishPreview(bool keepPreview)
{
    if (!gSession.undoActionOpen) return;
    gSession.undoActionOpen = false;
    if (sciOn(gSession.editor, SCI_GETDOCPOINTER) != gSession.doc) {
        // Another document is showing: it cannot be undone from here. Close
        // its undo action when it comes back; the preview stays as one step.
        gDetachedDoc = gSession.doc;
        return;
    }
    sciOn(gSession.editor, SCI_ENDUNDOACTION);
    if (!keepPreview && gSession.previewApplied) sciOn(gSession.editor, SCI_UNDO);
    restoreViewport(gSession.editor, gSession.viewport);
}

// ── The input window ────────────────────────────────────────────────────

@interface ISQController : NSObject <NSWindowDelegate, NSTextFieldDelegate>
@property (strong) NSPanel *panel;
@property (strong) NSTextField *field;
@property (strong) id monitor;
@property (weak) NSWindow *owner;
- (void)open;
- (void)closeKeeping:(BOOL)keep;
@end

static ISQController *gController = nil;

@implementation ISQController

- (void)build
{
    NSPanel *p = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 478, 118)
                                            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                              backing:NSBackingStoreBuffered defer:YES];
    p.title = @"Input Sequence";
    p.releasedWhenClosed = NO;
    p.hidesOnDeactivate = NO;
    p.becomesKeyOnlyIfNeeded = NO;
    p.delegate = self;
    NSView *c = p.contentView;

    NSTextField *label = [NSTextField labelWithString:@"Format: <start> <operator> <step> : <digits> : <radix>"];
    label.frame = NSMakeRect(16, 86, 446, 18);
    label.font = [NSFont systemFontOfSize:12];
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [c addSubview:label];

    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 54, 446, 24)];
    f.stringValue = @"0+1";
    f.font = [NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightRegular];
    f.delegate = self;
    f.toolTip = @"Examples: 0+1   10-2   001+5   A+1   5+1:4:16   'id-'1+1";
    [c addSubview:f];
    self.field = f;

    NSButton *apply = [NSButton buttonWithTitle:@"Apply" target:self action:@selector(apply:)];
    apply.frame = NSMakeRect(290, 12, 84, 30);
    apply.keyEquivalent = @"\r";
    [c addSubview:apply];
    NSButton *cancel = [NSButton buttonWithTitle:@"Cancel" target:self action:@selector(cancel:)];
    cancel.frame = NSMakeRect(378, 12, 84, 30);
    cancel.keyEquivalent = @"\033";
    [c addSubview:cancel];

    self.panel = p;
}

- (void)open
{
    if (!self.panel) [self build];
    NSWindow *owner = NSApp.mainWindow ?: NSApp.keyWindow;
    self.owner = owner;
    if (owner) {
        NSRect o = owner.frame, r = self.panel.frame;
        NSPoint at = NSMakePoint(NSMidX(o) - r.size.width / 2, NSMidY(o) - r.size.height / 2);
        NSRect vis = (owner.screen ?: NSScreen.mainScreen).visibleFrame;
        at.x = std::max(NSMinX(vis), std::min(at.x, NSMaxX(vis) - r.size.width));
        at.y = std::max(NSMinY(vis), std::min(at.y, NSMaxY(vis) - r.size.height));
        [self.panel setFrameOrigin:at];
        [owner addChildWindow:self.panel ordered:NSWindowAbove];
    }
    self.field.stringValue = @"0+1";
    [self.panel makeKeyAndOrderFront:nil];
    [self.panel makeFirstResponder:self.field];
    [self.field selectText:nil];
    [self installMonitor];
    renderPreview(self.field.stringValue);
}

// Hold back input to the editor window while the preview is open (the
// Windows message loop does the same); scrolling goes through, and the
// scrolled position becomes the one the preview keeps.
- (void)installMonitor
{
    if (self.monitor) return;
    NSEventMask mask = NSEventMaskKeyDown | NSEventMaskLeftMouseDown | NSEventMaskLeftMouseUp |
        NSEventMaskLeftMouseDragged | NSEventMaskRightMouseDown | NSEventMaskRightMouseUp |
        NSEventMaskOtherMouseDown | NSEventMaskOtherMouseUp | NSEventMaskScrollWheel;
    __weak ISQController *weakSelf = self;
    self.monitor = [NSEvent addLocalMonitorForEventsMatchingMask:mask handler:^NSEvent *(NSEvent *e) {
        ISQController *s = weakSelf;
        if (!s || !s.panel.isVisible) return e;
        if (e.type == NSEventTypeScrollWheel) {
            if (e.window == s.owner)
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (sessionIsOnScreen()) gSession.viewport = captureViewport(gSession.editor);
                });
            return e;
        }
        if (e.window == s.panel) {
            // In the field only the editing shortcuts; anything else (Cmd+W,
            // Cmd+S, Cmd+Q, ...) would reach the editor's menus.
            if (e.type == NSEventTypeKeyDown && (e.modifierFlags & NSEventModifierFlagCommand)) {
                NSString *k = e.charactersIgnoringModifiers.lowercaseString;
                if (![@[@"a", @"c", @"v", @"x", @"z"] containsObject:k]) return nil;
            }
            return e;
        }
        if (e.window == s.owner) {
            if (e.type != NSEventTypeLeftMouseUp && e.type != NSEventTypeRightMouseUp &&
                e.type != NSEventTypeOtherMouseUp)
                [s.panel makeKeyAndOrderFront:nil];
            return nil;
        }
        return e;
    }];
}

- (void)removeMonitor
{
    if (self.monitor) { [NSEvent removeMonitor:self.monitor]; self.monitor = nil; }
}

- (void)controlTextDidChange:(NSNotification *)note
{
    renderPreview(self.field.stringValue);
}

- (void)apply:(id)sender
{
    NSData *u32 = [self.field.stringValue dataUsingEncoding:NSUTF32LittleEndianStringEncoding] ?: [NSData data];
    std::wstring input((const wchar_t *)u32.bytes, u32.length / sizeof(wchar_t));
    isq::SequenceSpec spec{};
    std::wstring error;
    if (!isq::parseSpec(input, spec, error)) {
        NSAlert *a = [[NSAlert alloc] init];
        a.alertStyle = NSAlertStyleWarning;
        a.messageText = @"Input Sequence";
        a.informativeText = [NSString stringWithUTF8String:isq::toUtf8(error).c_str()] ?: @"";
        [a beginSheetModalForWindow:self.panel completionHandler:nil];
        return;
    }
    renderPreview(self.field.stringValue);
    [self closeKeeping:YES];
}

- (void)cancel:(id)sender { [self closeKeeping:NO]; }

- (BOOL)windowShouldClose:(NSWindow *)w
{
    [self closeKeeping:NO];
    return NO;
}

- (void)closeKeeping:(BOOL)keep
{
    [self removeMonitor];
    finishPreview(keep);
    NSWindow *owner = self.owner;
    if (self.panel.attachedSheet) [self.panel endSheet:self.panel.attachedSheet];
    [owner removeChildWindow:self.panel];
    [self.panel orderOut:nil];
    [owner makeKeyAndOrderFront:nil];
}

@end

// ── Commands ────────────────────────────────────────────────────────────

static void openInputDialog()
{
    if (gController.panel.isVisible) { [gController.panel makeKeyAndOrderFront:nil]; return; }
    if (!startPreviewSession()) {
        NSBeep();   // no editor, or the document is read-only
        return;
    }
    if (!gController) gController = [[ISQController alloc] init];
    [gController open];
}

static void showAbout()
{
    NSAlert *a = [[NSAlert alloc] init];
    a.messageText = @"Input Sequence";
    a.informativeText =
        @"Numbers every selection or caret from a pattern, with a live preview in the document.\n\n"
        @"Pattern: <start> <operator> <step> : <digits> : <radix>\n"
        @"  0+1      0, 1, 2, ...\n"
        @"  10-2     10, 8, 6, ...\n"
        @"  001+5    001, 006, 011, ...\n"
        @"  A+1      A, B, C, ...\n"
        @"  5+1:4:16 0005 ... 0009, 000A (hexadecimal)\n"
        @"  'id-'1+1 id-1, id-2, ... (quoted text is kept as is)\n\n"
        @"Numbers follow the order the selections were made. Apply keeps the result as one undo step; "
        @"Cancel or Escape restores the text.\n\n"
        @"Shortcut: Ctrl+Option+0\n\n"
        @"ver. " ISQ_VERSION_STR "\n"
        @"Original plugin by dasu88 (github.com/dasu88/NPPInputSequence), "
        @"inspired by vscode-input-sequence. macOS port for Nextpad++.";
    [a runModal];
}

// ── Exports ─────────────────────────────────────────────────────────────

extern "C" NPP_EXPORT void setInfo(NppData data)
{
    nppData = data;
    strlcpy(funcItem[kCmdInput]._itemName, "Input Sequence…", NPP_MENU_ITEM_SIZE);
    funcItem[kCmdInput]._pFunc = openInputDialog;
    funcItem[kCmdInput]._init2Check = false;
    funcItem[kCmdInput]._pShKey = &skInput;
    strlcpy(funcItem[kCmdAbout]._itemName, "About Input Sequence", NPP_MENU_ITEM_SIZE);
    funcItem[kCmdAbout]._pFunc = showAbout;
    funcItem[kCmdAbout]._init2Check = false;
    funcItem[kCmdAbout]._pShKey = nullptr;
}

extern "C" NPP_EXPORT const char *getName() { return PLUGIN_NAME; }

extern "C" NPP_EXPORT FuncItem *getFuncsArray(int *nbF)
{
    *nbF = NB_FUNC;
    return funcItem;
}

extern "C" NPP_EXPORT void beNotified(SCNotification *n)
{
    switch (n->nmhdr.code) {
        case NPPN_BUFFERACTIVATED: {
            // The window is up but another document came forward (menu bar):
            // end the session keeping the preview; it is closed in its own
            // document once that document is shown again.
            if (gController.panel.isVisible && !sessionIsOnScreen()) [gController closeKeeping:YES];
            if (gDetachedDoc) {
                NppHandle h = curSci();
                if (h && sciOn(h, SCI_GETDOCPOINTER) == gDetachedDoc) {
                    sciOn(h, SCI_ENDUNDOACTION);
                    gDetachedDoc = 0;
                }
            }
            break;
        }
        case NPPN_SHUTDOWN:
            if (gController.panel.isVisible) [gController closeKeeping:NO];
            break;
        default:
            break;
    }
}

extern "C" NPP_EXPORT intptr_t messageProc(uint32_t, uintptr_t, intptr_t) { return 1; }
