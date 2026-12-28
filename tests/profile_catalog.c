#undef NDEBUG
#include "PTProfileCatalog.h"
#include "PTFileMetrics.h"
#include "PTScreenLayout.h"
#include <assert.h>
#include <stdio.h>

static uint32_t state = 0x19a6cafe;
static uint32_t sample(uint32_t limit) {
    assert(limit > 0);
    state ^= state << 13;
    state ^= state >> 17;
    state ^= state << 5;
    return state % limit;
}

int main(void) {
    assert(pt_usage_capacity(512000000000ULL,395200000000ULL,108953600000ULL,122465999318ULL) == 408712399318ULL);
    assert(pt_usage_capacity(100,50,45,10) == 15);
    assert(pt_usage_capacity(100,50,90,10) == 0);
    assert(pt_usage_capacity(100,95,10,90) == 100);
    assert(pt_usage_capacity(100,120,0,UINT64_MAX) == 100);
    assert(pt_shift_file_time(0,200,100,300) == 0);
    assert(pt_shift_file_time(200,200,100,300) == 100);
    assert(pt_shift_file_time(205,200,100,300) == 105);
    assert(pt_shift_file_time(295,200,210,300) == 300);
    assert(pt_shift_file_time(123,0,100,300) == 123);
    unsigned seenSIM[PT_COUNT(ptSIMs)] = {0};
    assert(PT_COUNT(ptNetworks) == 4 && PT_COUNT(ptSIMs) == 20);
    assert(!pt_sim_by_key(NULL) && !pt_legacy_sim("Unknown", "260") && !pt_legacy_sim("Play", "6"));
    assert(pt_legacy_sim("lajt mobile", "01") == pt_sim_by_key("lajt-plus"));
    assert(pt_legacy_sim("lajt mobile", "03") == pt_sim_by_key("lajt-orange"));
    assert(pt_legacy_sim("Fonia", "03") == pt_sim_by_key("fonia-orange"));
    assert(pt_legacy_sim("Fonia", "01") == pt_sim_by_key("fonia-plus"));
    assert(pt_legacy_sim(NULL, "06") == pt_sim_by_key("play"));
    assert(pt_legacy_sim(NULL, "15") == pt_sim_by_key("a2mobile"));
    assert(pt_legacy_sim(NULL, "09") == pt_sim_by_key("lyca"));
    for (unsigned j = 0; j < 100000; ++j) {
        const PTSIM *sim = pt_random_sim(sample);
        assert(sim >= ptSIMs && sim < ptSIMs + PT_COUNT(ptSIMs));
        assert(pt_sim_by_key(sim->key) == sim && pt_legacy_sim(sim->brand, sim->homeMNC) == sim);
        assert(sim->host < PT_COUNT(ptNetworks));
        const PTNetwork *network = &ptNetworks[sim->host];
        assert(strlen(sim->homeMNC) == 2 && strlen(network->mnc) == 2);
        if (!strcmp(sim->key, "lyca") || !strcmp(sim->key, "a2mobile")) {
            assert(sim->host == PTPlus && !strcmp(network->mnc, "01"));
        } else {
            assert(!strcmp(sim->homeMNC, network->mnc));
        }
        ++seenSIM[sim - ptSIMs];
    }
    for (unsigned k = 0; k < PT_COUNT(ptSIMs); ++k) {
        assert(seenSIM[k]);
        printf("%s 260-%s / %s: %u\n", ptSIMs[k].brand, ptSIMs[k].homeMNC,
               ptNetworks[ptSIMs[k].host].name, seenSIM[k]);
    }
    assert(PT_COUNT(ptDevices) == 31 && PT_COUNT(ptSystems) == 24);
    for (unsigned j = 1; j < PT_COUNT(ptSystems); ++j) {
        assert(ptSystems[j-1].release < ptSystems[j].release);
        assert(strcmp(ptSystems[j-1].version, ptSystems[j].version));
        assert(strcmp(ptSystems[j-1].build, ptSystems[j].build));
    }
    const int64_t now = ptSystems[PT_COUNT(ptSystems)-1].release + 86400 * 100;
    unsigned pairs = 0;
    for (unsigned i = 0; i < PT_COUNT(ptDevices); ++i) {
        const PTDevice *d = &ptDevices[i];
        assert(pt_device_for_machine(d->machine) == d);
        assert(d->presetSystem >= d->firstSystem && (unsigned)d->presetSystem < PT_COUNT(ptSystems));
        for (unsigned j = 0; j < i; ++j) {
            assert(strcmp(d->key, ptDevices[j].key));
            assert(strcmp(d->board, ptDevices[j].board));
        }
        assert(d->supports5G == (strcmp(d->target,"T8030") != 0));
        PTSize logical = {d->pointsW, d->pointsH};
        PTSize scene = {440, 956};
        PTPoint offset;
        if (d->pointsW < 440 || d->pointsH < 956) {
            assert(pt_center_in_scene(scene, logical, logical, &offset));
            assert(offset.x * 2 + d->pointsW == scene.width && offset.y * 2 + d->pointsH == scene.height);
            PTSize wide = {956, 440}, rotated = {d->pointsH, d->pointsW};
            assert(pt_center_in_scene(wide, logical, rotated, &offset));
            assert(offset.x * 2 + d->pointsH == wide.width && offset.y * 2 + d->pointsW == wide.height);
        }
        assert(!pt_center_in_scene(scene, logical, scene, &offset));
        assert(!pt_center_in_scene((PTSize){320,560}, logical, logical, &offset));
        assert(!pt_center_in_scene(scene, logical, (PTSize){220,44}, &offset));
        assert(d->cores == 6 && (d->hz == 60 || d->hz == 120));
        if (!strcmp(d->machine, "iPhone14,4") || !strcmp(d->machine, "iPhone13,1")) {
            assert(d->pointsW == 375 && d->pointsH == 812 && d->width == 1080 && d->height == 2340);
        } else {
            assert(d->pointsW * d->scale == d->width && d->pointsH * d->scale == d->height);
        }
        assert(d->biometry == ((!strcmp(d->machine, "iPhone14,6") || !strcmp(d->machine, "iPhone12,8")) ? 1 : 2));
        int64_t first = ptSystems[d->firstSystem].release + 7200;
        assert(!pt_generate_profile(d, first - 1, sample).system);
        PTProfile edge = pt_generate_profile(d, first, sample);
        assert(edge.uptime == 7200 && edge.fileTime == first - 7200);
        unsigned seen[PT_COUNT(ptSystems)][4] = {0};
        for (int j = 0; j < 20000; j++) {
            PTProfile p = pt_generate_profile(d, now, sample);
            assert(p.device == d && p.system >= ptSystems + d->firstSystem);
            assert(p.system < ptSystems + PT_COUNT(ptSystems));
            if (!strcmp(d->target, "T8150")) assert(p.system >= &ptSystems[PT2601]);
            if (!strcmp(d->machine, "iPhone18,5")) assert(p.system >= &ptSystems[PT2642]);
            if (!strcmp(d->machine, "iPhone17,5")) assert(p.system >= &ptSystems[PT1841]);
            if (!strcmp(d->target, "T8140")) assert(p.system >= &ptSystems[PT1801]);
            assert(p.uptime >= 7200 && p.uptime <= 9 * 86400);
            assert(p.system->release <= p.fileTime && p.fileTime <= now - p.uptime);
            assert(p.freeBytes && p.freeBytes + 18000000000ULL <= p.total);
            assert(!(p.total % 4096) && !(p.freeBytes % 4096));
            assert(p.batteryPercent >= 10 && p.batteryPercent <= 100);
            assert(p.batteryState >= 1 && p.batteryState <= 3);
            assert((p.batteryState == 3) == (p.batteryPercent == 100));
            assert(p.thermal <= 1 && p.volumeSteps <= 16 && p.brightness <= 100);
            unsigned k = 0;
            while (k < 4 && p.total != d->capacitiesGB[k] * 1000000000ULL) ++k;
            assert(k < 4 && d->capacitiesGB[k]);
            ++seen[p.system - ptSystems][k];
        }
        for (unsigned v = d->firstSystem; v < PT_COUNT(ptSystems); ++v) {
            for (unsigned k = 0; k < 4 && d->capacitiesGB[k]; ++k) {
                assert(seen[v][k]);
                ++pairs;
            }
        }
    }
    assert(pairs == 1882);
    printf("OK: %u profiles, %u device/system/capacity combinations\n",
           (unsigned)PT_COUNT(ptDevices) * 20000, pairs);
    return 0;
}
