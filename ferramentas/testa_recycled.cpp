// clang++ -std=c++17 -I Natives/external/MobileGlues/MobileGlues-cpp/gl ferramentas/testa_recycled.cpp
#include "recycled.h"
#include <cstdio>
#include <cstdlib>
#define E(a, b) if ((a) != mg_recycled_t::b) { printf("FALHOU linha %d\n", __LINE__); exit(1); }
int main() {
    mg_recycled_t r;
    E(r.write(1, 0, 1000), FRESH); E(r.write(1, 1024, 500), FRESH); E(r.write(2, 0, 64), FRESH);
    r.fence(); // quadro novo, o mesmo bloco volta
    E(r.write(1, 0, 300), RENEW); E(r.write(1, 512, 2000), FRESH);
    r.fence(); // desta vez o segundo pedaco chega antes do primeiro
    E(r.write(1, 512, 100), WAIT); E(r.write(1, 0, 300), FRESH);
    E(r.write(1, 0, 300), WAIT); // mesmo quadro: pode haver dado dele, nunca jogar fora
    r.forget(1); E(r.write(1, 0, 300), FRESH); E(r.write(2, 64, 64), FRESH);
    for (int f = 0; f < 1000; f++) { r.fence(); if (f) { E(r.write(3, 0, 48), RENEW); } else { E(r.write(3, 0, 48), FRESH); } for (int i = 256; i < 524288; i += 256) E(r.write(3, i, 48), FRESH); }
    puts("recycled ok");
}
