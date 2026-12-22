// spy.m: loaded into the app, it writes down who moves or sizes a window, with the callers.
// clang -dynamiclib -fobjc-arc -framework Cocoa -o spy.dylib spy.m
#import <Cocoa/Cocoa.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <execinfo.h>

static FILE *out;
static CFAbsoluteTime began;
static int inside;

static void say(NSString *what) {
    fprintf(out, "%8.3f %s\n", CFAbsoluteTimeGetCurrent() - began, what.UTF8String);
    fflush(out);
}

static void callers(void) {
    void *frames[30];
    int n = backtrace(frames, 30);
    char **names = backtrace_symbols(frames, n);
    for (int i = 2; i < n; i++) fprintf(out, "            %s\n", names[i] + 4);
    free(names);
    fflush(out);
}

static BOOL ours(NSWindow *w) { return [NSStringFromClass(object_getClass(w)) containsString:@"Winit"]; }
static NSString *r2s(NSRect r) { return [NSString stringWithFormat:@"(%g %g %g %g)", r.origin.x, r.origin.y, r.size.width, r.size.height]; }

static NSRect rectOf(NSWindow *w, SEL s) {
#if defined(__x86_64__)
    return ((NSRect (*)(id, SEL))objc_msgSend_stret)(w, s);
#else
    return ((NSRect (*)(id, SEL))objc_msgSend)(w, s);
#endif
}

// What the window keeps for itself: every getter of a rectangle with "frame" in its name.
static void kept(NSWindow *w, NSString *when) {
    say([NSString stringWithFormat:@"== %@ frame %@ zoomed %d mask %lx", when, r2s(w.frame), w.isZoomed, (unsigned long)w.styleMask]);
    unsigned count = 0;
    Method *all = class_copyMethodList(NSWindow.class, &count);
    for (unsigned i = 0; i < count; i++) {
        NSString *name = NSStringFromSelector(method_getName(all[i]));
        const char *type = method_getTypeEncoding(all[i]);
        if ([name containsString:@":"] || ![name.lowercaseString containsString:@"frame"] || !type || strncmp(type, "{CGRect=", 8)) continue;
        @try { say([NSString stringWithFormat:@"     %@ = %@", name, r2s(rectOf(w, method_getName(all[i])))]); }
        @catch (NSException *e) { say([NSString stringWithFormat:@"     %@ threw", name]); }
    }
    free(all);
}

#define NOTE(self, ...) if (ours(self) && inside == 0) { say([NSString stringWithFormat:__VA_ARGS__]); callers(); }

static void (*oldSetFrame)(id, SEL, NSRect, BOOL);
static void newSetFrame(NSWindow *self, SEL cmd, NSRect r, BOOL d) {
    if (!NSEqualRects(r, self.frame)) NOTE(self, @"setFrame:display: %@ -> %@", r2s(self.frame), r2s(r));
    inside++; oldSetFrame(self, cmd, r, d); inside--;
}
static void (*oldSetFrameAnimated)(id, SEL, NSRect, BOOL, BOOL);
static void newSetFrameAnimated(NSWindow *self, SEL cmd, NSRect r, BOOL d, BOOL a) {
    if (!NSEqualRects(r, self.frame)) NOTE(self, @"setFrame:display:animate: %@ -> %@", r2s(self.frame), r2s(r));
    inside++; oldSetFrameAnimated(self, cmd, r, d, a); inside--;
}
static void (*oldCommon)(id, SEL, NSRect, BOOL, BOOL);
static void newCommon(NSWindow *self, SEL cmd, NSRect r, BOOL d, BOOL f) {
    if (!NSEqualRects(r, self.frame)) NOTE(self, @"_setFrameCommon:display:fromServer: %@ -> %@ server %d", r2s(self.frame), r2s(r), f);
    inside++; oldCommon(self, cmd, r, d, f); inside--;
}
static void (*oldOrigin)(id, SEL, NSPoint);
static void newOrigin(NSWindow *self, SEL cmd, NSPoint p) {
    NOTE(self, @"setFrameOrigin: %@ -> (%g %g)", r2s(self.frame), p.x, p.y);
    inside++; oldOrigin(self, cmd, p); inside--;
}
static void (*oldContent)(id, SEL, NSSize);
static void newContent(NSWindow *self, SEL cmd, NSSize s) {
    NOTE(self, @"setContentSize: %@ -> (%g %g)", r2s(self.frame), s.width, s.height);
    inside++; oldContent(self, cmd, s); inside--;
}
static void (*oldZoom)(id, SEL, id);
static void newZoom(NSWindow *self, SEL cmd, id sender) { NOTE(self, @"zoom: at %@", r2s(self.frame)); oldZoom(self, cmd, sender); }
static void (*oldStyle)(id, SEL, NSUInteger);
static void newStyle(NSWindow *self, SEL cmd, NSUInteger mask) {
    if (mask != self.styleMask) NOTE(self, @"setStyleMask: %lx -> %lx at %@", (unsigned long)self.styleMask, (unsigned long)mask, r2s(self.frame));
    oldStyle(self, cmd, mask);
}
static void (*oldToggle)(id, SEL, id);
static void newToggle(NSWindow *self, SEL cmd, id sender) { NOTE(self, @"toggleFullScreen: at %@", r2s(self.frame)); oldToggle(self, cmd, sender); }

static void hook(const char *name, IMP with, void *old) {
    Method m = class_getInstanceMethod(NSWindow.class, sel_registerName(name));
    if (!m) { say([NSString stringWithFormat:@"no %s here", name]); return; }
    *(IMP *)old = method_setImplementation(m, with);
}

__attribute__((constructor)) static void start(void) {
    const char *file = getenv("SPY_OUT");
    if (!file) return;
    out = fopen(file, "a");
    began = CFAbsoluteTimeGetCurrent();
    hook("setFrame:display:", (IMP)newSetFrame, &oldSetFrame);
    hook("setFrame:display:animate:", (IMP)newSetFrameAnimated, &oldSetFrameAnimated);
    hook("_setFrameCommon:display:fromServer:", (IMP)newCommon, &oldCommon);
    hook("setFrameOrigin:", (IMP)newOrigin, &oldOrigin);
    hook("setContentSize:", (IMP)newContent, &oldContent);
    hook("zoom:", (IMP)newZoom, &oldZoom);
    hook("setStyleMask:", (IMP)newStyle, &oldStyle);
    hook("toggleFullScreen:", (IMP)newToggle, &oldToggle);
    for (NSNotificationName name in @[NSWindowWillEnterFullScreenNotification, NSWindowDidEnterFullScreenNotification,
                                      NSWindowWillExitFullScreenNotification, NSWindowDidExitFullScreenNotification])
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) {
            if (ours(n.object)) kept(n.object, name);
        }];
    say(@"watching");
}
