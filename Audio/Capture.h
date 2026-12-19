#pragma once
#include <CoreAudio/CoreAudio.h>
#include <stdint.h>

typedef struct RimQueue RimQueue;
RimQueue * _Nullable RimQueueCreate(void);
void RimQueueDispose(RimQueue * _Nonnull queue);
uint32_t RimQueueRead(RimQueue * _Nonnull queue, float * _Nonnull out, uint32_t maximum);
uint32_t RimQueueDrops(const RimQueue * _Nonnull queue);
_Pragma("clang assume_nonnull begin")
// Noninterleaved Float32, borrowed for this call only.
void RimQueueWritePCM(RimQueue *q, const AudioBufferList *input, uint32_t frameCount);
OSStatus RimCapture(AudioObjectID device, const AudioTimeStamp *now,
                    const AudioBufferList *input, const AudioTimeStamp *inTime,
                    AudioBufferList *output, const AudioTimeStamp *outTime, void * _Nullable context);
_Pragma("clang assume_nonnull end")
