#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <math.h>
#import <stdatomic.h>
#import "fishhook.h"

#define RB_CAPACITY (48000 * 12)
static float *rbL, *rbR;
static atomic_uint_fast64_t rbWrite, rbRead;
static _Atomic(float) micGain = 1.0f;
typedef OSStatus (*RaveAudioUnitRenderFn)(AudioUnit, AudioUnitRenderActionFlags *, const AudioTimeStamp *, UInt32, UInt32, AudioBufferList *);
static RaveAudioUnitRenderFn originalRender;

static void rbInit(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        rbL = calloc(RB_CAPACITY, sizeof(float));
        rbR = calloc(RB_CAPACITY, sizeof(float));
    });
}
static void rbPush(const float *l, const float *r, UInt32 n) {
    if (!rbL || !rbR) return;
    uint64_t w = atomic_load(&rbWrite), rd = atomic_load(&rbRead);
    if (w - rd > RB_CAPACITY - n) atomic_store(&rbRead, w + n - RB_CAPACITY);
    for (UInt32 i=0; i<n; i++) {
        uint64_t p=(w+i)%RB_CAPACITY; rbL[p]=l[i]; rbR[p]=r ? r[i] : l[i];
    }
    atomic_store(&rbWrite, w+n);
}
static float rbPop(uint64_t p, int ch) {
    uint64_t w=atomic_load(&rbWrite);
    if (p>=w) return 0;
    return ch ? rbR[p%RB_CAPACITY] : rbL[p%RB_CAPACITY];
}
static OSStatus hookedRender(AudioUnit unit, AudioUnitRenderActionFlags *flags,
    const AudioTimeStamp *ts, UInt32 bus, UInt32 frames, AudioBufferList *io) {
    OSStatus s=originalRender(unit,flags,ts,bus,frames,io);
    if (s!=noErr || !io || !io->mNumberBuffers) return s;
    AudioStreamBasicDescription f={0}; UInt32 z=sizeof(f);
    if (AudioUnitGetProperty(unit,kAudioUnitProperty_StreamFormat,kAudioUnitScope_Output,bus,&f,&z)!=noErr) return s;
    float g=atomic_load(&micGain); if (g<1.0f) g=1.0f; if (g>4.0f) g=4.0f;
    BOOL isFloat=(f.mFormatFlags & kAudioFormatFlagIsFloat) && f.mBitsPerChannel==32;
    BOOL is16=(f.mFormatFlags & kAudioFormatFlagIsSignedInteger) && f.mBitsPerChannel==16;
    if (!isFloat && !is16) return s;
    uint64_t rd=atomic_load(&rbRead);\n    uint64_t available=atomic_load(&rbWrite);\n    if (rd>available) rd=available;
    for (UInt32 b=0;b<io->mNumberBuffers;b++) {
        AudioBuffer *ab=&io->mBuffers[b];
        UInt32 channels=ab->mNumberChannels ?: 1;
        UInt32 count=MIN(frames,ab->mDataByteSize/(isFloat?sizeof(float):sizeof(int16_t))/channels);
        for (UInt32 i=0;i<count;i++) for (UInt32 c=0;c<channels;c++) {
            uint64_t p=rd+i;
            float music=rbPop(p,c>0);
            if (isFloat) {
                float *v=(float *)ab->mData+i*channels+c;
                float x=(*v)*g + music;
                *v=tanhf(x);
            } else {
                int16_t *v=(int16_t *)ab->mData+i*channels+c;
                float x=((float)*v/32768.0f)*g+music;
                if(x>1)x=1;if(x< -1)x=-1;
                *v=(int16_t)(x*32767.0f);
            }
        }
    }
    uint64_t consumed=atomic_load(&rbWrite);\n    atomic_store(&rbRead,MIN(rd+frames,consumed));
    return s;
}

@interface RaveBridge : NSObject <UIDocumentPickerDelegate>
@property(nonatomic,strong) AVAudioEngine *engine;
@property(nonatomic,strong) AVAudioPlayerNode *player;
@property(nonatomic,strong) AVAudioFile *file;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) UIButton *toggle;
@property(nonatomic,strong) UILabel *status;
@end
@implementation RaveBridge
+ (instancetype)shared { static RaveBridge *x; static dispatch_once_t o; dispatch_once(&o,^{x=[RaveBridge new];}); return x; }
- (void)install {
    rbInit();
    self.engine=[AVAudioEngine new]; self.player=[AVAudioPlayerNode new];
    [self.engine attachNode:self.player];
    [self.engine connect:self.player to:self.engine.mainMixerNode format:nil];
    __weak typeof(self) weak=self;
    [self.player installTapOnBus:0 bufferSize:1024 format:nil block:^(AVAudioPCMBuffer *b, AVAudioTime *t) {
        AVAudioFrameCount n=b.frameLength;
        if (!b.floatChannelData || !n) return;
        rbPush(b.floatChannelData[0], b.format.channelCount>1?b.floatChannelData[1]:NULL,n);
    }];
    NSError *e=nil; [self.engine startAndReturnError:&e];
    dispatch_async(dispatch_get_main_queue(),^{\n        [[NSNotificationCenter defaultCenter] addObserver:weak selector:@selector(addControl) name:UIApplicationDidBecomeActiveNotification object:nil];\n        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [weak addControl]; });\n    });
}
- (UIViewController *)topController {
    UIWindow *w=nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) if(s.activationState==UISceneActivationStateForegroundActive && [s isKindOfClass:UIWindowScene.class]) {
        for(UIWindow *q in ((UIWindowScene *)s).windows) if(q.isKeyWindow){w=q;break;}
    }
    UIViewController *v=w.rootViewController;
    while(v.presentedViewController) v=v.presentedViewController;
    return v;
}
- (void)addControl {
    UIViewController *vc=[self topController]; if(!vc.view.window || self.toggle) return;
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
    b.frame=CGRectMake(vc.view.bounds.size.width-66,vc.view.safeAreaInsets.top+90,54,54);
    b.autoresizingMask=UIViewAutoresizingFlexibleLeftMargin;
    b.backgroundColor=[UIColor colorWithRed:.12 green:.14 blue:.20 alpha:.94];
    b.layer.cornerRadius=27; [b setTitle:@"♫" forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [b addTarget:self action:@selector(showPanel) forControlEvents:UIControlEventTouchUpInside];
    [vc.view addSubview:b]; self.toggle=b;
}
- (void)showPanel {
    if(self.panel){[self.panel removeFromSuperview];self.panel=nil;return;}
    UIViewController *vc=[self topController]; if(!vc)return;
    UIView *p=[[UIView alloc]initWithFrame:CGRectMake(18,vc.view.bounds.size.height-230,vc.view.bounds.size.width-36,190)];
    p.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleTopMargin;
    p.backgroundColor=[UIColor colorWithWhite:.08 alpha:.96];p.layer.cornerRadius=16;
    UIButton *(^button)(NSString *,CGRect,SEL)=^UIButton *(NSString *t,CGRect f,SEL a){UIButton *x=[UIButton buttonWithType:UIButtonTypeSystem];x.frame=f;[x setTitle:t forState:UIControlStateNormal];[x setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];[x addTarget:self action:a forControlEvents:UIControlEventTouchUpInside];[p addSubview:x];return x;};
    button(@"اختيار ملف صوتي",CGRectMake(12,10,p.bounds.size.width-24,42),@selector(chooseFile));
    button(@"تشغيل / إيقاف",CGRectMake(12,55,p.bounds.size.width-24,42),@selector(playPause));
    UILabel *l=[[UILabel alloc]initWithFrame:CGRectMake(16,104,p.bounds.size.width-32,22)];l.text=@"تقوية الميكروفون";l.textColor=UIColor.whiteColor;[p addSubview:l];
    UISlider *sl=[[UISlider alloc]initWithFrame:CGRectMake(12,130,p.bounds.size.width-24,35)];sl.minimumValue=1;sl.maximumValue=4;sl.value=atomic_load(&micGain);[sl addTarget:self action:@selector(gainChanged:) forControlEvents:UIControlEventValueChanged];[p addSubview:sl];
    self.status=[[UILabel alloc]initWithFrame:CGRectMake(12,163,p.bounds.size.width-24,20)];self.status.text=@"اختر ملفًا ثم شغّله";self.status.font=[UIFont systemFontOfSize:11];self.status.textColor=UIColor.lightGrayColor;[p addSubview:self.status];
    [vc.view addSubview:p];self.panel=p;
}
- (void)chooseFile {
    UIDocumentPickerViewController *d=[[UIDocumentPickerViewController alloc]initForOpeningContentTypes:@[[UTType typeWithIdentifier:@"public.audio"]] asCopy:YES];
    d.delegate=self;[[self topController]presentViewController:d animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *u=urls.firstObject;if(!u)return;NSError *e=nil;
    self.file=[[AVAudioFile alloc]initForReading:u error:&e];
    if(e){self.status.text=@"تعذر فتح الملف";return;}
    [self.player stop];[self.player scheduleFile:self.file atTime:nil completionHandler:nil];
    self.status.text=@"تم تحميل الملف";
}
- (void)playPause {
    if(self.player.isPlaying){[self.player stop];self.status.text=@"متوقف";return;}
    if(!self.file){self.status.text=@"اختر ملفًا أولًا";return;}
    [self.player play];self.status.text=@"يعمل — الصوت مدمج مع الميكروفون";
}
- (void)gainChanged:(UISlider *)s { atomic_store(&micGain,s.value); }
@end

__attribute__((constructor))
static void rave_bridge_init(void) {
    struct rebinding r={"AudioUnitRender",(void *)hookedRender,(void **)&originalRender};
    rebind_symbols(&r,1);
    dispatch_async(dispatch_get_main_queue(),^{ [[RaveBridge shared] install]; });
}
