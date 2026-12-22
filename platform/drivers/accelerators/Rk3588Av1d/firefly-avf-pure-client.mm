// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-avf-pure-client.mm: Zero-Custom-Header, Zero-Firefly-Link Stock Apple AVFoundation Client
//                             Verifies transparent DYLD_INSERT_LIBRARIES hardware encode/decode as UID 501
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <unistd.h>

__attribute__((visibility("default"))) int main(int argc, char **argv) {
  if (argc < 4) return 2;
  @autoreleasepool {
    NSString *hevcInPath = [NSString stringWithUTF8String:argv[1]];
    NSString *av1InPath  = [NSString stringWithUTF8String:argv[2]];
    NSString *hevcOutPath = [NSString stringWithUTF8String:argv[3]];
    [[NSFileManager defaultManager] removeItemAtPath:hevcOutPath error:nil];

    // 1. Read 4K 10-bit HDR10 HEVC .mov via stock AVURLAsset + AVAssetReader
    NSError *err = nil;
    AVURLAsset *hevcAsset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:hevcInPath] options:nil];
    AVAssetTrack *hevcTrack = [[hevcAsset tracksWithMediaType:AVMediaTypeVideo] firstObject];
    if (!hevcTrack) { fprintf(stderr, "pure-client: no video track in %s\n", argv[1]); return 3; }
    AVAssetReader *r1 = [AVAssetReader assetReaderWithAsset:hevcAsset error:&err];
    AVAssetReaderTrackOutput *o1 = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:hevcTrack
        outputSettings:@{ (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange) }];
    [r1 addOutput:o1];
    if (![r1 startReading]) { fprintf(stderr, "pure-client: r1 startReading failed\n"); return 4; }
    unsigned hevcFrames = 0;
    while (CMSampleBufferRef sb = [o1 copyNextSampleBuffer]) {
      CVImageBufferRef ib = CMSampleBufferGetImageBuffer(sb);
      if (!ib || CVPixelBufferGetWidth(ib) != 3840 || CVPixelBufferGetHeight(ib) != 2160 ||
          CVPixelBufferGetPixelFormatType(ib) != kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange) {
        CFRelease(sb); return 5;
      }
      ++hevcFrames;
      CFRelease(sb);
    }
    if (hevcFrames != 4u) { fprintf(stderr, "pure-client: expected 4 hevc frames, got %u\n", hevcFrames); return 6; }

    // 2. Read 4K 10-bit HDR10 AV1 .mp4 via stock AVAssetReader & transcode directly to 4K HEVC .mov via AVAssetWriter
    AVURLAsset *av1Asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:av1InPath] options:nil];
    AVAssetTrack *av1Track = [[av1Asset tracksWithMediaType:AVMediaTypeVideo] firstObject];
    if (!av1Track) { fprintf(stderr, "pure-client: no video track in %s\n", argv[2]); return 7; }
    AVAssetReader *r2 = [AVAssetReader assetReaderWithAsset:av1Asset error:&err];
    AVAssetReaderTrackOutput *o2 = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:av1Track
        outputSettings:@{ (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange) }];
    [r2 addOutput:o2];

    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:[NSURL fileURLWithPath:hevcOutPath]
                                                     fileType:AVFileTypeQuickTimeMovie error:&err];
    NSDictionary *vSettings = @{
      AVVideoCodecKey: AVVideoCodecTypeHEVC,
      AVVideoWidthKey: @3840,
      AVVideoHeightKey: @2160,
    };
    AVAssetWriterInput *wIn = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:vSettings];
    wIn.expectsMediaDataInRealTime = NO;
    AVAssetWriterInputPixelBufferAdaptor *adaptor =
        [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:wIn
                                                                         sourcePixelBufferAttributes:nil];
    [writer addInput:wIn];
    if (![r2 startReading] || ![writer startWriting]) return 8;
    [writer startSessionAtSourceTime:kCMTimeZero];

    unsigned av1Frames = 0;
    while (CMSampleBufferRef sb = [o2 copyNextSampleBuffer]) {
      CVImageBufferRef ib = CMSampleBufferGetImageBuffer(sb);
      if (!ib) { CFRelease(sb); return 9; }
      while (!wIn.readyForMoreMediaData) usleep(1000);
      if (![adaptor appendPixelBuffer:ib withPresentationTime:CMTimeMake((int64_t)av1Frames, 60)]) {
        CFRelease(sb); return 10;
      }
      ++av1Frames;
      CFRelease(sb);
    }
    [wIn markAsFinished];
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(sem); }];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    if (writer.status != AVAssetWriterStatusCompleted || av1Frames != 4u) return 11;
    NSDictionary *fattrs = [[NSFileManager defaultManager] attributesOfItemAtPath:hevcOutPath error:nil];
    unsigned long long fsz = [fattrs fileSize];
    printf("PURE_AVF_CLIENT_OK uid=%u hevc10_dec=%u av1_10_dec=%u hevc_out_bytes=%llu\n",
           (unsigned)geteuid(), hevcFrames, av1Frames, fsz);
    return (fsz > 1024ULL) ? 0 : 12;
  }
}
