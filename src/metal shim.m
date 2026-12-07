#import <objc/runtime.h>
#import <Metal/Metal.h>
#import <mach-o/dyld.h>
#import <Foundation/Foundation.h>

// Pride dots fix

@implementation AGXComputeEncoderShim

+ (void)load {
    Class cls = NSClassFromString(@"AGXA10FamilyComputeContext");
    SEL sel = @selector(dispatchThreads:threadsPerThreadgroup:);

    Method m = class_getInstanceMethod(cls, sel);
    if (!m) {
        NSLog(@"[shim] AGXA10FamilyComputeContext has no dispatchThreads: — check class name for this iOS version");
        return;
    }

    IMP newImp = imp_implementationWithBlock(^(id self, MTLSize threads, MTLSize tpt) {
        MTLSize groups = MTLSizeMake(
            (threads.width  + tpt.width  - 1) / tpt.width,
            (threads.height + tpt.height - 1) / tpt.height,
            (threads.depth  + tpt.depth  - 1) / tpt.depth);
        // call the *other* real method on self, not the one we're replacing
        [(id<MTLComputeCommandEncoder>)self dispatchThreadgroups:groups threadsPerThreadgroup:tpt];
    });

    method_setImplementation(m, newImp);
}

@end