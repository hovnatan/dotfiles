// Native macOS Liquid Glass (NSGlassEffectView) backdrop for an hs.webview.
//
// Hammerspoon's hs.webview exposes no vibrancy API, and libwebview.dylib reads
// HSWebViewWindow.contentView directly as the WKWebView, so replacing
// contentView would break evaluateJavaScript and friends. Instead we attach a
// borderless, non-activating, click-through child NSPanel positioned directly
// below the webview window, hosting NSGlassEffectView as its own contentView.
//
// Built by scripts/macos/build_panel_glass.sh into
// ~/.local/share/hammerspoon/site/lib/panel_glass.so (on Hammerspoon's default
// package.cpath).

#import <AppKit/AppKit.h>
#import <LuaSkin/LuaSkin.h>

#define WEBVIEW_MT "hs.webview"
#define BACKDROP_MT "panel_glass.backdrop"

@interface HSGlassBackdropPanel : NSPanel
@end

@implementation HSGlassBackdropPanel
- (BOOL)canBecomeKeyWindow {
  return NO;
}
- (BOOL)canBecomeMainWindow {
  return NO;
}
@end

@interface HSGlassBackdrop : NSObject
@property(weak) NSWindow *parent;
@property(strong) HSGlassBackdropPanel *panel;
@end

@implementation HSGlassBackdrop
- (void)detachAndOrderOut {
  [self.panel.parentWindow removeChildWindow:self.panel];
  [self.panel orderOut:nil];
}
@end

typedef struct {
  void *obj;
} BackdropUD;

static HSGlassBackdrop *checkBackdrop(lua_State *L, int idx) {
  BackdropUD *ud = (BackdropUD *)luaL_checkudata(L, idx, BACKDROP_MT);
  if (ud->obj == NULL) {
    luaL_error(L, "panel_glass: backdrop has been deleted");
  }
  return (__bridge HSGlassBackdrop *)ud->obj;
}

static NSWindow *requireParent(lua_State *L, HSGlassBackdrop *b) {
  NSWindow *parent = b.parent;
  if (parent == nil) {
    luaL_error(L, "panel_glass: parent webview window is gone");
  }
  return parent;
}

static int backdrop_attach(lua_State *L) {
  if (![NSThread isMainThread]) {
    return luaL_error(L, "panel_glass.attach must run on the main thread");
  }

  luaL_checkudata(L, 1, WEBVIEW_MT);
  id maybeWindow = [[LuaSkin sharedWithState:L] toNSObjectAtIndex:1];
  if (![maybeWindow isKindOfClass:[NSWindow class]]) {
    return luaL_error(
        L, "panel_glass.attach: expected hs.webview to be an NSWindow, got %s",
        [[maybeWindow className] UTF8String]);
  }
  NSWindow *parent = (NSWindow *)maybeWindow;

  double cornerRadius = luaL_checknumber(L, 2);
  if (cornerRadius < 0.0) {
    return luaL_error(L, "panel_glass.attach: cornerRadius must be >= 0, got %f", cornerRadius);
  }

  @autoreleasepool {
    NSRect frame = parent.frame;
    HSGlassBackdropPanel *panel = [[HSGlassBackdropPanel alloc]
        initWithContentRect:frame
                  styleMask:(NSWindowStyleMaskBorderless |
                             NSWindowStyleMaskNonactivatingPanel)
                    backing:NSBackingStoreBuffered
                      defer:NO];
    panel.opaque = NO;
    panel.backgroundColor = [NSColor clearColor];
    panel.hasShadow = YES;
    panel.ignoresMouseEvents = YES;
    panel.hidesOnDeactivate = NO;
    panel.releasedWhenClosed = NO;
    panel.animationBehavior = NSWindowAnimationBehaviorNone;
    panel.alphaValue = 0.0;
    panel.level = parent.level;
    panel.collectionBehavior = parent.collectionBehavior;

    NSGlassEffectView *glass = [[NSGlassEffectView alloc]
        initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
    glass.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    glass.cornerRadius = (CGFloat)cornerRadius;
    panel.contentView = glass;

    HSGlassBackdrop *backdrop = [[HSGlassBackdrop alloc] init];
    backdrop.parent = parent;
    backdrop.panel = panel;

    BackdropUD *ud = (BackdropUD *)lua_newuserdata(L, sizeof(BackdropUD));
    ud->obj = (void *)CFBridgingRetain(backdrop);
    luaL_getmetatable(L, BACKDROP_MT);
    lua_setmetatable(L, -2);
    return 1;
  }
}

static int backdrop_syncFrame(lua_State *L) {
  HSGlassBackdrop *b = checkBackdrop(L, 1);
  NSWindow *parent = requireParent(L, b);
  @autoreleasepool {
    [b.panel setFrame:parent.frame display:YES];
  }
  return 0;
}

static int backdrop_show(lua_State *L) {
  HSGlassBackdrop *b = checkBackdrop(L, 1);
  NSWindow *parent = requireParent(L, b);
  @autoreleasepool {
    [b.panel setFrame:parent.frame display:YES];
    if (b.panel.parentWindow == nil) {
      [parent addChildWindow:b.panel ordered:NSWindowBelow];
    } else {
      [b.panel orderWindow:NSWindowBelow relativeTo:parent.windowNumber];
    }
  }
  return 0;
}

static int backdrop_alpha(lua_State *L) {
  HSGlassBackdrop *b = checkBackdrop(L, 1);
  double value = luaL_checknumber(L, 2);
  if (value < 0.0 || value > 1.0) {
    return luaL_error(L, "panel_glass: alpha must be in [0, 1], got %f", value);
  }
  @autoreleasepool {
    b.panel.alphaValue = (CGFloat)value;
  }
  return 0;
}

static int backdrop_hide(lua_State *L) {
  HSGlassBackdrop *b = checkBackdrop(L, 1);
  @autoreleasepool {
    [b detachAndOrderOut];
  }
  return 0;
}

static int backdrop_delete(lua_State *L) {
  BackdropUD *ud = (BackdropUD *)luaL_checkudata(L, 1, BACKDROP_MT);
  if (ud->obj != NULL) {
    @autoreleasepool {
      HSGlassBackdrop *b = (HSGlassBackdrop *)CFBridgingRelease(ud->obj);
      ud->obj = NULL;
      [b detachAndOrderOut];
      [b.panel close];
    }
  }
  return 0;
}

static const luaL_Reg module_funcs[] = {
    {"attach", backdrop_attach},
    {NULL, NULL},
};

static const luaL_Reg backdrop_methods[] = {
    {"syncFrame", backdrop_syncFrame},
    {"show", backdrop_show},
    {"alpha", backdrop_alpha},
    {"hide", backdrop_hide},
    {"delete", backdrop_delete},
    {"__gc", backdrop_delete},
    {NULL, NULL},
};

int luaopen_panel_glass(lua_State *L) {
  luaL_newmetatable(L, BACKDROP_MT);
  lua_pushvalue(L, -1);
  lua_setfield(L, -2, "__index");
  luaL_setfuncs(L, backdrop_methods, 0);
  lua_pop(L, 1);

  luaL_newlib(L, module_funcs);
  return 1;
}
