// A janela da 26.3 em diante: a parte da SDL3 que o Minecraft usa, em cima da tela e dos toques do app.
// Mesmo codigo do app de Android (sdl.c). O que o jogo nao usa fica em sdl_vazio.c.
// O app entrega as funcoes dele por chaos_sdl_start (Natives/janela/ponte.m).
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "janela.h"

#define API __attribute__((visibility("default")))
#define SAY(...) do { printf("[chaortic] " __VA_ARGS__); printf("\n"); fflush(stdout); } while (0)

enum { RELEASE, PRESS, REPEAT };
typedef struct { int hidden; double x, y; } Window;
typedef struct { int type, a, b, c; double x, y; } Event;
#define QUEUE 1024

static ChaosApp app;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static Event queue[QUEUE];
static int head, count, relative;
static Window *window;
static uint64_t started;
static char monitor;

static uint64_t now_ns(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }
static void post(int type, int a, int b, int c, double x, double y) {       // vem da tela do app
    pthread_mutex_lock(&lock);
    int last = (head + count - 1 + QUEUE) % QUEUE;
    if (type == E_POS && count && queue[last].type == E_POS) queue[last].x = x, queue[last].y = y;
    else if (type == E_LOOK && count && queue[last].type == E_LOOK) queue[last].x += x, queue[last].y += y;
    else if (count < QUEUE) queue[(head + count++) % QUEUE] = (Event) {type, a, b, c, x, y};
    pthread_mutex_unlock(&lock);
}
API ChaosEvent chaos_sdl_start(const ChaosApp *a) {
    app = *a;
    started = now_ns();
    return post;
}

typedef struct { uint32_t type, reserved; uint64_t time; uint32_t window; } EvHead;
typedef struct { uint32_t type, reserved; uint64_t time; uint32_t window; int32_t a, b; } EvWindow;
typedef struct {
    uint32_t type, reserved; uint64_t time; uint32_t window, which; int32_t scan; uint32_t key;
    uint16_t mod, raw; uint8_t down, repeat;
} EvKey;
typedef struct { uint32_t type, reserved; uint64_t time; uint32_t window; const char *text; } EvText;
typedef struct { uint32_t type, reserved; uint64_t time; uint32_t window, which, state; float x, y, dx, dy; } EvMove;
typedef struct {
    uint32_t type, reserved; uint64_t time; uint32_t window, which; uint8_t button, down, clicks, pad; float x, y;
} EvButton;
typedef struct {
    uint32_t type, reserved; uint64_t time; uint32_t window, which; float x, y; int32_t dir; float mx, my; int32_t ix, iy;
} EvWheel;
typedef union {
    EvHead head; EvWindow win; EvKey key; EvText text; EvMove move; EvButton button; EvWheel wheel; uint8_t all[128];
} SdlEvent;
typedef struct { uint32_t display, format; int w, h; float density, hz; int num, den; void *own; } SdlMode;
typedef struct { int x, y, w, h; } SdlRect;
typedef struct { uint32_t flags, format; int w, h, pitch; void *pixels; int refs; void *own; } SdlSurface;

#define XRGB 0x16161804u
static SdlEvent out[4];
static int out_at, out_n;
static uint8_t scans[512];
static uint32_t held;                       // botões do mouse apertados
static int typing, full_screen, gl_attr[64];

static uint16_t sdl_mods(void) {
    uint16_t m = 0;
    for (int i = 0; i < 8; i++)             // 224..231: ctrl, shift, alt e windows, esquerda e depois direita
        if (scans[224 + i]) m |= (uint16_t) ((int[]) {0x40, 1, 0x100, 0x400, 0x80, 2, 0x200, 0x800}[i]);
    return m;
}
// Tecla do GLFW (o que o app manda) para o número da SDL
static int scan_of(int k) {
    if (k >= 'A' && k <= 'Z') return 4 + k - 'A';
    if (k >= '1' && k <= '9') return 30 + k - '1';
    if (k >= 290 && k <= 301) return 58 + k - 290;
    if (k >= 340 && k <= 347) return (int[]) {225, 224, 226, 227, 229, 228, 230, 231}[k - 340];
    static const short map[][2] = {{'0', 39}, {257, 40}, {256, 41}, {259, 42}, {258, 43}, {32, 44}, {'-', 45}, {'=', 46},
            {'[', 47}, {']', 48}, {'\\', 49}, {';', 51}, {'\'', 52}, {'`', 53}, {',', 54}, {'.', 55}, {'/', 56},
            {260, 73}, {268, 74}, {266, 75}, {261, 76}, {269, 77}, {267, 78}, {262, 79}, {263, 80}, {264, 81}, {265, 82}};
    for (unsigned i = 0; i < sizeof map / sizeof *map; i++) if (map[i][0] == k) return map[i][1];
    return 0;
}
API uint32_t SDL_GetKeyFromScancode(int s, uint16_t mod, _Bool event) {
    if (s >= 4 && s <= 29) return (uint32_t) ('a' + s - 4);
    if (s >= 30 && s <= 38) return (uint32_t) ('1' + s - 30);
    if (s >= 39 && s <= 56) return (uint32_t) (uint8_t) "0\r\x1b\b\t -=[]\\#;'`,./"[s - 39];
    return s == 76 ? 127 : s > 0 && s < 512 ? 0x40000000u | (uint32_t) s : 0;
}
API int SDL_GetScancodeFromKey(uint32_t key, uint16_t *mod) {
    if (mod) *mod = 0;
    for (int s = 1; s < 232; s++) if (SDL_GetKeyFromScancode(s, 0, 0) == key) return s;
    return 0;
}
API const char *SDL_GetKeyName(uint32_t key) {
    static char name[8];
    if (key > 32 && key < 127) {
        name[0] = (char) (key >= 'a' && key <= 'z' ? key - 32 : key);
        name[1] = 0;
        return name;
    }
    if (key >= 0x4000003A && key <= 0x40000045) {
        snprintf(name, sizeof name, "F%d", (int) (key - 0x40000039));
        return name;
    }
    switch (key) {
        case 13: return "Return";
        case 27: return "Escape";
        case 8: return "Backspace";
        case 9: return "Tab";
        case 32: return "Space";
        case 127: return "Delete";
        case 0x400000E0: return "Left Ctrl";
        case 0x400000E1: return "Left Shift";
        case 0x400000E2: return "Left Alt";
        case 0x400000E4: return "Right Ctrl";
        case 0x400000E5: return "Right Shift";
        case 0x400000E6: return "Right Alt";
        case 0x4000004F: return "Right";
        case 0x40000050: return "Left";
        case 0x40000051: return "Down";
        case 0x40000052: return "Up";
        default: return "";
    }
}
API const uint8_t *SDL_GetKeyboardState(int *n) {
    if (n) *n = 512;
    return scans;
}
API uint16_t SDL_GetModState(void) { return sdl_mods(); }

// ---------- eventos ----------
static SdlEvent *emit(uint32_t type) {
    SdlEvent *e = &out[out_n++];
    memset(e, 0, sizeof *e);
    e->head.type = type;
    e->head.time = now_ns();
    e->head.window = 1;
    return e;
}
static void translate(Window *w, Event e) {
    SdlEvent *o;
    out_at = out_n = 0;
    switch (e.type) {
        case E_KEY: {
            int s = scan_of(e.a);
            if (!s) break;
            scans[s] = e.b != RELEASE;
            o = emit(e.b ? 0x300 : 0x301);
            o->key.scan = s;
            o->key.key = SDL_GetKeyFromScancode(s, 0, 1);
            o->key.mod = (uint16_t) (sdl_mods() | (e.c & 1 ? 1 : 0) | (e.c & 2 ? 0x40 : 0) | (e.c & 4 ? 0x100 : 0));
            o->key.down = e.b != RELEASE;
            o->key.repeat = e.b == REPEAT;
            break;
        }
        case E_CHAR: {
            if (!typing) break;
            static char letters[64][8];     // o texto precisa valer até o jogo ler
            static int turn;
            static unsigned high;           // o iPhone manda emoji em duas metades
            unsigned c = (unsigned) e.a;
            if (c >= 0xD800 && c < 0xDC00) {
                high = c;
                break;
            }
            if (c >= 0xDC00 && c < 0xE000) c = 0x10000 + ((high & 0x3FF) << 10) + (c & 0x3FF);
            char *t = letters[turn++ & 63], *p = t;
            if (c < 0x80) *p++ = (char) c;
            else if (c < 0x800) *p++ = (char) (0xC0 | c >> 6);
            else if (c < 0x10000) *p++ = (char) (0xE0 | c >> 12), *p++ = (char) (0x80 | (c >> 6 & 63));
            else *p++ = (char) (0xF0 | c >> 18), *p++ = (char) (0x80 | (c >> 12 & 63)), *p++ = (char) (0x80 | (c >> 6 & 63));
            if (c >= 0x80) *p++ = (char) (0x80 | (c & 63));
            *p = 0;
            emit(0x303)->text.text = t;
            break;
        }
        case E_MOUSE: {
            int b = e.a == 0 ? 1 : e.a == 1 ? 3 : e.a == 2 ? 2 : e.a + 1;
            held = e.b ? held | 1u << (b - 1) : held & ~(1u << (b - 1));
            o = emit(e.b ? 0x401 : 0x402);
            o->button.button = (uint8_t) b;
            o->button.down = e.b != 0;
            o->button.clicks = 1;
            o->button.x = (float) w->x;
            o->button.y = (float) w->y;
            break;
        }
        case E_POS: case E_LOOK: {
            if ((relative != 0) != (e.type == E_LOOK)) break;
            double dx = e.type == E_LOOK ? e.x : e.x - w->x, dy = e.type == E_LOOK ? e.y : e.y - w->y;
            if (e.type == E_POS) w->x = e.x, w->y = e.y;
            o = emit(0x400);
            o->move.state = held;
            o->move.x = (float) w->x;
            o->move.y = (float) w->y;
            o->move.dx = (float) dx;
            o->move.dy = (float) dy;
            break;
        }
        case E_SCROLL:
            o = emit(0x403);
            o->wheel.y = (float) e.y;
            o->wheel.iy = (int) e.y;
            o->wheel.mx = (float) w->x;
            o->wheel.my = (float) w->y;
            break;
        case E_SIZE:
            for (uint32_t t = 0x206; t <= 0x207; t++) {     // tamanho da janela e tamanho em pixels
                o = emit(t);
                o->win.a = e.a;
                o->win.b = e.b;
            }
            break;
        case E_FOCUS:
            emit(e.a ? 0x20E : 0x20F);
            break;
    }
}
API _Bool SDL_PollEvent(SdlEvent *to) {
    while (window) {
        if (out_at < out_n) {
            if (to) *to = out[out_at++];
            return 1;
        }
        pthread_mutex_lock(&lock);
        int some = count > 0;
        Event e = queue[head];
        if (some) {
            head = (head + 1) % QUEUE;
            count--;
        }
        pthread_mutex_unlock(&lock);
        if (!some) return 0;
        translate(window, e);
    }
    return 0;
}
API void SDL_PumpEvents(void) {}
API void SDL_FlushEvents(uint32_t min, uint32_t max) {      // o jogo joga fora os toques feitos enquanto abria
    if (min > 0x300 || max < 0x403) return;
    pthread_mutex_lock(&lock);
    int n = count, keep = 0;
    for (int i = 0; i < n; i++) {
        Event e = queue[(head + i) % QUEUE];
        if (e.type >= E_SIZE) queue[(head + keep++) % QUEUE] = e;
    }
    count = keep;
    pthread_mutex_unlock(&lock);
}
API Window *SDL_GetWindowFromEvent(const SdlEvent *e) { return e->head.type >= 0x200 && e->head.type < 0x500 ? window : NULL; }

// ---------- começo ----------
API _Bool SDL_Init(uint32_t f) { return app.init(1) != 0; }
API _Bool SDL_SetHint(const char *a, const char *b) { return 1; }
API _Bool SDL_SetAppMetadataProperty(const char *a, const char *b) { return 1; }
API const char *SDL_GetError(void) { return "nao existe no iPhone"; }
API const char *SDL_GetPlatform(void) { return "iOS"; }
API const char *SDL_GetCurrentVideoDriver(void) { return "uikit"; }
API int SDL_GetVersion(void) { return 3004000; }
API uint64_t SDL_GetTicksNS(void) { return now_ns() - started; }
API uint64_t SDL_GetTicks(void) { return SDL_GetTicksNS() / 1000000; }
API void SDL_free(void *p) { free(p); }
API _Bool SDL_ShowSimpleMessageBox(uint32_t f, const char *title, const char *text, Window *w) {
    SAY("aviso do jogo: %s: %s", title ? title : "", text ? text : "");
    return 1;
}
API _Bool SDL_ShowMessageBox(const void *data, int *button) {
    const struct { uint32_t flags; void *window; const char *title, *text; } *d = data;
    if (button) *button = -1;
    return SDL_ShowSimpleMessageBox(d->flags, d->title, d->text, NULL);
}

// ---------- monitor ----------
static SdlMode *sdl_mode(void) {
    static SdlMode m;
    int hz = app.hz, w, h;
    app.size(&w, &h);
    m = (SdlMode) {.display = 1, .format = XRGB, .w = w, .h = h, .density = 1, .hz = (float) hz, .num = hz, .den = 1};
    return &m;
}
API uint32_t *SDL_GetDisplays(int *n) {
    uint32_t *a = calloc(2, sizeof *a);
    a[0] = 1;
    if (n) *n = 1;
    return a;
}
API uint32_t SDL_GetPrimaryDisplay(void) { return 1; }
API uint32_t SDL_GetDisplayForWindow(Window *w) { return 1; }
API const char *SDL_GetDisplayName(uint32_t d) { return "iPhone"; }
API _Bool SDL_GetDisplayBounds(uint32_t d, SdlRect *r) {
    *r = (SdlRect) {0};
    app.size(&r->w, &r->h);
    return 1;
}
API _Bool SDL_GetDisplayUsableBounds(uint32_t d, SdlRect *r) { return SDL_GetDisplayBounds(d, r); }
API float SDL_GetDisplayContentScale(uint32_t d) { return 1; }
API SdlMode **SDL_GetFullscreenDisplayModes(uint32_t d, int *n) {
    SdlMode **a = calloc(2, sizeof *a);
    a[0] = sdl_mode();
    if (n) *n = 1;
    return a;
}
API _Bool SDL_GetClosestFullscreenDisplayMode(uint32_t d, int w, int h, float hz, _Bool dense, SdlMode *to) {
    *to = *sdl_mode();
    return 1;
}
API const SdlMode *SDL_GetDesktopDisplayMode(uint32_t d) { return sdl_mode(); }
API const SdlMode *SDL_GetCurrentDisplayMode(uint32_t d) { return sdl_mode(); }
API const void *SDL_GetPixelFormatDetails(uint32_t f) {
    static struct { uint32_t format; uint8_t bits, bytes, pad[2]; uint32_t mask[4]; uint8_t n[4], shift[4]; } p =
            {XRGB, 32, 4, {0}, {0xFF0000, 0xFF00, 0xFF, 0}, {8, 8, 8, 0}, {16, 8, 0, 0}};
    return &p;
}

// ---------- janela ----------
// No SDL o contexto do OpenGL é separado da janela: a 26.3 cria um numa janela escondida e depois
// desenha com ele em outra. A tela do aparelho é uma só e fica com a janela que aparece.
API Window *SDL_CreateWindow(const char *title, int w, int h, uint64_t flags) {
    Window *n = calloc(1, sizeof *n);
    n->hidden = (flags & 8) != 0;
    if (!n->hidden) window = n;
    return n;
}
API _Bool SDL_ShowWindow(Window *w) {
    if (w->hidden) {
        w->hidden = 0;
        window = w;
    }
    return 1;
}
API void SDL_DestroyWindow(Window *w) {
    if (window == w) window = NULL;
    free(w);
}
API uint32_t SDL_GetWindowID(Window *w) { return 1; }
API uint64_t SDL_GetWindowFlags(Window *w) { return 0x2 | 0x20 | 0x200 | 0x400 | (full_screen ? 1 : 0); }
API _Bool SDL_GetWindowPosition(Window *w, int *x, int *y) {
    if (x) *x = 0;
    if (y) *y = 0;
    return 1;
}
API _Bool SDL_GetWindowSize(Window *w, int *x, int *y) {
    int a, b;
    app.size(x ? x : &a, y ? y : &b);
    return 1;
}
API _Bool SDL_GetWindowSizeInPixels(Window *w, int *x, int *y) { return SDL_GetWindowSize(w, x, y); }
API float SDL_GetWindowPixelDensity(Window *w) { return 1; }
API float SDL_GetWindowDisplayScale(Window *w) { return 1; }
API const SdlMode *SDL_GetWindowFullscreenMode(Window *w) { return NULL; }
API _Bool SDL_SetWindowFullscreen(Window *w, _Bool on) {
    full_screen = on;
    return 1;
}
#define YES(name, ...) API _Bool name(__VA_ARGS__) { return 1; }
YES(SDL_SetWindowFullscreenMode, Window *w, const void *m)
YES(SDL_SetWindowTitle, Window *w, const char *s)
YES(SDL_SetWindowIcon, Window *w, void *s)
YES(SDL_SetWindowMinimumSize, Window *w, int x, int y)
YES(SDL_SetWindowMaximumSize, Window *w, int x, int y)
YES(SDL_SetWindowSize, Window *w, int x, int y)
YES(SDL_SetWindowPosition, Window *w, int x, int y)
YES(SDL_SetWindowBordered, Window *w, _Bool on)
YES(SDL_SetWindowMouseGrab, Window *w, _Bool on)
YES(SDL_RestoreWindow, Window *w)
YES(SDL_SyncWindow, Window *w)
YES(SDL_ClearComposition, Window *w)
YES(SDL_SetTextInputArea, Window *w, const void *r, int c)
YES(SDL_AddSurfaceAlternateImage, void *a, void *b)
YES(SDL_SetCursor, void *c)
YES(SDL_ShowCursor, void)
YES(SDL_HideCursor, void)
API _Bool SDL_StartTextInput(Window *w) { return typing = 1; }
API _Bool SDL_StopTextInput(Window *w) {
    typing = 0;
    return 1;
}
API SdlSurface *SDL_CreateSurfaceFrom(int w, int h, uint32_t f, void *pixels, int pitch) {
    SdlSurface *s = calloc(1, sizeof *s);
    *s = (SdlSurface) {.format = f, .w = w, .h = h, .pitch = pitch, .pixels = pixels, .refs = 1};
    return s;
}
API void SDL_DestroySurface(SdlSurface *s) { free(s); }

// ---------- mouse e área de transferência ----------
API void *SDL_CreateSystemCursor(int id) { return &monitor; }
API void *SDL_GetDefaultCursor(void) { return &monitor; }
API _Bool SDL_SetWindowRelativeMouseMode(Window *w, _Bool on) {
    relative = on;
    app.grab(on);
    return 1;
}
API void SDL_WarpMouseInWindow(Window *w, float x, float y) {
    if (!w) return;
    w->x = x;
    w->y = y;
    app.cursor(x, y);
}
API uint32_t SDL_GetMouseState(float *x, float *y) {
    if (x) *x = window ? (float) window->x : 0;
    if (y) *y = window ? (float) window->y : 0;
    return held;
}
API uint32_t SDL_GetGlobalMouseState(float *x, float *y) { return SDL_GetMouseState(x, y); }
API char *SDL_GetClipboardText(void) { return app.paste(); }
API _Bool SDL_SetClipboardText(const char *s) {
    app.copy(s);
    return 1;
}

// ---------- OpenGL ----------
// A tela do iPhone aceita um contexto so: o jogo cria um de teste, apaga e cria outro, e os dois sao o mesmo.
static void *context;
API _Bool SDL_GL_LoadLibrary(const char *path) { return 1; }
API void SDL_GL_UnloadLibrary(void) {}
API void *SDL_GL_GetProcAddress(const char *s) { return app.proc(s); }
API _Bool SDL_GL_SetAttribute(int a, int v) {
    if (a >= 0 && a < 64) gl_attr[a] = v;
    return 1;
}
API _Bool SDL_GL_GetAttribute(int a, int *v) {
    *v = a >= 0 && a < 64 ? gl_attr[a] : 0;
    return 1;
}
API _Bool SDL_GL_MakeCurrent(Window *w, void *c) {
    if (context) app.current(w ? c : NULL);
    return 1;
}
API void *SDL_GL_CreateContext(Window *w) {
    if (!context) context = app.create(NULL);
    if (context) app.current(context);
    return context;
}
API _Bool SDL_GL_DestroyContext(void *c) {
    app.current(NULL);
    return 1;
}
API _Bool SDL_GL_SetSwapInterval(int i) {
    app.interval(i);
    return 1;
}
API _Bool SDL_GL_SwapWindow(Window *w) {
    app.swap();
    return 1;
}
