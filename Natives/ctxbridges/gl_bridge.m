#import <Foundation/Foundation.h>
#import "SurfaceViewController.h"

#import <Metal/Metal.h>
#include <objc/runtime.h>

#include <dlfcn.h>
#include "bridge_tbl.h"
#include "environ.h"
#include "gl_bridge.h"
#include "utils.h"

static EGLDisplay g_EglDisplay;
static egl_library handle;

void dlsym_EGL() {
    // o MobileGlues precisa saber da troca de contexto: a janela passa por ele, e ele chama o ANGLE
    const char *renderer = getenv("RENDERER");
    void* dl_handle = dlopen(renderer && !strcmp(renderer, RENDERER_NAME_MOBILEGLUES) ?
        "@rpath/" RENDERER_NAME_MOBILEGLUES : "@rpath/libtinygl4angle.dylib", RTLD_GLOBAL);
    NSCAssert(dl_handle, @(dlerror()));
    handle.eglBindAPI = dlsym(dl_handle, "eglBindAPI");
    handle.eglChooseConfig = dlsym(dl_handle, "eglChooseConfig");
    handle.eglCreateContext = dlsym(dl_handle, "eglCreateContext");
    handle.eglCreateWindowSurface = dlsym(dl_handle, "eglCreateWindowSurface");
    handle.eglDestroyContext = dlsym(dl_handle, "eglDestroyContext");
    handle.eglDestroySurface = dlsym(dl_handle, "eglDestroySurface");
    handle.eglGetConfigAttrib = dlsym(dl_handle, "eglGetConfigAttrib");
    handle.eglGetCurrentContext = dlsym(dl_handle, "eglGetCurrentContext");
    handle.eglGetDisplay = dlsym(dl_handle, "eglGetDisplay");
    handle.eglGetError = dlsym(dl_handle, "eglGetError");
    handle.eglGetPlatformDisplay = dlsym(dl_handle, "eglGetPlatformDisplay");
    handle.eglInitialize = dlsym(dl_handle, "eglInitialize");
    handle.eglMakeCurrent = dlsym(dl_handle, "eglMakeCurrent");
    handle.eglSwapBuffers = dlsym(dl_handle, "eglSwapBuffers");
    handle.eglReleaseThread = dlsym(dl_handle, "eglReleaseThread");
    handle.eglSwapInterval = dlsym(dl_handle, "eglSwapInterval");
    handle.eglTerminate = dlsym(dl_handle, "eglTerminate");
    handle.eglGetCurrentSurface = dlsym(dl_handle, "eglGetCurrentSurface");
}

// So no simulador: ele diz que a GPU nao e de nenhuma familia da Apple e o ANGLE entao recusa o OpenGL ES 3,
// que ali funciona (o proprio ANGLE, compilado para o simulador, libera).
// Tem de vir antes de carregar o tradutor: o MobileGlues ja liga o EGL ao ser carregado.
void gl_simulator_gpu() {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    id (*create)(void) = dlsym(RTLD_DEFAULT, "MTLCreateSystemDefaultDevice");
    id device = create ? create() : nil;
    // Em qualquer aparelho: da 1.21.6 em diante ha desenhos cuja lista de buffers tem tamanho 0. O ANGLE pede
    // um buffer de 0 bytes, recebe nil e para de desenhar (no simulador, o jogo fecha). Da a ele um minimo.
    Method buf = class_getInstanceMethod([device class], @selector(newBufferWithLength:options:));
    if (buf) {
        id (*make)(id, SEL, NSUInteger, NSUInteger) __attribute__((ns_returns_retained)) = (void *)method_getImplementation(buf);
        method_setImplementation(buf, imp_implementationWithBlock(^id(id self, NSUInteger size, NSUInteger options) __attribute__((ns_returns_retained)) {
            static BOOL said;
            if (!size && !said) { said = YES; NSLog(@"[GL] buffer de 0 bytes: usando 256"); }
            return make(self, @selector(newBufferWithLength:options:), size ?: 256, options);
        }));
    }
    if (!getenv("SIMULATOR_DEVICE_NAME")) return;
    Method m = class_getInstanceMethod([device class], @selector(supportsFamily:));
    if (!m) return;
    BOOL (*orig)(id, SEL, NSInteger) = (void *)method_getImplementation(m);
    NSLog(@"[Simulator] GPU %@, Apple3 %d, Apple4 %d, Mac2 %d", [device name], orig(device, @selector(supportsFamily:), 1003),
        orig(device, @selector(supportsFamily:), 1004), orig(device, @selector(supportsFamily:), 2002));
    method_setImplementation(m, imp_implementationWithBlock(^BOOL(id self, NSInteger family) {
        return (family >= 1001 && family <= 1004) || orig(self, @selector(supportsFamily:), family);
    }));

    // No simulador cada lista de buffers tem de comecar num multiplo de 256; este ANGLE, feito para aparelho, usa 4.
    // Com todas do tamanho de um multiplo de 256, uma depois da outra, todas comecam certo.
    Method len = class_getInstanceMethod(objc_getClass("MTLSimArgumentEncoder"), @selector(encodedLength));
    NSLog(@"[Simulator] MTLSimArgumentEncoder %s", len ? "ok" : "nao achei");
    static NSUInteger (*realLength)(id, SEL);
    if (len) {
        NSUInteger (*real)(id, SEL) = realLength = (void *)method_getImplementation(len);
        method_setImplementation(len, imp_implementationWithBlock(^NSUInteger(id self) {
            return MAX(256, (real(self, @selector(encodedLength)) + 255) & ~(NSUInteger)255);
        }));
    }

    // Aqui a lista feita a partir do shader vem com tamanho 0 e nada que use blocos (UBO) aparece na tela: tudo da
    // 1.21.6 em diante. Troca por uma lista igual, descrita a mao: ponteiros seguidos, um por bloco.
    // CHAORTIC_LISTA escreve os enderecos direto no buffer, sem montador (o outro jeito, para comparar).
    id<MTLLibrary> lib = [device newLibraryWithSource:@"#include <metal_stdlib>\nusing namespace metal; struct A { constant float4 *a [[id(0)]]; constant float4 *b [[id(1)]]; };"
        "vertex float4 f(constant A &x [[buffer(0)]], uint i [[vertex_id]]) { return x.a[i] + x.b[i]; }" options:nil error:nil];
    id<MTLFunction> function = [lib newFunctionWithName:@"f"];
    Method encoder = function ? class_getInstanceMethod([function class], @selector(newArgumentEncoderWithBufferIndex:)) : NULL;
    if (realLength) NSLog(@"[Simulator] teste da lista: %@, tamanho %lu", [function class], (unsigned long)realLength([function newArgumentEncoderWithBufferIndex:0], @selector(encodedLength)));
    if (encoder) {
        id (*make)(id, SEL, NSUInteger) __attribute__((ns_returns_retained)) = (void *)method_getImplementation(encoder);
        method_setImplementation(encoder, imp_implementationWithBlock(^id(id self, NSUInteger index) __attribute__((ns_returns_retained)) {
            id made = make(self, @selector(newArgumentEncoderWithBufferIndex:), index);
            if (!made || !realLength || realLength(made, @selector(encodedLength)) || getenv("CHAORTIC_LISTA")) return made;
            NSMutableArray *slots = [NSMutableArray new];
            for (int i = 0; i < 31; i++) {
                MTLArgumentDescriptor *slot = [objc_getClass("MTLArgumentDescriptor") argumentDescriptor]; // o app nao e ligado a Metal
                slot.dataType = MTLDataTypePointer;
                slot.index = i;
                [slots addObject:slot];
            }
            id mine = [device newArgumentEncoderWithArguments:slots];
            static BOOL said;
            if (!said) { said = YES; NSLog(@"[Simulator] lista descrita a mao: %@, tamanho %lu", [mine class], mine ? (unsigned long)realLength(mine, @selector(encodedLength)) : 0); }
            return mine ?: made;
        }));
    }

    // Cada buffer posto na lista tambem tem de comecar num multiplo de 256. Os que nao comecam vao numa copia,
    // que precisa ser declarada ao desenho (useResource) junto com o original.
    Class args = objc_getClass("MTLSimArgumentEncoder");
    static char listKey, startKey;
    static NSMutableArray *copies; // copias ainda nao declaradas
    static NSMutableArray *kept;   // as ultimas continuam vivas ate a placa de video terminar com elas
    copies = [NSMutableArray new];
    kept = [NSMutableArray new];
    Method set = class_getInstanceMethod(args, @selector(setBuffer:offset:atIndex:));
    if (set) {
        void (*real)(id, SEL, id, NSUInteger, NSUInteger) = (void *)method_getImplementation(set);
        method_setImplementation(set, imp_implementationWithBlock(^(id self, id<MTLBuffer> b, NSUInteger offset, NSUInteger index) {
            static int said;
            if ((!b || offset % 256 || offset >= b.length) && said++ < 20)
                NSLog(@"[Simulator] lista: buffer %lu de %lu bytes, comeco %lu", (unsigned long)index, (unsigned long)b.length, (unsigned long)offset);
            if (!b) return;
            if (offset >= b.length) offset = 0;
            if (offset % 256 && b.contents) {
                NSUInteger size = MIN(b.length - offset, 65536);
                id<MTLBuffer> copy = [b.device newBufferWithLength:size options:MTLResourceStorageModeShared];
                memcpy(copy.contents, (char *)b.contents + offset, size);
                [copies addObject:copy];
                [kept addObject:copy];
                if (kept.count > 8192) [kept removeObjectsInRange:NSMakeRange(0, 4096)];
                b = copy;
                offset = 0;
            }
            if (realLength && !realLength(self, @selector(encodedLength))) { // sem montador que sirva
                id<MTLBuffer> list = objc_getAssociatedObject(self, &listKey);
                NSUInteger start = [objc_getAssociatedObject(self, &startKey) unsignedIntegerValue];
                if (@available(iOS 16.0, *)) {
                    BOOL can = getenv("CHAORTIC_LISTA") && list.contents && start + index * 8 + 8 <= list.length && [b respondsToSelector:@selector(gpuAddress)];
                    static int seen;
                    if (seen++ < 6) NSLog(@"[Simulator] lista de tamanho 0: buffer %lu, endereco %llx", (unsigned long)index, can ? b.gpuAddress : 0);
                    if (can) *(uint64_t *)((char *)list.contents + start + index * 8) = b.gpuAddress + offset;
                }
                return;
            }
            real(self, @selector(setBuffer:offset:atIndex:), b, offset, index);
        }));
    }
    Method put = class_getInstanceMethod(args, @selector(setArgumentBuffer:offset:));
    if (put) {
        void (*real)(id, SEL, id, NSUInteger) = (void *)method_getImplementation(put);
        method_setImplementation(put, imp_implementationWithBlock(^(id self, id<MTLBuffer> b, NSUInteger offset) {
            static int said;
            if ((!b || offset % 256) && said++ < 20)
                NSLog(@"[Simulator] lista em %p, comeco %lu, tamanho %lu", b, (unsigned long)offset, (unsigned long)[self encodedLength]);
            objc_setAssociatedObject(self, &listKey, b, OBJC_ASSOCIATION_RETAIN);
            objc_setAssociatedObject(self, &startKey, @(offset), OBJC_ASSOCIATION_RETAIN);
            if (realLength && !realLength(self, @selector(encodedLength))) return;
            real(self, @selector(setArgumentBuffer:offset:), b, offset);
        }));
    }
    Method use = class_getInstanceMethod(objc_getClass("MTLSimRenderCommandEncoder"), @selector(useResource:usage:stages:));
    NSLog(@"[Simulator] lista %d %d %d", set != NULL, put != NULL, use != NULL);
    if (use) {
        void (*real)(id, SEL, id, NSUInteger, NSUInteger) = (void *)method_getImplementation(use);
        method_setImplementation(use, imp_implementationWithBlock(^(id self, id resource, NSUInteger usage, NSUInteger stages) {
            for (id copy in copies) real(self, @selector(useResource:usage:stages:), copy, usage, stages);
            [copies removeAllObjects];
            real(self, @selector(useResource:usage:stages:), resource, usage, stages);
        }));
    }
}

static bool gl_init() {
    dlsym_EGL();

    g_EglDisplay = handle.eglGetDisplay(EGL_DEFAULT_DISPLAY);
    if (g_EglDisplay == EGL_NO_DISPLAY) {
        NSDebugLog(@"EGLBridge: eglGetDisplay(EGL_DEFAULT_DISPLAY) returned EGL_NO_DISPLAY");
        return false;
    }
    if (!handle.eglInitialize(g_EglDisplay, NULL, NULL)) {
        NSDebugLog(@"EGLBridge: Error eglInitialize() failed: 0x%x", handle.eglGetError());
        return false;
    }
    return true;
}

gl_render_window_t* gl_init_context(gl_render_window_t *share) {
    gl_render_window_t* bundle = calloc(1, sizeof(gl_render_window_t));

    NSString *renderer = NSProcessInfo.processInfo.environment[@"RENDERER"];
    BOOL angleDesktopGL = [renderer isEqualToString:@ RENDERER_NAME_MTL_ANGLE];

    const EGLint attribs[] = {
        EGL_RED_SIZE, 8,
        EGL_GREEN_SIZE, 8,
        EGL_BLUE_SIZE, 8,
        EGL_ALPHA_SIZE, 8,
        EGL_DEPTH_SIZE, 24,
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT|EGL_PBUFFER_BIT,
        EGL_RENDERABLE_TYPE, angleDesktopGL ? EGL_OPENGL_BIT : EGL_OPENGL_ES3_BIT,
        EGL_NONE
    };

    EGLint num_configs;
    EGLint vid;
    if (!handle.eglChooseConfig(g_EglDisplay, attribs, &bundle->config, 1, &num_configs)) {
        NSDebugLog(@"EGLBridge: Error couldn't get an EGL visual config: 0x%x", handle.eglGetError());
        free(bundle);
        return NULL;
    }
    assert(bundle->config);
    assert(num_configs > 0);

    if (!handle.eglGetConfigAttrib(g_EglDisplay, bundle->config, EGL_NATIVE_VISUAL_ID, &vid)) {
        NSDebugLog(@"EGLBridge: Error eglGetConfigAttrib() failed: 0x%x", handle.eglGetError());
        free(bundle);
        return NULL;
    }

    EGLBoolean bindResult;
    if (angleDesktopGL) {
        NSDebugLog(@"EGLBridge: Binding to desktop OpenGL");
        bindResult = handle.eglBindAPI(EGL_OPENGL_API);
    } else {
        NSDebugLog(@"EGLBridge: Binding to OpenGL ES");
        bindResult = handle.eglBindAPI(EGL_OPENGL_ES_API);
    }
    if (!bindResult) NSDebugLog(@"EGLBridge: bind failed: %p\n", handle.eglGetError());

    bundle->surface = handle.eglCreateWindowSurface(g_EglDisplay, bundle->config, (__bridge EGLNativeWindowType)SurfaceViewController.surface.layer, NULL);
    if (!bundle->surface) {
        NSDebugLog(@"EGLBridge: eglCreateWindowSurface finished with error: 0x%x", handle.eglGetError());
        free(bundle);
        return NULL;
    }

    const EGLint ctx_attribs[] = {
        EGL_CONTEXT_CLIENT_VERSION, 3,
        EGL_NONE
    };
    bundle->context = handle.eglCreateContext(g_EglDisplay, bundle->config, share ? share->context : EGL_NO_CONTEXT, ctx_attribs);
    if (!bundle->context) {
        NSDebugLog(@"EGLBridge: Error eglCreateContext finished with error: 0x%x", handle.eglGetError());
        free(bundle);
        return NULL;
    }
    //NSDebugLog(@"EGLBridge: Created CTX pointer = %p (source = %p)", bundle->context, share?share->context:0);

    return bundle;
}

void gl_make_current(gl_render_window_t* bundle) {
    if(!bundle) {
        if(handle.eglMakeCurrent(g_EglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT)) {
            currentBundle = NULL;
        }
        return;
    }

    if(handle.eglMakeCurrent(g_EglDisplay, bundle->surface, bundle->surface, bundle->context)) {
        currentBundle = (basic_render_window_t *)bundle;
    } else {
        NSLog(@"EGLBridge: eglMakeCurrent returned with error: 0x%x", handle.eglGetError());
    }
}

void gl_swap_buffers() {
    if (!handle.eglSwapBuffers(g_EglDisplay, currentBundle->gl.surface) && handle.eglGetError() == EGL_BAD_SURFACE) {
        NSLog(@"eglSwapBuffers error 0x%x", handle.eglGetError());
        //stopSwapBuffers = true;
        //closeGLFWWindow();
    }
}

void gl_swap_interval(int swapInterval) {
    handle.eglSwapInterval(g_EglDisplay, swapInterval);
}

void gl_terminate() {
    handle.eglMakeCurrent(g_EglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    handle.eglDestroySurface(g_EglDisplay, currentBundle->gl.surface);
    handle.eglDestroyContext(g_EglDisplay, currentBundle->gl.context);
    handle.eglTerminate(g_EglDisplay);
    handle.eglReleaseThread();
    free(currentBundle);
    currentBundle = nil;
}

void set_gl_bridge_tbl() {
    br_init = gl_init;
    br_init_context = (br_init_context_t) gl_init_context;
    br_make_current = (br_make_current_t) gl_make_current;
    br_swap_buffers = gl_swap_buffers;
    br_swap_interval = gl_swap_interval;
    br_terminate = gl_terminate;
}
