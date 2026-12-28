#pragma once
#include <stdint.h>
#include <string.h>

#define PT_COUNT(a) (sizeof(a) / sizeof((a)[0]))

typedef struct {
    const char *version, *build, *darwin;
    int64_t release;
} PTSystem;

// Chronologicznie. firstSystem wskazuje pierwsze zgodne wydanie z tej listy.
enum {
    PT1641, PT1651, PT1661, PT1672, PT1712, PT1721,
    PT1731, PT1741, PT1751, PT1761, PT1801, PT1811,
    PT182, PT1832, PT1841, PT185, PT1862, PT2601,
    PT261, PT2621, PT263, PT2642, PT265, PT2662,
};
static const PTSystem ptSystems[] = {
    {"16.4.1", "20E252", "22.4.0", 1680825600},
    {"16.5.1", "20F75", "22.5.0", 1687305600},
    {"16.6.1", "20G81", "22.6.0", 1694044800},
    {"16.7.2", "20H115", "22.6.0", 1698192000},
    {"17.1.2", "21B101", "23.1.0", 1701302400},
    {"17.2.1", "21C66", "23.2.0", 1702944000},
    {"17.3.1", "21D61", "23.3.0", 1707350400},
    {"17.4.1", "21E236", "23.4.0", 1710979200},
    {"17.5.1", "21F90", "23.5.0", 1716163200},
    {"17.6.1", "21G93", "23.6.0", 1722988800},
    {"18.0.1", "22A3370", "24.0.0", 1727913600},
    {"18.1.1", "22B91", "24.1.0", 1731974400},
    {"18.2", "22C152", "24.2.0", 1733875200},
    {"18.3.2", "22D82", "24.3.0", 1741651200},
    {"18.4.1", "22E252", "24.4.0", 1744761600},
    {"18.5", "22F76", "24.5.0", 1747008000},
    {"18.6.2", "22G100", "24.6.0", 1755648000},
    {"26.0.1", "23A355", "25.0.0", 1759104000},
    {"26.1", "23B85", "25.1.0", 1762128000},
    {"26.2.1", "23C71", "25.2.0", 1769385600},
    {"26.3", "23D127", "25.3.0", 1770768000},
    {"26.4.2", "23E261", "25.4.0", 1776816000},
    {"26.5", "23F77", "25.5.0", 1778457600},
    {"26.6.2", "23G90", "25.6.0", 1788825600},
};

typedef struct {
    const char *key, *title, *machine, *board, *chip, *target;
    int ramGiB, cores, width, height, scale, pointsW, pointsH, hz, biometry;
    int supports5G, firstSystem, presetSystem;
    unsigned capacitiesGB[4]; // pierwsza pojemność jest domyślną dla presetu
} PTDevice;

// Oba mini wyświetlają bufor 1125 × 2436 na panelu 1080 × 2340.
// Pamięć masowa w GB dziesiętnych. Ostatnie zero oznacza brak wariantu.
static const PTDevice ptDevices[] = {
    {"iphone17", "iPhone 17", "iPhone18,3", "V57AP", "A19", "T8150",
     8, 6, 1206, 2622, 3, 402, 874, 120, 2, 1, PT2601, PT263, {256,512}},
    {"iphone17pro", "iPhone 17 Pro", "iPhone18,1", "V53AP", "A19 Pro", "T8150",
     12, 6, 1206, 2622, 3, 402, 874, 120, 2, 1, PT2601, PT2642, {256,512,1000}},
    {"iphone17promax", "iPhone 17 Pro Max", "iPhone18,2", "V54AP", "A19 Pro", "T8150",
     12, 6, 1320, 2868, 3, 440, 956, 120, 2, 1, PT2601, PT2642, {256,512,1000,2000}},
    {"iphoneair", "iPhone Air", "iPhone18,4", "D23AP", "A19 Pro", "T8150",
     12, 6, 1260, 2736, 3, 420, 912, 120, 2, 1, PT2601, PT2621, {256,512,1000}},
    {"iphone17e", "iPhone 17e", "iPhone18,5", "V159AP", "A19", "T8150",
     8, 6, 1170, 2532, 3, 390, 844, 60, 2, 1, PT2642, PT265, {256,512}},
    {"iphone16", "iPhone 16", "iPhone17,3", "D47AP", "A18", "T8140",
     8, 6, 1179, 2556, 3, 393, 852, 60, 2, 1, PT1801, PT1841, {128,256,512}},
    {"iphone16plus", "iPhone 16 Plus", "iPhone17,4", "D48AP", "A18", "T8140",
     8, 6, 1290, 2796, 3, 430, 932, 60, 2, 1, PT1801, PT185, {128,256,512}},
    {"iphone16pro", "iPhone 16 Pro", "iPhone17,1", "D93AP", "A18 Pro", "T8140",
     8, 6, 1206, 2622, 3, 402, 874, 120, 2, 1, PT1801, PT182, {256,128,512,1000}},
    {"iphone16promax", "iPhone 16 Pro Max", "iPhone17,2", "D94AP", "A18 Pro", "T8140",
     8, 6, 1320, 2868, 3, 440, 956, 120, 2, 1, PT1801, PT1862, {256,512,1000}},
    {"iphone16e", "iPhone 16e", "iPhone17,5", "V59AP", "A18", "T8140",
     8, 6, 1170, 2532, 3, 390, 844, 60, 2, 1, PT1841, PT185, {128,256,512}},
    {"iphone15", "iPhone 15", "iPhone15,4", "D37AP", "A16", "T8120",
     6, 6, 1179, 2556, 3, 393, 852, 60, 2, 1, PT1712, PT1761, {128,256,512}},
    {"iphone15plus", "iPhone 15 Plus", "iPhone15,5", "D38AP", "A16", "T8120",
     6, 6, 1290, 2796, 3, 430, 932, 60, 2, 1, PT1712, PT1761, {128,256,512}},
    {"iphone15pro", "iPhone 15 Pro", "iPhone16,1", "D83AP", "A17 Pro", "T8130",
     8, 6, 1179, 2556, 3, 393, 852, 120, 2, 1, PT1712, PT182, {128,256,512,1000}},
    {"iphone15promax", "iPhone 15 Pro Max", "iPhone16,2", "D84AP", "A17 Pro", "T8130",
     8, 6, 1290, 2796, 3, 430, 932, 120, 2, 1, PT1712, PT185, {256,512,1000}},
    {"iphone14", "iPhone 14", "iPhone14,7", "D27AP", "A15", "T8110",
     6, 6, 1170, 2532, 3, 390, 844, 60, 2, 1, PT1641, PT1741, {128,256,512}},
    {"iphone14plus", "iPhone 14 Plus", "iPhone14,8", "D28AP", "A15", "T8110",
     6, 6, 1284, 2778, 3, 428, 926, 60, 2, 1, PT1641, PT1751, {128,256,512}},
    {"iphone14pro", "iPhone 14 Pro", "iPhone15,2", "D73AP", "A16", "T8120",
     6, 6, 1179, 2556, 3, 393, 852, 120, 2, 1, PT1641, PT1751, {128,256,512,1000}},
    {"iphone14promax", "iPhone 14 Pro Max", "iPhone15,3", "D74AP", "A16", "T8120",
     6, 6, 1290, 2796, 3, 430, 932, 120, 2, 1, PT1641, PT1751, {512,128,256,1000}},
    {"iphone13mini", "iPhone 13 mini", "iPhone14,4", "D16AP", "A15", "T8110",
     4, 6, 1080, 2340, 3, 375, 812, 60, 2, 1, PT1641, PT1672, {128,256,512}},
    {"iphone13", "iPhone 13", "iPhone14,5", "D17AP", "A15", "T8110",
     4, 6, 1170, 2532, 3, 390, 844, 60, 2, 1, PT1641, PT1761, {128,256,512}},
    {"iphone13pro", "iPhone 13 Pro", "iPhone14,2", "D63AP", "A15", "T8110",
     6, 6, 1170, 2532, 3, 390, 844, 120, 2, 1, PT1641, PT1761, {128,256,512,1000}},
    {"iphone13promax", "iPhone 13 Pro Max", "iPhone14,3", "D64AP", "A15", "T8110",
     6, 6, 1284, 2778, 3, 428, 926, 120, 2, 1, PT1641, PT1761, {128,256,512,1000}},
    {"iphone12mini", "iPhone 12 mini", "iPhone13,1", "D52gAP", "A14", "T8101",
     4, 6, 1080, 2340, 3, 375, 812, 60, 2, 1, PT1641, PT1661, {64,128,256}},
    {"iphone12", "iPhone 12", "iPhone13,2", "D53gAP", "A14", "T8101",
     4, 6, 1170, 2532, 3, 390, 844, 60, 2, 1, PT1641, PT1731, {64,128,256}},
    {"iphone12pro", "iPhone 12 Pro", "iPhone13,3", "D53pAP", "A14", "T8101",
     6, 6, 1170, 2532, 3, 390, 844, 60, 2, 1, PT1641, PT1741, {128,256,512}},
    {"iphone12promax", "iPhone 12 Pro Max", "iPhone13,4", "D54pAP", "A14", "T8101",
     6, 6, 1284, 2778, 3, 428, 926, 60, 2, 1, PT1641, PT1751, {128,256,512}},
    {"iphone11", "iPhone 11", "iPhone12,1", "N104AP", "A13", "T8030",
     4, 6, 828, 1792, 2, 414, 896, 60, 2, 0, PT1641, PT1661, {64,128,256}},
    {"iphone11pro", "iPhone 11 Pro", "iPhone12,3", "D421AP", "A13", "T8030",
     4, 6, 1125, 2436, 3, 375, 812, 60, 2, 0, PT1641, PT1672, {64,256,512}},
    {"iphone11promax", "iPhone 11 Pro Max", "iPhone12,5", "D431AP", "A13", "T8030",
     4, 6, 1242, 2688, 3, 414, 896, 60, 2, 0, PT1641, PT1741, {64,256,512}},
    {"iphonese3", "iPhone SE (3. gen.)", "iPhone14,6", "D49AP", "A15", "T8110",
     4, 6, 750, 1334, 2, 375, 667, 60, 1, 1, PT1641, PT1741, {64,128,256}},
    {"iphonese2", "iPhone SE (2. gen.)", "iPhone12,8", "D79AP", "A13", "T8030",
     3, 6, 750, 1334, 2, 375, 667, 60, 1, 0, PT1641, PT1661, {64,128,256}},
};

static inline const PTDevice *pt_device_for_machine(const char *machine) {
    for (unsigned i = 0; machine && i < PT_COUNT(ptDevices); ++i)
        if (strcmp(machine, ptDevices[i].machine) == 0) return &ptDevices[i];
    return NULL;
}

typedef struct {
    const PTDevice *device;
    const PTSystem *system;
    uint64_t total, freeBytes;
    int64_t fileTime;
    unsigned uptime, batteryPercent, batteryState, thermal, brightness, volumeSteps;
} PTProfile;

typedef uint32_t (*PTUniform)(uint32_t upperExclusive);

// Operator infrastruktury i dostawca SIM są osobnymi elementami profilu.
// Źródła i ograniczenia poszczególnych wariantów opisuje docs/SIM_PL.md.
typedef enum { PTPlus, PTMobile, PTOrange, PTPlay } PTNetworkID;
typedef struct { const char *name, *mnc; } PTNetwork;
static const PTNetwork ptNetworks[] = {
    [PTPlus] = {"Plus", "01"}, [PTMobile] = {"T-Mobile", "02"},
    [PTOrange] = {"Orange", "03"}, [PTPlay] = {"Play", "06"}
};

typedef struct {
    const char *key, *brand, *homeMNC;
    PTNetworkID host;
    int allow5G;
} PTSIM;

// Kody są tekstem. Pierwsze cztery warianty odpowiadają starszym profilom MNO.
static const PTSIM ptSIMs[] = {
    {"plus",         "Plus",            "01", PTPlus,   1},
    {"tmobile",      "T-Mobile",        "02", PTMobile, 1},
    {"orange",       "Orange",          "03", PTOrange, 1},
    {"play",         "Play",            "06", PTPlay,   1},
    {"a2mobile",     "a2mobile",        "15", PTPlus,   1},
    {"fonia-plus",   "Fonia",           "01", PTPlus,   0},
    {"klucz",        "Klucz Mobile",    "01", PTPlus,   0},
    {"lajt-plus",    "lajt mobile",     "01", PTPlus,   1},
    {"lyca",         "Lyca Mobile",     "09", PTPlus,   0},
    {"otvarta",      "OTVARTA",         "01", PTPlus,   1},
    {"plush",        "Plush",           "01", PTPlus,   1},
    {"heyah",        "Heyah",           "02", PTMobile, 0},
    {"rbm-tmobile",  "Red Bull MOBILE", "02", PTMobile, 0},
    {"fonia-orange", "Fonia",           "03", PTOrange, 0},
    {"lajt-orange",  "lajt mobile",     "03", PTOrange, 1},
    {"nju",          "NJU",             "03", PTOrange, 1},
    {"orange-flex",  "Orange Flex",     "03", PTOrange, 1},
    {"fakt",         "Fakt Mobile",     "06", PTPlay,   0},
    {"vikings",      "Mobile Vikings",  "06", PTPlay,   1},
    {"virgin",       "Virgin Mobile",   "06", PTPlay,   1}
};

static inline const PTSIM *pt_sim_by_key(const char *key) {
    for (unsigned i = 0; key && i < PT_COUNT(ptSIMs); ++i)
        if (!strcmp(ptSIMs[i].key, key)) return &ptSIMs[i];
    return NULL;
}

static inline const PTSIM *pt_legacy_sim(const char *brand, const char *mnc) {
    const PTSIM *first = NULL;
    for (unsigned i = 0; mnc && i < PT_COUNT(ptSIMs); ++i) {
        if (strcmp(ptSIMs[i].homeMNC, mnc)) continue;
        if (brand && !strcmp(ptSIMs[i].brand, brand)) return &ptSIMs[i];
        if (!first) first = &ptSIMs[i];
    }
    return first;
}

static inline const PTSIM *pt_random_sim(PTUniform randomBelow) {
    return &ptSIMs[randomBelow(PT_COUNT(ptSIMs))];
}

static inline PTProfile pt_generate_profile(const PTDevice *device, int64_t now, PTUniform randomBelow) {
    PTProfile p = {0};
    p.device = device;
    unsigned limit = PT_COUNT(ptSystems);
    while (limit && ptSystems[limit-1].release + 7200 > now) --limit;
    if (limit <= (unsigned)device->firstSystem) return p;
    p.system = &ptSystems[device->firstSystem + randomBelow(limit - device->firstSystem)];
    unsigned n = PT_COUNT(device->capacitiesGB);
    while (n && !device->capacitiesGB[n-1]) --n;
    p.total = device->capacitiesGB[randomBelow(n)] * 1000000000ULL;
    uint64_t freeLimit = p.total - 18000000000ULL;
    p.freeBytes = (freeLimit * (10 + randomBelow(81)) / 100 / 4096) * 4096;
    int64_t age = now - p.system->release;
    unsigned maxUptime = age > 9 * 86400 ? 9 * 86400 : (unsigned)age;
    p.uptime = 7200 + randomBelow(maxUptime - 7200 + 1);
    int64_t span = age - p.uptime;
    p.fileTime = p.system->release + randomBelow((uint32_t)(span > 90 * 86400 ? 90 * 86400 : span) + 1);
    p.batteryPercent = 10 + randomBelow(91);
    p.batteryState = p.batteryPercent == 100 ? 3 : (randomBelow(4) == 0 ? 2 : 1);
    p.thermal = randomBelow(8) == 0;
    p.brightness = 15 + randomBelow(76);
    p.volumeSteps = randomBelow(17);
    return p;
}
