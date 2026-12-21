// Feed rendered RGBA frames directly to the system H.264 encoder. Each call
// has its own pool because the host is an Odin render loop.
#import <AVFoundation/AVFoundation.h>
#import <CoreVideo/CoreVideo.h>
#import <dispatch/dispatch.h>
#include <stdio.h>

@interface OzoneVideo : NSObject
@property(nonatomic, strong) AVAssetWriter *writer;
@property(nonatomic, strong) AVAssetWriterInput *input;
@property(nonatomic, strong) AVAssetWriterInputPixelBufferAdaptor *pixels;
@end
@implementation OzoneVideo
@end

static int fail(char *message, NSError *error, const char *reason) {
    snprintf(message, 512, "%s: %s", reason, error.localizedDescription.UTF8String ?: "MP4 export failed");
    return 0;
}

void *oz_video_open(const char *path, int width, int height, char *message) {
    @autoreleasepool {
        OzoneVideo *video = [OzoneVideo new];
        NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:path]];
        NSError *error = nil;
        video.writer = [[AVAssetWriter alloc] initWithURL:url fileType:AVFileTypeMPEG4 error:&error];
        if (!video.writer) {
            fail(message, error, "Cannot create video");
            return NULL;
        }
        NSDictionary *settings = @{
            AVVideoCodecKey: AVVideoCodecTypeH264,
            AVVideoWidthKey: @(width), AVVideoHeightKey: @(height),
            AVVideoCompressionPropertiesKey: @{ AVVideoAverageBitRateKey: @12000000 }
        };
        video.input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:settings];
        NSDictionary *attrs = @{
            (__bridge NSString *)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (__bridge NSString *)kCVPixelBufferWidthKey: @(width),
            (__bridge NSString *)kCVPixelBufferHeightKey: @(height)
        };
        video.pixels = [AVAssetWriterInputPixelBufferAdaptor
            assetWriterInputPixelBufferAdaptorWithAssetWriterInput:video.input sourcePixelBufferAttributes:attrs];
        if (![video.writer canAddInput:video.input]) {
            fail(message, video.writer.error, "H.264 unavailable");
            return NULL;
        }
        [video.writer addInput:video.input];
        video.writer.shouldOptimizeForNetworkUse = YES;
        if (![video.writer startWriting]) {
            fail(message, video.writer.error, "Cannot start encoder");
            return NULL;
        }
        [video.writer startSessionAtSourceTime:kCMTimeZero];
        return (__bridge_retained void *)video;
    }
}

int oz_video_append(void *handle, const uint8_t *rgba, int frame, char *message) {
    @autoreleasepool {
        OzoneVideo *video = (__bridge OzoneVideo *)handle;
        for (int i = 0; !video.input.readyForMoreMediaData; ++i) {
            if (i >= 5000 || video.writer.status != AVAssetWriterStatusWriting)
                return fail(message, video.writer.error, "Encoder stalled");
            [NSThread sleepForTimeInterval:0.002];
        }
        CVPixelBufferPoolRef pool = video.pixels.pixelBufferPool;
        CVPixelBufferRef buffer = NULL;
        if (!pool || CVPixelBufferPoolCreatePixelBuffer(NULL, pool, &buffer) != kCVReturnSuccess)
            return fail(message, video.writer.error, "Cannot allocate video frame");
        if (CVPixelBufferLockBaseAddress(buffer, 0) != kCVReturnSuccess) {
            CVPixelBufferRelease(buffer);
            return fail(message, video.writer.error, "Cannot access video frame");
        }
        uint8_t *base = CVPixelBufferGetBaseAddress(buffer);
        size_t stride = CVPixelBufferGetBytesPerRow(buffer);
        size_t width = CVPixelBufferGetWidth(buffer);
        for (size_t y = 0; y < CVPixelBufferGetHeight(buffer); ++y) {
            uint8_t *dst = base + y * stride;
            for (size_t x = 0; x < width; ++x, dst += 4, rgba += 4) {
                dst[0] = rgba[2]; dst[1] = rgba[1]; dst[2] = rgba[0]; dst[3] = 255;
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, 0);
        BOOL ok = [video.pixels appendPixelBuffer:buffer withPresentationTime:CMTimeMake(frame, 24)];
        CVPixelBufferRelease(buffer);
        return ok ? 1 : fail(message, video.writer.error, "Cannot encode frame");
    }
}

// Always consumes the retained handle, including on cancellation.
int oz_video_close(void *handle, int frames, char *message) {
    @autoreleasepool {
        OzoneVideo *video = (__bridge_transfer OzoneVideo *)handle;
        if (frames == 0) {
            if (video.writer.status == AVAssetWriterStatusWriting) [video.writer cancelWriting];
            return 0;
        }
        [video.input markAsFinished];
        [video.writer endSessionAtSourceTime:CMTimeMake(frames, 24)];
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        [video.writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
        if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC))) {
            [video.writer cancelWriting];
            return fail(message, video.writer.error, "Encoder timed out");
        }
        return video.writer.status == AVAssetWriterStatusCompleted ? 1
            : fail(message, video.writer.error, "Cannot finalize MP4");
    }
}
