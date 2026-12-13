#import <AppKit/AppKit.h>

static NSColor *rgb(int r, int g, int b) {
    return [NSColor colorWithSRGBRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:1];
}

static void drawIcon(void) {
    NSBezierPath *base = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(98, 98, 828, 828)
                                                       xRadius:186 yRadius:186];
    [NSGraphicsContext saveGraphicsState];
    NSShadow *shadow = [NSShadow new];
    shadow.shadowColor = [NSColor colorWithWhite:0 alpha:0.28];
    shadow.shadowOffset = NSMakeSize(0, -14);
    shadow.shadowBlurRadius = 24;
    [shadow set];
    [rgb(174, 19, 37) setFill];
    [base fill];
    [NSGraphicsContext restoreGraphicsState];
    NSGradient *gradient = [[NSGradient alloc] initWithStartingColor:rgb(244, 74, 59)
                                                        endingColor:rgb(171, 12, 42)];
    [gradient drawInBezierPath:base angle:-82];

    NSBezierPath *page = [NSBezierPath bezierPath];
    [page moveToPoint:NSMakePoint(310, 222)];
    [page curveToPoint:NSMakePoint(260, 272)
         controlPoint1:NSMakePoint(277, 222) controlPoint2:NSMakePoint(260, 241)];
    [page lineToPoint:NSMakePoint(260, 752)];
    [page curveToPoint:NSMakePoint(310, 802)
         controlPoint1:NSMakePoint(260, 782) controlPoint2:NSMakePoint(281, 802)];
    [page lineToPoint:NSMakePoint(600, 802)];
    [page lineToPoint:NSMakePoint(754, 648)];
    [page lineToPoint:NSMakePoint(754, 272)];
    [page curveToPoint:NSMakePoint(704, 222)
         controlPoint1:NSMakePoint(754, 243) controlPoint2:NSMakePoint(731, 222)];
    [page closePath];
    [NSGraphicsContext saveGraphicsState];
    shadow.shadowColor = [NSColor colorWithWhite:0 alpha:0.18];
    shadow.shadowOffset = NSMakeSize(0, -10);
    shadow.shadowBlurRadius = 21;
    [shadow set];
    [NSColor.whiteColor setFill];
    [page fill];
    [NSGraphicsContext restoreGraphicsState];

    NSBezierPath *flap = [NSBezierPath bezierPath];
    [flap moveToPoint:NSMakePoint(600, 802)];
    [flap lineToPoint:NSMakePoint(600, 679)];
    [flap curveToPoint:NSMakePoint(631, 648)
         controlPoint1:NSMakePoint(600, 658) controlPoint2:NSMakePoint(612, 648)];
    [flap lineToPoint:NSMakePoint(754, 648)];
    [flap closePath];
    [rgb(255, 201, 189) setFill];
    [flap fill];

    NSDictionary *attrs = @{
        NSFontAttributeName: [NSFont systemFontOfSize:166 weight:NSFontWeightBlack],
        NSForegroundColorAttributeName: rgb(196, 21, 40)
    };
    NSSize size = [@"PDF" sizeWithAttributes:attrs];
    [@"PDF" drawAtPoint:NSMakePoint(507 - size.width / 2, 415) withAttributes:attrs];
    [rgb(220, 224, 236) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(338, 344, 236, 28) xRadius:14 yRadius:14] fill];

    NSColor *navy = rgb(25, 39, 62);
    [NSColor.whiteColor setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(558, 144, 328, 328)] fill];
    [navy setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(573, 159, 298, 298)] fill];
    [NSColor.whiteColor setStroke];
    [NSColor.whiteColor setFill];
    for (int i = 0; i < 2; i++) {
        NSBezierPath *arc = [NSBezierPath bezierPath];
        [arc appendBezierPathWithArcWithCenter:NSMakePoint(722, 245) radius:130 - i * 47
                                    startAngle:46 endAngle:134];
        arc.lineWidth = 23;
        arc.lineCapStyle = NSLineCapStyleRound;
        [arc stroke];
    }
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(700, 237, 44, 44)] fill];
    NSBezierPath *bar = [NSBezierPath bezierPath];
    [bar moveToPoint:NSMakePoint(634, 395)];
    [bar lineToPoint:NSMakePoint(810, 220)];
    bar.lineCapStyle = NSLineCapStyleRound;
    [navy setStroke];
    bar.lineWidth = 48;
    [bar stroke];
    [NSColor.whiteColor setStroke];
    bar.lineWidth = 21;
    [bar stroke];
}

static BOOL writeIcon(NSString *folder, int points, int scale) {
    int n = points * scale;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:nil pixelsWide:n pixelsHigh:n bitsPerSample:8
        samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace
        bytesPerRow:0 bitsPerPixel:0];
    NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    if (!ctx) return NO;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = ctx;
    NSAffineTransform *t = [NSAffineTransform transform];
    [t scaleBy:n / 1024.0];
    [t concat];
    drawIcon();
    [NSGraphicsContext restoreGraphicsState];
    NSString *name = [NSString stringWithFormat:@"icon_%dx%d%@.png", points, points, scale == 1 ? @"" : @"@2x"];
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return [png writeToFile:[folder stringByAppendingPathComponent:name] atomically:YES];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 2) {
            fprintf(stderr, "用法：DrawIcon 目标.iconset\n");
            return 2;
        }
        NSString *folder = [NSString stringWithUTF8String:argv[1]];
        const int sizes[] = {16, 32, 128, 256, 512};
        for (size_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++) {
            for (int scale = 1; scale <= 2; scale++) {
                if (!writeIcon(folder, sizes[i], scale)) {
                    fprintf(stderr, "无法生成图标 %d@%dx\n", sizes[i], scale);
                    return 1;
                }
            }
        }
    }
    return 0;
}
