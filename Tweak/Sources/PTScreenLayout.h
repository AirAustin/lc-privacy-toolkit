#pragma once

// Obliczenia w punktach sceny. Nie dodawaj przesunięcia do UIScreen.bounds,
// bo aplikacja może użyć tego samego prostokąta również dla widoków podrzędnych.
typedef struct { double width, height; } PTSize;
typedef struct { double x, y; } PTPoint;

static inline PTSize pt_oriented_size(PTSize portrait, PTSize scene) {
    if ((scene.width > scene.height) != (portrait.width > portrait.height))
        return (PTSize){portrait.height, portrait.width};
    return portrait;
}

static inline int pt_matching_size(PTSize a, PTSize b) {
    return __builtin_fabs(a.width - b.width) < 0.5 && __builtin_fabs(a.height - b.height) < 0.5;
}

static inline int pt_center_in_scene(PTSize scene, PTSize profile, PTSize view, PTPoint *offset) {
    if (view.width <= 0 || view.height <= 0 || view.width > scene.width || view.height > scene.height ||
        pt_matching_size(view, scene) || !pt_matching_size(view, pt_oriented_size(profile, scene))) return 0;
    offset->x = (scene.width - view.width) / 2.0;
    offset->y = (scene.height - view.height) / 2.0;
    return 1;
}
