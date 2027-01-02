// O lado do app da janela da 26.3 em diante (sdl.c): liga a tela, os toques e o texto copiado a ela.
#import "SurfaceViewController.h"
#include <dlfcn.h>
#include <objc/runtime.h>
#include "ctxbridges/gl_bridge.h"
#include "janela/janela.h"
#include "utils.h"

int pojavInit(BOOL useStackQueue);
void *pojavCreateContext(void *share);
void pojavMakeCurrent(void *window);
void pojavSwapBuffers(void);
void pojavSwapInterval(int interval);
JNIEXPORT void JNICALL Java_org_lwjgl_glfw_CallbackBridge_nativeSetGrabbing(JNIEnv *env, jclass clazz, jboolean grabbing, jfloat xset, jfloat yset);

ChaosEvent sdlEvent;

static int appInit(signed char queued) { return pojavInit(queued); }
static void appSize(int *w, int *h) {
    *w = windowWidth;
    *h = windowHeight;
}
static void *appProc(const char *name) {
    static void *lib;
    if (!lib) lib = dlopen([NSString stringWithFormat:@"@rpath/%s", getenv("RENDERER")].UTF8String, RTLD_GLOBAL);
    return dlsym(lib ?: RTLD_DEFAULT, name);
}
static void appGrab(_Bool on) { Java_org_lwjgl_glfw_CallbackBridge_nativeSetGrabbing(NULL, NULL, on, 0, 0); }
static void appCursor(double x, double y) {
    cLastX = cursorX = x;
    cLastY = cursorY = y;
}
static char *appPaste(void) { return strdup(UIPasteboard.generalPasteboard.string.UTF8String ?: ""); }
static void appCopy(const char *text) { UIPasteboard.generalPasteboard.string = @(text ?: ""); }

// No Mac o jogo desliga o item "Fechar" do menu da janela. O iPhone nao tem esse menu: aqui ele acha um vazio.
static NSInteger noItems(id self, SEL cmd) { return 0; }
static void addMacMenu(void) {
    if (objc_getClass("NSApplication")) return;
    Class menu = objc_allocateClassPair(NSObject.class, "ChaorticEmptyMenu", 0);
    class_addMethod(menu, NSSelectorFromString(@"numberOfItems"), (IMP)noItems, "q@:");
    objc_registerClassPair(menu);
    static id one;
    one = [menu new];
    Class app = objc_allocateClassPair(NSObject.class, "NSApplication", 0);
    IMP get = imp_implementationWithBlock(^id(id self) { return one; });
    class_addMethod(app, NSSelectorFromString(@"windowsMenu"), get, "@@:");
    objc_registerClassPair(app);
    static id shared;
    shared = [app new];
    class_addMethod(object_getClass(app), NSSelectorFromString(@"sharedApplication"),
        imp_implementationWithBlock(^id(id self) { return shared; }), "@@:");
}

void startSdlWindow(void) {
    void *lib = dlopen("@rpath/libchaossdl.dylib", RTLD_GLOBAL);
    ChaosEvent (*start)(const ChaosApp *) = lib ? dlsym(lib, "chaos_sdl_start") : NULL;
    if (!start) {
        NSLog(@"[SDL] %s", dlerror());
        return;
    }
    // O modo automatico escolhe o desenhista pelo GLFW, que aqui nao existe: a 26.3 em diante so roda no MobileGlues
    if (!strcmp(getenv("RENDERER") ?: "auto", "auto")) setenv("RENDERER", RENDERER_NAME_MOBILEGLUES, 1);
    addMacMenu();
    sdlEvent = start(&(ChaosApp){(int)UIScreen.mainScreen.maximumFramesPerSecond, appInit, appSize, pojavCreateContext,
        pojavMakeCurrent, pojavSwapBuffers, pojavSwapInterval, appProc, appGrab, appCursor, appPaste, appCopy});
}
