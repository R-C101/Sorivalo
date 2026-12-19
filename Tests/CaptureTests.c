#include "../Audio/Capture.h"
#include <assert.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>

static const uint32_t loops = 50000;
static float samples[512];
static AudioBufferList input, output;
static AudioTimeStamp stamp;
static RimQueue *queue;

static int compare(const void *a,const void *b) {
    uint64_t x = *(const uint64_t*)a, y = *(const uint64_t*)b;
    return (x > y) - (x < y);
}

static void push(void) {
    OSStatus result = RimCapture(1,&stamp,&input,&stamp,&output,&stamp, queue);
    assert(result == noErr);
}
static void *producer(void *unused) {
    for (unsigned n = 0; n < 2000; ++n) {
        for (unsigned j = 0; j < 512; ++j) samples[j] = n*512 + j;
        uint32_t drops;
        do { drops = RimQueueDrops(queue); push(); } while (RimQueueDrops(queue) != drops);
    }
    return NULL;
}

int main(void) {
    queue = RimQueueCreate();
    assert(queue);
    input.mNumberBuffers = 1;
    input.mBuffers[0] = (AudioBuffer){1,sizeof(samples),samples};
    float scratch[16384];
    assert(RimQueueRead(queue,scratch,16384) == 0);
    AudioBufferList *stereo = calloc(1,sizeof(AudioBufferList) + sizeof(AudioBuffer));
    float left[] = {0.5f,-0.5f,0.25f}, right[] = {-0.5f,0.25f,0.75f};
    stereo->mNumberBuffers = 2;
    stereo->mBuffers[0] = (AudioBuffer){1,sizeof(left),left};
    stereo->mBuffers[1] = (AudioBuffer){1,sizeof(right),right};
    RimQueueWritePCM(queue,stereo,4);
    assert(RimQueueRead(queue,scratch,3) == 0);
    RimQueueWritePCM(queue,stereo,3);
    assert(RimQueueRead(queue,scratch,3) == 3);
    assert(scratch[0] == 0 && scratch[1] == -0.125f && scratch[2] == 0.5f);
    free(stereo);
    puts("OK  local stereo downmix and short buffer validation");
    for (unsigned n=0;n<33;n++) push();
    assert(RimQueueDrops(queue) == 1);
    assert(RimQueueRead(queue,scratch,16384) == 16384);
    assert(RimQueueRead(queue,scratch,1) == 0);
    puts("OK  bounded queue under stopped consumer");
    pthread_t thread;
    assert(!pthread_create(&thread,NULL,producer,NULL));
    unsigned seen = 0;
    while(seen < 2000*512) {
        unsigned read = RimQueueRead(queue,scratch,373);
        for (unsigned j=0;j<read;j++) assert(scratch[j] == (float)seen++);
    }
    pthread_join(thread,NULL);
    puts("OK  concurrent producer and consumer preserve order across wraparound");
    mach_timebase_info_data_t tb;
    mach_timebase_info(&tb);
    uint64_t *times = calloc(loops,sizeof(uint64_t));
    for (unsigned i=0;i<loops;++i) {
        uint64_t t = mach_absolute_time();
        push();
        times[i] = mach_absolute_time()-t;
        assert(RimQueueRead(queue,scratch,512) == 512);
        assert(!memcmp(samples,scratch,sizeof(samples)));
    }
    qsort(times,loops,sizeof(uint64_t),compare);
    double factor = (double)tb.numer / tb.denom / 1000;
    printf("OK  50,000 synthetic 512-frame copies, p50 %.3f us, p99 %.3f us\n",
           times[loops/2]*factor,times[loops*99/100]*factor);
    free(times);
    RimQueueDispose(queue);
}
