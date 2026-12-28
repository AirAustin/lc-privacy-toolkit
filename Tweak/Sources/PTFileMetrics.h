#pragma once
#include <stdint.h>

// Zachowaj różnicę między limitem dla konkretnego rodzaju zapisu
// a zwykłym wolnym miejscem, także gdy system rezerwuje część miejsca.
static inline uint64_t pt_usage_capacity(uint64_t total, uint64_t available,
                                         uint64_t nativeFree, uint64_t nativeUsage) {
    if (available > total) available = total;
    if (nativeUsage >= nativeFree) {
        uint64_t extra = nativeUsage - nativeFree;
        return extra > total - available ? total : available + extra;
    }
    uint64_t reserved = nativeFree - nativeUsage;
    return reserved > available ? 0 : available - reserved;
}

// Zerowe daty oznaczają brak metadanych. Nie przesuwaj ich ani dat w przyszłość.
static inline int64_t pt_shift_file_time(int64_t value, int64_t reference, int64_t target, int64_t now) {
    if (value <= 0 || reference <= 0 || target <= 0 || target > now) return value;
    int64_t delta = target - reference;
    if (delta > 0 && value > now - delta) return now;
    int64_t shifted = value + delta;
    return shifted < 0 ? 0 : (shifted > now ? now : shifted);
}
