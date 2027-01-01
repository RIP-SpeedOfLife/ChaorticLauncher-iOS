// Combinado entre o app (ponte.m) e a janela SDL do jogo (sdl.c)
#pragma once

enum { E_KEY, E_CHAR, E_MOUSE, E_POS, E_LOOK, E_SCROLL, E_SIZE, E_FOCUS };
typedef void (*ChaosEvent)(int type, int a, int b, int c, double x, double y);

typedef struct {
    int hz;
    int (*init)(signed char queued);
    void (*size)(int *w, int *h);
    void *(*create)(void *share);
    void (*current)(void *context);
    void (*swap)(void);
    void (*interval)(int i);
    void *(*proc)(const char *name);
    void (*grab)(_Bool on);
    void (*cursor)(double x, double y);
    char *(*paste)(void);               // quem recebe libera
    void (*copy)(const char *text);
} ChaosApp;

extern ChaosEvent sdlEvent;             // NULL quando o jogo usa o GLFW (ate a 26.2)
void startSdlWindow(void);
