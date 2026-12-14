// Draws the 1024x1024 Crispline icon.
// Build and run: clang -fobjc-arc -framework Cocoa scripts/render_icon.m -o /tmp/render_icon && /tmp/render_icon icon.png
// Then: scripts/make_icns.sh icon.png
#import <Cocoa/Cocoa.h>

static NSColor *C(CGFloat r, CGFloat g, CGFloat b, CGFloat a) { return [NSColor colorWithSRGBRed:r/255.0 green:g/255.0 blue:b/255.0 alpha:a]; }

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        const CGFloat S = 1024;
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:S pixelsHigh:S
            bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];

        // Rounded-square background
        NSBezierPath *body = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(100, 100, 824, 824) xRadius:185 yRadius:185];
        NSShadow *sh = [[NSShadow alloc] init];
        sh.shadowColor = [NSColor colorWithWhite:0 alpha:0.35]; sh.shadowBlurRadius = 28; sh.shadowOffset = NSMakeSize(0, -12);
        [NSGraphicsContext saveGraphicsState]; [sh set]; [C(27,34,51,1) setFill]; [body fill]; [NSGraphicsContext restoreGraphicsState];
        [[[NSGradient alloc] initWithStartingColor:C(24,30,46,1) endingColor:C(38,58,92,1)] drawInBezierPath:body angle:-45];
        [C(255,255,255,0.10) setStroke]; body.lineWidth = 3; [body stroke];
        [NSGraphicsContext saveGraphicsState];
        [body addClip];

        // Stand
        NSBezierPath *neck = [NSBezierPath bezierPath];
        [neck moveToPoint:NSMakePoint(462, 330)]; [neck lineToPoint:NSMakePoint(562, 330)];
        [neck lineToPoint:NSMakePoint(580, 240)]; [neck lineToPoint:NSMakePoint(444, 240)]; [neck closePath];
        [C(170,185,210,1) setFill]; [neck fill];
        [C(200,212,232,1) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(370, 218, 284, 34) xRadius:17 yRadius:17] fill];

        // Display frame
        NSRect frame = NSMakeRect(176, 320, 672, 450);
        [[NSBezierPath bezierPathWithRoundedRect:frame xRadius:36 yRadius:36] setLineWidth:0];
        [C(225,232,245,1) setFill]; [[NSBezierPath bezierPathWithRoundedRect:frame xRadius:36 yRadius:36] fill];
        NSRect screen = NSInsetRect(frame, 22, 22);
        NSBezierPath *scr = [NSBezierPath bezierPathWithRoundedRect:screen xRadius:18 yRadius:18];
        [[[NSGradient alloc] initWithColors:@[C(18,40,90,1), C(40,110,200,1), C(64,190,255,1)]] drawInBezierPath:scr angle:35];

        // Left half: blurry pixel grid (regular resolution). Right half: sharp text (HiDPI)
        [NSGraphicsContext saveGraphicsState];
        [scr addClip];
        CGFloat mid = NSMidX(screen);
        CGFloat cw = (mid - screen.origin.x) / 6, chh = screen.size.height / 7;
        for (int i = 0; i < 6; i++) for (int j = 0; j < 7; j++) {
            if ((i + j) % 2) continue;
            [C(255,255,255,0.07) setFill];
            [NSBezierPath fillRect:NSMakeRect(screen.origin.x + i * cw, screen.origin.y + j * chh, cw, chh)];
        }
        [C(255,255,255,0.85) setStroke];
        NSBezierPath *div = [NSBezierPath bezierPath]; div.lineWidth = 4;
        CGFloat dash[] = {18, 12}; [div setLineDash:dash count:2 phase:0];
        [div moveToPoint:NSMakePoint(mid, NSMinY(screen))]; [div lineToPoint:NSMakePoint(mid, NSMaxY(screen))]; [div stroke];
        [NSGraphicsContext restoreGraphicsState];

        NSDictionary *blurAttr = @{NSFontAttributeName: [NSFont systemFontOfSize:250 weight:NSFontWeightBold], NSForegroundColorAttributeName: C(255,255,255,0.45)};
        NSShadow *blur = [[NSShadow alloc] init]; blur.shadowColor = C(255,255,255,0.9); blur.shadowBlurRadius = 16;
        [NSGraphicsContext saveGraphicsState]; [blur set];
        [@"A" drawAtPoint:NSMakePoint(mid - 220, NSMinY(screen) + 60) withAttributes:blurAttr];
        [NSGraphicsContext restoreGraphicsState];
        NSShadow *glow = [[NSShadow alloc] init]; glow.shadowColor = C(120,220,255,0.9); glow.shadowBlurRadius = 30;
        [NSGraphicsContext saveGraphicsState]; [glow set];
        [@"A" drawAtPoint:NSMakePoint(mid + 30, NSMinY(screen) + 60)
            withAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:250 weight:NSFontWeightBold], NSForegroundColorAttributeName: NSColor.whiteColor}];
        [NSGraphicsContext restoreGraphicsState];

        // "2×" badge
        NSRect badge = NSMakeRect(660, 640, 200, 120);
        [NSGraphicsContext saveGraphicsState]; [sh set];
        [C(255,196,64,1) setFill]; [[NSBezierPath bezierPathWithRoundedRect:badge xRadius:60 yRadius:60] fill];
        [NSGraphicsContext restoreGraphicsState];
        NSDictionary *bAttr = @{NSFontAttributeName: [NSFont systemFontOfSize:86 weight:NSFontWeightHeavy], NSForegroundColorAttributeName: C(30,36,56,1)};
        NSSize bs = [@"2×" sizeWithAttributes:bAttr];
        [@"2×" drawAtPoint:NSMakePoint(NSMidX(badge) - bs.width / 2, NSMidY(badge) - bs.height / 2) withAttributes:bAttr];

        [NSGraphicsContext restoreGraphicsState];
        [NSGraphicsContext restoreGraphicsState];
        [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[NSString stringWithUTF8String:argv[1]] atomically:YES];
    }
    return 0;
}
