// RaveSoundboard: mixes audio clips into Rave 9.0's outgoing voice (UNTESTED)
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import <os/lock.h>

typedef OSStatus (^RenderBlock)(AudioUnitRenderActionFlags *, const AudioTimeStamp *, NSInteger, UInt32, AudioBufferList *, void *);
typedef OSStatus (^DeliverBlock)(AudioUnitRenderActionFlags *, const AudioTimeStamp *, NSInteger, UInt32, const AudioBufferList *, void *, RenderBlock);

static os_unfair_lock gLock = OS_UNFAIR_LOCK_INIT;
static NSData *gClip;      // mono int16
static NSUInteger gPos;
static double gRate = 48000;
static __weak id gDevice;

static void Mix(AudioBufferList *list, UInt32 frames) {
    if (!list || !frames || !os_unfair_lock_trylock(&gLock)) return;
    if (gClip) {
        const int16_t *src = gClip.bytes;
        NSUInteger total = gClip.length / 2, used = 0;
        for (UInt32 b = 0; b < list->mNumberBuffers; b++) {
            AudioBuffer buf = list->mBuffers[b];
            UInt32 ch = buf.mNumberChannels;
            if (!buf.mData || buf.mDataByteSize < frames * ch * 2) continue;
            int16_t *out = buf.mData;
            for (UInt32 f = 0; f < frames && gPos + f < total; f++)
                for (UInt32 c = 0; c < ch; c++) {
                    int v = out[f * ch + c] + src[gPos + f];
                    out[f * ch + c] = (int16_t)MAX(-32768, MIN(32767, v));
                }
            used = frames;
        }
        gPos = MIN(total, gPos + used);
    }
    os_unfair_lock_unlock(&gLock);
}

static void SetClip(NSData *d) {
    os_unfair_lock_lock(&gLock);
    gClip = d; gPos = 0;
    os_unfair_lock_unlock(&gLock);
}

static NSData *Decode(NSURL *url) {
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:url error:nil];
    if (!file || file.length == 0 || file.length / file.processingFormat.sampleRate > 60) return nil;
    AVAudioPCMBuffer *in = [[AVAudioPCMBuffer alloc] initWithPCMFormat:file.processingFormat frameCapacity:(AVAudioFrameCount)file.length];
    if (![file readIntoBuffer:in error:nil]) return nil;
    AVAudioFormat *fmt = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16 sampleRate:gRate channels:1 interleaved:YES];
    AVAudioConverter *conv = [[AVAudioConverter alloc] initFromFormat:in.format toFormat:fmt];
    AVAudioFrameCount cap = (AVAudioFrameCount)(in.frameLength * gRate / in.format.sampleRate) + 4096;
    AVAudioPCMBuffer *out = [[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt frameCapacity:cap];
    __block BOOL sent = NO;
    [conv convertToBuffer:out error:nil withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount n, AVAudioConverterInputStatus *status) {
        if (sent) { *status = AVAudioConverterInputStatus_EndOfStream; return nil; }
        sent = YES; *status = AVAudioConverterInputStatus_HaveData; return in;
    }];
    return [NSData dataWithBytes:out.int16ChannelData[0] length:out.frameLength * 2];
}

@interface RSBController : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, strong) UIButton *button;
@end

@implementation RSBController
- (NSURL *)folder {
    NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *dir = [docs URLByAppendingPathComponent:@"Soundboard"];
    [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}
- (UIViewController *)top {
    UIViewController *vc = self.button.window.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}
- (void)tap {
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:@"Soundboard" message:nil preferredStyle:UIAlertControllerStyleAlert];
    for (NSURL *url in [NSFileManager.defaultManager contentsOfDirectoryAtURL:self.folder includingPropertiesForKeys:nil options:0 error:nil]) {
        [menu addAction:[UIAlertAction actionWithTitle:url.lastPathComponent style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            id dev = gDevice;
            if (dev) gRate = [[dev valueForKey:@"deviceInputSampleRate"] doubleValue] ?: 48000;
            SetClip(Decode(url));
        }]];
    }
    [menu addAction:[UIAlertAction actionWithTitle:@"+ إضافة صوت" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeAudio] asCopy:YES];
        p.delegate = self;
        [self.top presentViewController:p animated:YES completion:nil];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"إيقاف" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { SetClip(nil); }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"إغلاق" style:UIAlertActionStyleCancel handler:nil]];
    [self.top presentViewController:menu animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    for (NSURL *u in urls)
        [NSFileManager.defaultManager copyItemAtURL:u toURL:[self.folder URLByAppendingPathComponent:u.lastPathComponent] error:nil];
}
- (void)show {
    if (self.button.window) return;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        UIWindow *w = ((UIWindowScene *)s).keyWindow;
        if (!w) continue;
        self.button = [UIButton buttonWithType:UIButtonTypeSystem];
        self.button.frame = CGRectMake(12, 120, 48, 48);
        self.button.layer.cornerRadius = 24;
        self.button.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.7];
        [self.button setTitle:@"🔊" forState:UIControlStateNormal];
        [self.button addTarget:self action:@selector(tap) forControlEvents:UIControlEventTouchUpInside];
        [w addSubview:self.button];
        return;
    }
}
@end

static void HookDelegate(id delegate) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SEL sel = NSSelectorFromString(@"deliverRecordedData");
        Method m = class_getInstanceMethod([delegate class], sel);
        if (!m) return;
        DeliverBlock (*orig)(id, SEL) = (void *)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^DeliverBlock(id me) {
            DeliverBlock real = orig(me, sel);
            return ^OSStatus(AudioUnitRenderActionFlags *fl, const AudioTimeStamp *ts, NSInteger bus, UInt32 n,
                             const AudioBufferList *data, void *ctx, RenderBlock render) {
                if (data) {   // already captured: mix in place
                    Mix((AudioBufferList *)data, n);
                    return real(fl, ts, bus, n, data, ctx, render);
                }
                RenderBlock mixed = render ? ^OSStatus(AudioUnitRenderActionFlags *f2, const AudioTimeStamp *t2, NSInteger b2,
                                                       UInt32 n2, AudioBufferList *buf, void *c2) {
                    OSStatus r = render(f2, t2, b2, n2, buf, c2);
                    if (r == noErr) Mix(buf, n2);
                    return r;
                } : nil;
                return real(fl, ts, bus, n, data, ctx, mixed);
            };
        }));
    });
}

__attribute__((constructor)) static void Init(void) {
    static RSBController *ui;
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        if (!ui) ui = [RSBController new];
        [ui show];
    }];
    Class cls = NSClassFromString(@"Rave.AUAudioUnitRTCAudioDevice");
    SEL sel = NSSelectorFromString(@"initializeWithDelegate:");
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) { NSLog(@"[RSB] audio device not found"); return; }
    BOOL (*orig)(id, SEL, id) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^BOOL(id me, id delegate) {
        gDevice = me;
        HookDelegate(delegate);
        return orig(me, sel, delegate);
    }));
}
