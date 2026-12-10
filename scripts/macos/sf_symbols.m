// sf_symbols: SF Symbols for Hammerspoon's web pages, which have no way to a
// system symbol of their own (hs.image resolves no symbol name, and WebKit
// draws none).
//
// Lua API:
//   local sfSymbols = require("sf_symbols")
//   sfSymbols.mask("mic.slash", 17, 28)  -> "data:image/png;base64,..."
//
// The symbol named, at that point size in regular weight, centred in a
// transparent square of that many points, at 2x. Its colour is black: a page
// takes the image as a mask (-webkit-mask-image) over the colour it wants.
// Raises on a name macOS has no symbol for, and on a symbol larger than the
// square.

#import <AppKit/AppKit.h>
#import <lauxlib.h>

static const CGFloat kScale = 2;

static int sf_symbols_mask(lua_State *L) {
  const char *name = luaL_checkstring(L, 1);
  CGFloat pointSize = (CGFloat)luaL_checknumber(L, 2);
  CGFloat box = (CGFloat)luaL_checknumber(L, 3);
  luaL_argcheck(L, pointSize > 0, 2, "point size must be positive");
  luaL_argcheck(L, box > 0, 3, "box must be positive");

  @autoreleasepool {
    NSImage *plain = [NSImage imageWithSystemSymbolName:@(name) accessibilityDescription:nil];
    if (plain == nil) {
      return luaL_error(L, "sf_symbols: macOS has no symbol named %s", name);
    }
    NSImage *symbol = [plain imageWithSymbolConfiguration:[NSImageSymbolConfiguration
                                                              configurationWithPointSize:pointSize
                                                                                  weight:NSFontWeightRegular]];
    NSSize size = symbol.size;
    if (size.width > box || size.height > box) {
      return luaL_error(L, "sf_symbols: %s at %f pt is %f x %f, larger than its %f pt square", name,
                        (double)pointSize, (double)size.width, (double)size.height, (double)box);
    }

    NSInteger pixels = (NSInteger)ceil(box * kScale);
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:pixels
                                                                    pixelsHigh:pixels
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    rep.size = NSMakeSize(box, box);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    [symbol drawInRect:NSMakeRect((box - size.width) / 2, (box - size.height) / 2, size.width, size.height)];
    [NSGraphicsContext restoreGraphicsState];

    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (png == nil) {
      return luaL_error(L, "sf_symbols: could not encode %s as PNG", name);
    }
    NSString *url = [@"data:image/png;base64," stringByAppendingString:[png base64EncodedStringWithOptions:0]];
    lua_pushstring(L, url.UTF8String);
  }
  return 1;
}

static const luaL_Reg sf_symbols_lib[] = {
    {"mask", sf_symbols_mask},
    {NULL, NULL},
};

int luaopen_sf_symbols(lua_State *L) {
  luaL_newlib(L, sf_symbols_lib);
  return 1;
}
