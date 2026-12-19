#include "Capture.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

// A single producer (HAL) and single consumer (analyzer). Never wait for the
// visualizer, even if it has fallen behind. No Swift, dispatch or logging on HAL.
enum { capacity = 16384, mask = capacity - 1 };
_Static_assert(ATOMIC_INT_LOCK_FREE == 2, "Capture requires lock-free 32-bit atomics");
struct RimQueue {
    _Atomic(uint32_t) write;
    _Atomic(uint32_t) read;
    _Atomic(uint32_t) drops;
    float samples[capacity];
};

RimQueue *RimQueueCreate(void) {
    RimQueue *q = calloc(1, sizeof(RimQueue));
    if (q) {
        atomic_init(&q->read, 0);
        atomic_init(&q->write, 0);
        atomic_init(&q->drops, 0);
        // Dirty the backing pages before starting the device.
        for (unsigned i = 0; i < capacity; i += 512) ((volatile float *)q->samples)[i] = 0;
    }
    return q;
}
void RimQueueDispose(RimQueue *q) { free(q); }
uint32_t RimQueueDrops(const RimQueue *q) { return atomic_load_explicit(&q->drops, memory_order_relaxed); }

OSStatus RimCapture(AudioObjectID device, const AudioTimeStamp *now,
                    const AudioBufferList *input, const AudioTimeStamp *inTime,
                    AudioBufferList *output, const AudioTimeStamp *outTime, void *context) {
    if (!input || !input->mNumberBuffers || !context) return noErr;
    const AudioBuffer *b = &input->mBuffers[0];
    if (!b->mData || !b->mDataByteSize || b->mNumberChannels != 1) return noErr;
    RimQueueWritePCM(context, input, b->mDataByteSize / sizeof(float));
    return noErr;
}

void RimQueueWritePCM(RimQueue *q, const AudioBufferList *input, uint32_t n) {
    if (!n || !input->mNumberBuffers) return;
    const AudioBuffer *left = &input->mBuffers[0];
    const AudioBuffer *right = input->mNumberBuffers > 1 ? &input->mBuffers[1] : NULL;
    if (left->mNumberChannels != 1 || !left->mData || n > left->mDataByteSize / sizeof(float)) return;
    if (right && (right->mNumberChannels != 1 || !right->mData || n > right->mDataByteSize / sizeof(float))) return;
    const uint32_t w = atomic_load_explicit(&q->write, memory_order_relaxed);
    const uint32_t r = atomic_load_explicit(&q->read, memory_order_acquire);
    if (n > capacity - (w - r)) {
        atomic_fetch_add_explicit(&q->drops, 1, memory_order_relaxed);
        return;
    }
    const float *a = left->mData;
    if (right) {
        const float *b = right->mData;
        for (uint32_t i = 0; i < n; i++) q->samples[(w+i)&mask] = 0.5f * (a[i] + b[i]);
    } else {
        const uint32_t start = w & mask;
        const uint32_t first = n < capacity - start ? n : capacity - start;
        memcpy(q->samples + start, a, first * sizeof(float));
        if (first < n) memcpy(q->samples, a + first, (n - first) * sizeof(float));
    }
    atomic_store_explicit(&q->write, w + n, memory_order_release);
}

uint32_t RimQueueRead(RimQueue *q, float *out, uint32_t maximum) {
    const uint32_t r = atomic_load_explicit(&q->read, memory_order_relaxed);
    const uint32_t w = atomic_load_explicit(&q->write, memory_order_acquire);
    const uint32_t n = w-r < maximum ? w-r : maximum;
    if (!n) return 0;
    const uint32_t start = r & mask;
    const uint32_t first = n < capacity - start ? n : capacity - start;
    memcpy(out, q->samples + start, first * sizeof(float));
    if (first < n) memcpy(out + first, q->samples, (n - first) * sizeof(float));
    atomic_store_explicit(&q->read, r+n, memory_order_release);
    return n;
}
