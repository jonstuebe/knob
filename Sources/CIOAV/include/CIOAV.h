#pragma once

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>

// Private IOKit API on Apple Silicon. Each external display port has a
// DCPAVServiceProxy in the IORegistry. An IOAVService made from it can read and
// write I2C over that port's DisplayPort AUX channel, which carries DDC/CI.
// These are the same calls MonitorControl, m1ddc and BetterDisplay use.

CF_ASSUME_NONNULL_BEGIN

typedef CFTypeRef IOAVServiceRef;

extern IOAVServiceRef _Nullable IOAVServiceCreateWithService(CFAllocatorRef _Nullable allocator,
                                                             io_service_t service) CF_RETURNS_RETAINED;

extern IOReturn IOAVServiceReadI2C(IOAVServiceRef service,
                                   uint32_t chipAddress,
                                   uint32_t offset,
                                   void *outputBuffer,
                                   uint32_t outputBufferSize);

extern IOReturn IOAVServiceWriteI2C(IOAVServiceRef service,
                                    uint32_t chipAddress,
                                    uint32_t dataAddress,
                                    const void *inputBuffer,
                                    uint32_t inputBufferSize);

CF_ASSUME_NONNULL_END
