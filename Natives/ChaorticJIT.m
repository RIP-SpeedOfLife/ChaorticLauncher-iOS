#import <AVFoundation/AVFoundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <UserNotifications/UserNotifications.h>
#import "ChaorticJIT.h"
#import "ChaorticUI.h"
#import "LauncherPreferences.h"
#import "utils.h"
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/select.h>
#include <dlfcn.h>
#include <ifaddrs.h>

@interface NSObject (ChaorticExtension) // NSExtension, que a Apple nao publica; o LiveContainer usa o mesmo caminho
+ (id)extensionWithIdentifier:(NSString *)identifier error:(NSError **)error;
- (void)beginExtensionRequestWithInputItems:(NSArray *)items completion:(void (^)(NSUUID *request))completion;
- (void)setRequestCompletionBlock:(void (^)(NSUUID *request, NSArray *items))block;
- (void)setRequestInterruptionBlock:(void (^)(NSUUID *request))block;
- (void)setRequestCancellationBlock:(void (^)(NSUUID *request, NSError *error))block;
@end

static NSBundle *helperBundle(void) {
    return [NSBundle bundleWithPath:[NSBundle.mainBundle.builtInPlugInsPath stringByAppendingPathComponent:@"ChaorticJIT.appex"]];
}

static NSString *pairingPath(void) { // o mesmo lugar que os instaladores (iloader, idevice_pair) conhecem
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *dir = [docs stringByAppendingPathComponent:@"StikJIT"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@"pairingFile.plist"];
}

static void *jitSymbol(const char *name) {
    static void *lib;
    if (!lib) lib = dlopen([NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"libchaosjit.dylib"].UTF8String, RTLD_NOW);
    if (!lib) NSLog(@"[JIT] %s", dlerror());
    return lib ? dlsym(lib, name) : NULL;
}

BOOL chJITBuiltIn(void) {
    if (@available(iOS 17.4, *)) return !getenv("LC_HOME_PATH") && helperBundle().bundleIdentifier && NSClassFromString(@"NSExtension");
    return NO;
}

BOOL chJITPaired(void) {
    return [NSFileManager.defaultManager fileExistsAtPath:pairingPath()];
}

static BOOL vpnOn(void) { // a LocalDevVPN (fora da App Store desde dezembro de 2026) cria uma rede 10.7.0.x dentro do aparelho
    struct ifaddrs *list, *i;
    BOOL on = NO;
    if (getifaddrs(&list)) return NO;
    for (i = list; i && !on; i = i->ifa_next)
        if (i->ifa_addr && i->ifa_addr->sa_family == AF_INET && !strncmp(i->ifa_name, "utun", 4))
            on = (ntohl(((struct sockaddr_in *)i->ifa_addr)->sin_addr.s_addr) >> 8) == 0x0a0700;
    freeifaddrs(list);
    return on;
}

// Outras VPNs (Clash Mi) usam outro endereco: o que vale e o servico do proprio aparelho responder por 10.7.0.1
static void reach(void (^done)(BOOL on)) {
    if (vpnOn()) return done(YES);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        struct sockaddr_in to = {.sin_len = sizeof to, .sin_family = AF_INET, .sin_port = htons(49152)};
        inet_pton(AF_INET, "10.7.0.1", &to.sin_addr);
        BOOL on = NO;
        int s = socket(AF_INET, SOCK_STREAM, 0);
        if (s >= 0 && s < FD_SETSIZE) {
            fcntl(s, F_SETFL, O_NONBLOCK);
            on = !connect(s, (struct sockaddr *)&to, sizeof to);
            if (!on && errno == EINPROGRESS) {
                fd_set set;
                FD_ZERO(&set);
                FD_SET(s, &set);
                struct timeval limit = {.tv_sec = 2};
                int error = 1;
                socklen_t size = sizeof error;
                on = select(s + 1, NULL, &set, NULL, &limit) > 0 && !getsockopt(s, SOL_SOCKET, SO_ERROR, &error, &size) && !error;
            }
        }
        if (s >= 0) close(s);
        dispatch_async(dispatch_get_main_queue(), ^{ done(on); });
    });
}

@interface ChaorticJIT : NSObject <UIDocumentPickerDelegate>
@property(nonatomic) UIViewController *vc;
@property(nonatomic) UIAlertController *alert;
@property(nonatomic, copy) dispatch_block_t ready, canceled;
@property(nonatomic) AVAudioPlayer *silence;
@property(nonatomic) NSUInteger turn; // muda quando um passo acaba ou e cancelado; respostas atrasadas sao ignoradas
@end

static ChaorticJIT *current;
static id helper; // com TXM o ajudante trabalha ate o jogo fechar: nao pode ser solto junto com a tela

static void showPin(const char *pin, void *context) {
    NSString *code = @(pin ?: "");
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *text = [NSString stringWithFormat:CT(@"Código: %@", @"Code: %@", @"Código: %@"), code];
        current.alert.message = text;
        UNMutableNotificationContent *note = [UNMutableNotificationContent new];
        note.title = @"Chaortic";
        note.body = text;
        if (@available(iOS 15.0, *)) note.interruptionLevel = UNNotificationInterruptionLevelTimeSensitive;
        [UNUserNotificationCenter.currentNotificationCenter addNotificationRequest:
            [UNNotificationRequest requestWithIdentifier:@"jit-pin" content:note trigger:nil] withCompletionHandler:nil];
    });
}

@implementation ChaorticJIT

- (void)say:(NSString *)title text:(NSString *)text actions:(NSArray<UIAlertAction *> *)actions {
    self.turn++;
    UIAlertController *next = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    for (UIAlertAction *a in actions) [next addAction:a];
    __weak ChaorticJIT *me = self;
    [next addAction:[UIAlertAction actionWithTitle:CT(@"Cancelar", @"Cancel", @"Cancelar") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) { [me stop]; }]];
    UIAlertController *old = self.alert;
    self.alert = next;
    dispatch_block_t show = ^{ [self.vc presentViewController:next animated:YES completion:nil]; };
    if (old.presentingViewController) [old dismissViewControllerAnimated:NO completion:show]; else show();
}

- (UIAlertAction *)button:(NSString *)title does:(dispatch_block_t)block {
    return [UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { block(); }];
}

- (void)stop {
    self.turn++;
    current = nil;
    if (self.canceled) self.canceled();
}

- (void)finish {
    self.turn++;
    current = nil;
    dispatch_block_t ready = self.ready;
    if (self.alert.presentingViewController) [self.alert dismissViewControllerAnimated:YES completion:ready]; else ready();
}

#pragma mark - Primeira vez

- (void)setup:(NSString *)problem {
    NSMutableArray *ways = [NSMutableArray new];
    BOOL self27 = [NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion){27, 0, 0}];
    if (self27) [ways addObject:[self button:CT(@"Parear neste aparelho", @"Pair on this device", @"Vincular en este dispositivo") does:^{ [self pair]; }]];
    [ways addObject:[self button:CT(@"Escolher o arquivo de pareamento", @"Choose the pairing file", @"Elegir el archivo de vinculación") does:^{ [self pick]; }]];
    [ways addObject:[self button:CT(@"Como fazer", @"How to do it", @"Cómo hacerlo") does:^{
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"https://rip-speedoflife.github.io/ChaorticLauncher/ios-jit.html"] options:@{} completionHandler:nil];
        [self stop];
    }]];
    NSString *text = self27 ? CT(@"O Java precisa do JIT. Prepare uma vez e, depois, ele liga sozinho quando você tocar em Jogar.",
            @"Java needs JIT. Set it up once and, from then on, it turns on by itself when you tap Play.",
            @"Java necesita el JIT. Prepáralo una vez y después se activa solo cuando tocas Jugar.")
        : CT(@"O Java precisa do JIT. Neste iOS, o arquivo de pareamento é feito uma vez em um computador. Depois, o JIT liga sozinho quando você tocar em Jogar.",
            @"Java needs JIT. On this iOS version, the pairing file is made once on a computer. From then on, JIT turns on by itself when you tap Play.",
            @"Java necesita el JIT. En este iOS, el archivo de vinculación se crea una vez en una computadora. Después, el JIT se activa solo cuando tocas Jugar.");
    [self say:CT(@"Só na primeira vez", @"Just this once", @"Solo la primera vez") text:problem ? [NSString stringWithFormat:@"%@\n\n%@", problem, text] : text actions:ways];
}

- (void)pick {
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];
    p.delegate = self;
    [self.vc presentViewController:p animated:YES completion:nil];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    [self stop];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    int (*ok)(const char *) = jitSymbol("chaos_jit_pairing_ok");
    NSData *data = [NSData dataWithContentsOfURL:urls.firstObject];
    BOOL good = data && ok && ok(urls.firstObject.path.UTF8String) && [data writeToFile:pairingPath() atomically:YES];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ // espera a lista de arquivos fechar
        if (good) [self connect];
        else [self setup:CT(@"Esse arquivo não serve. Precisa ser o de pareamento remoto (RPPairing), e não o que o SideStore ou o AltStore usam.",
            @"That file doesn't work. It must be the remote pairing file (RPPairing), not the one SideStore or AltStore uses.",
            @"Ese archivo no sirve. Debe ser el de vinculación remota (RPPairing), no el que usan SideStore o AltStore.")];
    });
}

// Enquanto a pessoa esta nos Ajustes o iOS pararia o app; um som mudo mantem ele acordado
- (void)keepAwake:(BOOL)on {
    AVAudioSession *session = AVAudioSession.sharedInstance;
    if (!on) {
        [self.silence stop];
        self.silence = nil;
        return;
    }
    [session setCategory:AVAudioSessionCategoryPlayback withOptions:AVAudioSessionCategoryOptionMixWithOthers error:nil];
    [session setActive:YES error:nil];
    struct __attribute__((packed)) { char riff[4]; uint32_t size; char wave[8]; uint32_t n; uint16_t pcm, ch; uint32_t rate, bytes; uint16_t block, bits; char data[4]; uint32_t len; }
        head = {"RIFF", 36 + 16000, "WAVEfmt ", 16, 1, 1, 8000, 16000, 2, 16, "data", 16000};
    NSMutableData *wav = [NSMutableData dataWithBytes:&head length:sizeof head];
    [wav increaseLengthBy:16000];
    self.silence = [[AVAudioPlayer alloc] initWithData:wav error:nil];
    self.silence.numberOfLoops = -1;
    [self.silence play];
}

- (void)pair {
    char *(*pair)(const char *, const char *, void (*)(const char *, void *)) = jitSymbol("chaos_jit_pair");
    void (*cancel)(void) = jitSymbol("chaos_jit_pair_cancel");
    if (!pair) return [self setup:@"libchaosjit"];
    [UNUserNotificationCenter.currentNotificationCenter requestAuthorizationWithOptions:UNAuthorizationOptionAlert | UNAuthorizationOptionSound
        completionHandler:^(BOOL granted, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (current != self) return;
            [self keepAwake:YES];
            [self say:CT(@"Parear com o Chaortic", @"Pair with Chaortic", @"Vincular con Chaortic")
                text:CT(@"Abra Ajustes > Privacidade e Segurança > Modo de Desenvolvedor, desça e toque em Chaortic. Digite lá o código que vai aparecer aqui e em uma notificação.",
                    @"Open Settings > Privacy & Security > Developer Mode, scroll down and tap Chaortic. Type there the code that will show up here and in a notification.",
                    @"Abre Ajustes > Privacidad y seguridad > Modo de desarrollador, baja y toca Chaortic. Escribe allí el código que aparecerá aquí y en una notificación.")
                actions:@[]];
            NSUInteger turn = self.turn;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                NSString *temp = [NSTemporaryDirectory() stringByAppendingPathComponent:@"pareamento.plist"];
                char *error = pair("Chaortic", temp.UTF8String, showPin);
                NSString *text = error ? @(error) : nil;
                free(error);
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self keepAwake:NO];
                    NSData *data = text ? nil : [NSData dataWithContentsOfFile:temp];
                    [NSFileManager.defaultManager removeItemAtPath:temp error:nil];
                    if (data) [data writeToFile:pairingPath() atomically:YES];
                    if (self.turn != turn) return;
                    data ? [self connect] : [self setup:text];
                });
            });
            // cancelado na tela: solta quem esta esperando o iPhone
            [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
                if (self.turn == turn) return;
                cancel();
                [timer invalidate];
            }];
        });
    }];
}

#pragma mark - Toda vez

- (void)connect {
    [self connect:NO];
}

- (void)connect:(BOOL)asked { // asked: a pessoa acabou de dizer que ligou a VPN
    [self say:CT(@"Ligando o JIT", @"Turning JIT on", @"Activando el JIT") text:CT(@"Procurando a VPN...", @"Looking for the VPN...", @"Buscando la VPN...") actions:@[]];
    NSUInteger turn = self.turn;
    reach(^(BOOL on) {
        if (self.turn != turn) return;
        if (on) return [self enable];
        if (asked) return [self askVPN:CT(@"A VPN ainda não está ligada.", @"The VPN is not on yet.", @"La VPN todavía no está activada.")];
        // quem ja tinha a LocalDevVPN continua com ela: liga e volta sozinha
        [self open:@"localdevvpn://enable?scheme=chaortic" otherwise:^{
            if (![NSUserDefaults.standardUserDefaults boolForKey:@"chaortic.vpn"]) return [self askVPN:nil];
            [self open:@"clashmi://connect" otherwise:^{ [self askVPN:nil]; }];
        }];
    });
}

- (void)open:(NSString *)vpn otherwise:(dispatch_block_t)missing {
    NSUInteger turn = self.turn;
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:vpn] options:@{} completionHandler:^(BOOL opened) {
        if (self.turn != turn) return;
        opened ? [self waitVPN:20 turn:turn] : missing();
    }];
}

- (void)waitVPN:(int)left turn:(NSUInteger)turn { // so conta o tempo com o app na frente
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (self.turn != turn) return;
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return [self waitVPN:left turn:turn];
        reach(^(BOOL on) {
            if (self.turn != turn) return;
            if (on) [self enable];
            else if (left > 0) [self waitVPN:left - 1 turn:turn];
            else [self failed:CT(@"A VPN não ligou.", @"The VPN did not turn on.", @"La VPN no se activó.")];
        });
    });
}

- (void)askVPN:(NSString *)problem {
    NSURL *store = [NSURL URLWithString:@"https://apps.apple.com/app/clash-mi/id6744321968"];
    NSURL *profile = [NSURL URLWithString:@"clashmi://install-config?url=https%3A%2F%2Frip-speedoflife.github.io%2FChaorticLauncher%2Fvpn%2FChaortic.yaml&name=Chaortic.yaml"];
    NSString *text = CT(@"O JIT precisa de uma VPN que só liga o aparelho a ele mesmo. Prepare uma vez:\n\n1. Baixe o Clash Mi.\n2. Adicione o perfil Chaortic.\n3. No Clash Mi, escolha Chaortic.yaml e ligue. Depois volte aqui.",
        @"JIT needs a VPN that only connects the device to itself. Set it up once:\n\n1. Get Clash Mi.\n2. Add the Chaortic profile.\n3. In Clash Mi, select Chaortic.yaml and turn it on. Then come back here.",
        @"El JIT necesita una VPN que solo conecta el dispositivo consigo mismo. Prepárala una vez:\n\n1. Descarga Clash Mi.\n2. Agrega el perfil Chaortic.\n3. En Clash Mi, elige Chaortic.yaml y actívala. Después vuelve aquí.");
    [self say:CT(@"Falta a VPN", @"VPN needed", @"Falta la VPN") text:problem ? [NSString stringWithFormat:@"%@\n\n%@", problem, text] : text actions:@[
        [self button:CT(@"1. Baixar o Clash Mi (grátis)", @"1. Get Clash Mi (free)", @"1. Descargar Clash Mi (gratis)") does:^{
            [UIApplication.sharedApplication openURL:store options:@{} completionHandler:nil];
            [self askVPN:nil]; // continua aqui quando a pessoa voltar
        }],
        [self button:CT(@"2. Adicionar o perfil", @"2. Add the profile", @"2. Agregar el perfil") does:^{
            [UIApplication.sharedApplication openURL:profile options:@{} completionHandler:^(BOOL opened) {
                [self askVPN:opened ? nil : CT(@"Baixe o Clash Mi primeiro.", @"Get Clash Mi first.", @"Descarga Clash Mi primero.")];
            }];
        }],
        [self button:CT(@"3. Já liguei", @"3. It's on", @"3. Ya está activada") does:^{ [self connect:YES]; }]]];
}

- (void)enable {
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"chaortic.vpn"];
    [self say:CT(@"Ligando o JIT", @"Turning JIT on", @"Activando el JIT")
        text:CT(@"Na primeira vez depois de reiniciar o aparelho pode demorar um pouco.", @"The first time after a restart may take a little longer.",
            @"La primera vez después de reiniciar puede tardar un poco.") actions:@[]];
    NSUInteger turn = self.turn;
    NSError *error;
    helper = [NSClassFromString(@"NSExtension") extensionWithIdentifier:helperBundle().bundleIdentifier error:&error];
    if (!helper) return [self failed:error.localizedDescription ?: @"NSExtension"];

    NSMutableDictionary *ask = [NSMutableDictionary dictionaryWithDictionary:@{@"pid": @(getpid())}];
    ask[@"pairing"] = [NSData dataWithContentsOfFile:pairingPath()];
    ask[@"force"] = @((BOOL)DeviceHasJITFlags(JIT_FLAG_FORCE_MIRRORED | JIT_FLAG_HAS_TXM));
    ask[@"script"] = [[NSData dataWithContentsOfFile:[NSBundle.mainBundle pathForResource:@"UniversalJIT26" ofType:@"js"]] base64EncodedStringWithOptions:0];
    void (^ended)(NSString *) = ^(NSString *text) {
        NSLog(@"[JIT] helper ended: %@", text ?: @"ok");
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.turn == turn && text && !isJITEnabled(false)) [self failed:text];
        });
        // terminou sem erro, mas o JIT nao ligou: nao deixa a pessoa esperando para sempre
        if (!text) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (self.turn == turn && !isJITEnabled(false)) [self failed:CT(@"O ajudante terminou, mas o iOS não liberou o JIT.",
                @"The helper finished, but iOS did not allow JIT.", @"El ayudante terminó, pero iOS no permitió el JIT.")];
        });
    };
    [helper setRequestCompletionBlock:^(NSUUID *request, NSArray *items) {
        NSExtensionItem *item = items.firstObject;
        ended([item isKindOfClass:NSExtensionItem.class] ? item.userInfo[@"error"] : nil);
    }];
    [helper setRequestInterruptionBlock:^(NSUUID *request) { ended(CT(@"O ajudante fechou.", @"The helper closed.", @"El ayudante se cerró.")); }];
    [helper setRequestCancellationBlock:^(NSUUID *request, NSError *e) { ended(e.localizedDescription ?: @"cancel"); }];
    NSExtensionItem *item = [NSExtensionItem new];
    item.userInfo = ask;
    [helper beginExtensionRequestWithInputItems:@[item] completion:^(NSUUID *request) { NSLog(@"[JIT] helper started: %@", request); }];

    __block int left = 180 * 5; // na primeira vez ele ainda baixa um arquivo da Apple
    [NSTimer scheduledTimerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *timer) {
        if (self.turn != turn) return [timer invalidate];
        BOOL on = isJITEnabled(false);
        if (!on && left-- > 0) return;
        [timer invalidate];
        on ? [self finish] : [self failed:CT(@"Demorou demais. Confira a internet e a VPN.", @"It took too long. Check the internet and the VPN.",
            @"Tardó demasiado. Revisa internet y la VPN.")];
    }];
}

- (void)failed:(NSString *)text {
    NSLog(@"[JIT] %@", text);
    [self say:CT(@"O JIT não ligou", @"JIT did not turn on", @"El JIT no se activó") text:text actions:@[
        [self button:CT(@"Tentar de novo", @"Try again", @"Reintentar") does:^{ [self connect]; }],
        [self button:CT(@"Parear de novo", @"Pair again", @"Vincular de nuevo") does:^{ [self setup:nil]; }],
        [self button:CT(@"Preparar a VPN", @"Set up the VPN", @"Preparar la VPN") does:^{ [self askVPN:nil]; }]]];
}
@end

void chJITEnable(UIViewController *vc, dispatch_block_t ready, dispatch_block_t canceled) {
    current = [ChaorticJIT new];
    current.vc = vc;
    current.ready = ready;
    current.canceled = canceled;
    chJITPaired() ? [current connect] : [current setup:nil];
}

BOOL chJITCanBeEnabled(void) {
    if (getenv("CHAORTIC_ASSINATURA") && getenv("SIMULATOR_DEVICE_NAME")) return NO; // teste do aviso
    if (NSProcessInfo.processInfo.macCatalystApp || getenv("SIMULATOR_DEVICE_NAME") || isJITEnabled(false)) return YES;
    uint32_t flags = 0;
    csops(getpid(), 0, &flags, sizeof flags);
    return (flags & 0x4) || getEntitlementValue(@"get-task-allow"); // CS_GET_TASK_ALLOW: o que o proprio iOS esta valendo
}

void chJITWrongSigning(UIViewController *vc) {
    NSData *profile = [NSData dataWithContentsOfFile:[NSBundle.mainBundle pathForResource:@"embedded" ofType:@"mobileprovision"]];
    BOOL company = profile && [profile rangeOfData:[@"ProvisionsAllDevices" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, profile.length)].location != NSNotFound;
    NSLog(@"[JIT] get-task-allow is missing (profile: %@)", !profile ? @"none" : company ? @"enterprise" : @"distribution");
    UIAlertController *a = [UIAlertController alertControllerWithTitle:CT(@"Reinstale de outro jeito para jogar", @"Reinstall another way to play", @"Reinstala de otra forma para jugar")
        message:CT(@"O app foi instalado com um certificado que não permite o JIT, e sem JIT o Java não roda. Costuma acontecer com certificados comprados ou compartilhados.\n\nInstale o mesmo .ipa pelo SideStore, AltStore ou iloader, com o seu próprio Apple ID. Dá para olhar o launcher, mas o jogo não abre.",
            @"The app was installed with a certificate that does not allow JIT, and Java can't run without JIT. This usually happens with bought or shared certificates.\n\nInstall the same .ipa with SideStore, AltStore or iloader, using your own Apple ID. You can look around the launcher, but the game won't open.",
            @"La app se instaló con un certificado que no permite el JIT, y sin JIT Java no funciona. Suele pasar con certificados comprados o compartidos.\n\nInstala el mismo .ipa con SideStore, AltStore o iloader, con tu propio Apple ID. Puedes mirar el launcher, pero el juego no abre.")
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:CT(@"Ver como instalar", @"See how to install", @"Ver cómo instalar") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"https://rip-speedoflife.github.io/ChaorticLauncher/ios-jit.html"] options:@{} completionHandler:nil];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:CT(@"Agora não", @"Not now", @"Ahora no") style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}
