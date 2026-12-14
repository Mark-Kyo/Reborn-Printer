#import <AppKit/AppKit.h>

// Only documented NSGlassEffectView properties. Keep the material separate
// from the hit targets, so the system and the custom controls never both scale.
@protocol RBGlass <NSObject>
@property CGFloat cornerRadius;
@property (strong) NSView *contentView;
@end

NSView *RBGlassSurface(CGFloat radius) {
    if (@available(macOS 26.0, *)) {
        Class type = NSClassFromString(@"NSGlassEffectView");
        if ([type isSubclassOfClass:NSView.class] &&
            [type instancesRespondToSelector:@selector(setCornerRadius:)] &&
            [type instancesRespondToSelector:@selector(setContentView:)]) {
            NSView<RBGlass> *glass = [[type alloc] initWithFrame:NSZeroRect];
            glass.cornerRadius = radius;
            glass.contentView = [[NSView alloc] initWithFrame:NSZeroRect];
            return glass;
        }
    }
    return nil;
}
