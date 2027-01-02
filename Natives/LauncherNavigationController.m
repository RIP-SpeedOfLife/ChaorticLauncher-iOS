#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "authenticator/BaseAuthenticator.h"
#import "AFNetworking.h"
#import "ALTServerConnection.h"
#import "ChaorticJIT.h"
#import "ChaorticUI.h"
#import "CustomControlsViewController.h"
#import "DownloadProgressViewController.h"
#import "JavaGUIViewController.h"
#import "LauncherMenuViewController.h"
#import "LauncherNavigationController.h"
#import "LauncherPreferences.h"
#import "MinecraftResourceDownloadTask.h"
#import "MinecraftResourceUtils.h"
#import "PLProfiles.h"
#import "UIKit+AFNetworking.h"
#import "UIKit+hook.h"
#import "ios_uikit_bridge.h"
#import "utils.h"

#import <objc/runtime.h>
#include <sys/time.h>

static void *ProgressObserverContext = &ProgressObserverContext;

@interface LauncherNavigationController () <UIDocumentPickerDelegate, UIPopoverPresentationControllerDelegate> {
}

@property(nonatomic) MinecraftResourceDownloadTask* task;
@property(nonatomic) UINavigationController* progressVC;
@property(nonatomic) ChaorticTabs *tabs;
@property(nonatomic) UIView *progressPanel;
@property(nonatomic) UIButton *buttonInstall;
@property(nonatomic) NSArray<UIViewController *> *pages;
@property(nonatomic) BOOL interactionEnabled;

@end

@implementation LauncherNavigationController

- (void)viewDidLoad
{
    [super viewDidLoad];

    if ([self respondsToSelector:@selector(setNeedsUpdateOfScreenEdgesDeferringSystemGestures)]) {
        [self setNeedsUpdateOfScreenEdgesDeferringSystemGestures];
    }
    self.view.backgroundColor = CH_BG;
    self.tabs = [[ChaorticTabs alloc] initWithFrame:CGRectZero];
    __weak LauncherNavigationController *weakTabs = self;
    self.tabs.pick = ^(NSInteger i) { [weakTabs openTab:i]; };
    [self.view addSubview:self.tabs];

    // Aparece por cima das abas enquanto baixa alguma coisa
    self.progressPanel = [UIView new];
    self.progressPanel.backgroundColor = CH_CARD;
    self.progressPanel.hidden = YES;
    self.progressText = chLabel(nil, 13, CH_CREAM, NO);
    self.progressText.numberOfLines = 2;
    self.progressText.adjustsFontSizeToFitWidth = YES;
    self.progressText.minimumScaleFactor = 0.7;
    self.progressViewMain = [UIProgressView new];
    self.progressViewMain.progressTintColor = CH_GOLD;
    self.progressViewMain.trackTintColor = CH_CARD_H;
    self.buttonInstall = chButton(localize(@"Details", nil), CH_CARD_H, CH_CREAM, nil);
    [self.buttonInstall addTarget:self action:@selector(performInstallOrShowDetails:) forControlEvents:UIControlEventPrimaryActionTriggered];
    for (UIView *v in @[self.progressText, self.progressViewMain, self.buttonInstall]) [self.progressPanel addSubview:v];
    [self.view addSubview:self.progressPanel];
    self.interactionEnabled = YES;
    [self reloadProfileList];

    [self fetchRemoteVersionList];
    [NSNotificationCenter.defaultCenter addObserver:self
        selector:@selector(receiveNotification:) 
        name:@"InstallModpack"
        object:nil];

    if ([BaseAuthenticator.current isKindOfClass:MicrosoftAuthenticator.class]) {
        // Perform token refreshment on startup
        [self setInteractionEnabled:NO forDownloading:NO];
        id callback = ^(id status, BOOL success) {
            status = [status description];
            dispatch_async(dispatch_get_main_queue(), ^{
                self.progressText.text = status;
                if (status == nil || !success) {
                    [self setInteractionEnabled:YES forDownloading:NO];
                    [NSNotificationCenter.defaultCenter postNotificationName:@"ChaorticAccountChanged" object:nil];
                }
                if (status != nil && !success) showDialog(localize(@"Error", nil), status);
            });
        };
        [BaseAuthenticator.current refreshTokenWithCallback:callback];
    }
}

- (void)openTab:(NSInteger)index {
    if (!self.pages) self.pages = ChaorticTabPages();
    if (index < 0 || index >= (NSInteger)self.pages.count) return;
    self.tabs.selected = index;
    [self setViewControllers:@[self.pages[index]] animated:NO];
}

- (void)playProfile:(NSString *)name from:(UIButton *)button {
    if (self.task) {
        [self performInstallOrShowDetails:button];      // já está baixando: mostra o que falta
        return;
    }
    if (!self.interactionEnabled) return;
    PLProfiles.current.selectedProfileName = name;
    [self launchMinecraft:button];
}

// So para o teste automatico no simulador (ferramentas/simulador): abre uma aba ou toca em Jogar sozinho
- (void)simulatorTest {
    if (!getenv("SIMULATOR_DEVICE_NAME")) return;
    if (getenv("CHAORTIC_ABA")) [self openTab:atoi(getenv("CHAORTIC_ABA"))];
    if (getenv("CHAORTIC_IMPORTA")) {
        NSString *message = nil;
        chImportGame([NSURL fileURLWithPath:@(getenv("CHAORTIC_IMPORTA"))], nil, &message);
        NSLog(@"[Import] %@", message);
        [self fetchLocalVersionList];
    }
    if (!getenv("CHAORTIC_JOGAR")) return;
    [self launchMinecraft:self.buttonInstall];
    // O teste clica no jogo escrevendo em Documents/toque.txt: "dx f dy", nas medidas da interface do Minecraft
    // (dx a partir do meio da tela; altura = f da tela + dy)
    NSString *file = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"toque.txt"];
    [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        NSString *text = [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil];
        double dx, f, dy;
        if (!text || sscanf(text.UTF8String, "%lf %lf %lf", &dx, &f, &dy) != 3) return;
        [NSFileManager.defaultManager removeItemAtPath:file error:nil];
        int scale = MAX(1, MIN(windowWidth / 320, windowHeight / 240));
        double x = windowWidth / 2 + dx * scale, y = windowHeight * f + dy * scale;
        NSLog(@"[Simulator] touch %.0f %.0f of %d %d", x, y, windowWidth, windowHeight);
        CallbackBridge_nativeSendCursorPos(ACTION_DOWN, x, y);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 3), dispatch_get_main_queue(), ^{
            CallbackBridge_nativeSendMouseButton(0, 1, 0);
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
            CallbackBridge_nativeSendMouseButton(0, 0, 0);
        });
    }];
}

- (BOOL)isVersionInstalled:(NSString *)versionId {
    NSString *localPath = [NSString stringWithFormat:@"%s/versions/%@", getenv("GAME_DIR"), versionId];
    BOOL isDirectory;
    [NSFileManager.defaultManager fileExistsAtPath:localPath isDirectory:&isDirectory];
    return isDirectory;
}

- (void)fetchLocalVersionList {
    if (!localVersionList) {
        localVersionList = [NSMutableArray new];
    }
    [localVersionList removeAllObjects];

    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSString *versionPath = [NSString stringWithFormat:@"%s/versions/", getenv("GAME_DIR")];
    NSArray *list = [fileManager contentsOfDirectoryAtPath:versionPath error:Nil];
    for (NSString *versionId in list) {
        if (![self isVersionInstalled:versionId]) continue;
        [localVersionList addObject:@{
            @"id": versionId,
            @"type": @"custom"
        }];
    }
}

- (void)fetchRemoteVersionList {
    remoteVersionList = @[
        @{@"id": @"latest-release", @"type": @"release"},
        @{@"id": @"latest-snapshot", @"type": @"snapshot"}
    ].mutableCopy;

    AFHTTPSessionManager *manager = [AFHTTPSessionManager manager];
    [manager GET:@"https://piston-meta.mojang.com/mc/game/version_manifest_v2.json" parameters:nil headers:nil progress:^(NSProgress * _Nonnull progress) {
        self.progressViewMain.progress = progress.fractionCompleted;
    } success:^(NSURLSessionTask *task, NSDictionary *responseObject) {
        [remoteVersionList addObjectsFromArray:responseObject[@"versions"]];
        NSDebugLog(@"[VersionList] Got %d versions", remoteVersionList.count);
        setPrefObject(@"internal.latest_version", responseObject[@"latest"]);
        [NSNotificationCenter.defaultCenter postNotificationName:@"ChaorticVersionsLoaded" object:nil];
        [self simulatorTest];
    } failure:^(NSURLSessionTask *operation, NSError *error) {
        NSLog(@"[VersionList] Warning: Unable to fetch version list: %@", error.localizedDescription);
        [self simulatorTest];
    }];
}

// Invoked by: startup, instance change event
- (void)reloadProfileList {
    // Reload local version list
    [self fetchLocalVersionList];
    // Reload launcher_profiles.json
    [PLProfiles updateCurrent];
    if (!PLProfiles.current.selectedProfile) PLProfiles.current.selectedProfileName = PLProfiles.current.profiles.allKeys.firstObject;
    [NSNotificationCenter.defaultCenter postNotificationName:@"ChaorticVersionsLoaded" object:nil];
}

#pragma mark - Options
- (void)enterCustomControls {
    CustomControlsViewController *vc = [[CustomControlsViewController alloc] init];
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
    vc.setDefaultCtrl = ^(NSString *name){
        setPrefObject(@"control.default_ctrl", name);
    };
    vc.getDefaultCtrl = ^{
        return getPrefObject(@"control.default_ctrl");
    };
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)enterModInstaller {
    UIDocumentPickerViewController *documentPicker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[[UTType typeWithMIMEType:@"application/java-archive"]]
        asCopy:YES];
    documentPicker.delegate = self;
    documentPicker.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:documentPicker animated:YES completion:nil];
}

- (void)enterModInstallerWithPath:(NSString *)path hitEnterAfterWindowShown:(BOOL)hitEnter {
    JavaGUIViewController *vc = [[JavaGUIViewController alloc] init];
    vc.filepath = path;
    vc.hitEnterAfterWindowShown = hitEnter;
    if (!vc.requiredJavaVersion) {
        return;
    }
    [self invokeAfterJITEnabled:^{
        vc.modalPresentationStyle = UIModalPresentationFullScreen;
        NSLog(@"[ModInstaller] launching %@", vc.filepath);
        [self presentViewController:vc animated:YES completion:nil];
    }];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentAtURL:(NSURL *)url {
    [self enterModInstallerWithPath:url.path hitEnterAfterWindowShown:NO];
}

- (void)setInteractionEnabled:(BOOL)enabled forDownloading:(BOOL)downloading {
    self.interactionEnabled = enabled;
    self.progressPanel.hidden = enabled;
    self.progressText.text = nil;
    self.progressViewMain.progress = 0;
    self.buttonInstall.hidden = !downloading;
    [self.view setNeedsLayout];
    UIApplication.sharedApplication.idleTimerDisabled = !enabled;
}

- (void)launchMinecraft:(UIButton *)sender {
    if (!PLProfiles.current.selectedProfile) return;
    if (!chJITCanBeEnabled() && !getPrefBool(@"debug.debug_skip_wait_jit")) { // antes de baixar o jogo a toa
        chJITWrongSigning(self);
        return;
    }

    // Sem conta conectada: avisa que vai entrar offline e pede para confirmar, uma vez por abertura do app
    static BOOL confirmed;
    BOOL none = BaseAuthenticator.current == nil;
    if (none || (!confirmed && !getenv("CHAORTIC_JOGAR") && [BaseAuthenticator.current isKindOfClass:LocalAuthenticator.class])) {
        UIAlertController *ask = [UIAlertController alertControllerWithTitle:CT(@"Você vai entrar offline", @"You are about to play offline", @"Vas a entrar offline")
            message:CT(@"Nenhuma conta Microsoft está conectada. Offline dá para jogar sozinho, em LAN e em servidores que aceitam offline. Servidores que exigem conta não vão deixar entrar.",
                @"No Microsoft account is connected. Offline you can play singleplayer, LAN and servers that accept offline players. Servers that require an account will not let you in.",
                @"No hay ninguna cuenta de Microsoft conectada. Offline puedes jugar solo, en LAN y en servidores que aceptan offline. Los servidores que exigen cuenta no te dejarán entrar.")
            preferredStyle:UIAlertControllerStyleAlert];
        [ask addAction:[UIAlertAction actionWithTitle:CT(@"Entrar offline", @"Play offline", @"Entrar offline") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            confirmed = YES;
            if (none) chPlayOffline(self, nil, ^{ [self launchMinecraft:sender]; });
            else [self launchMinecraft:sender];
        }]];
        [ask addAction:[UIAlertAction actionWithTitle:CT(@"Entrar com a Microsoft", @"Sign in with Microsoft", @"Entrar con Microsoft") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            UIViewController *view = [(UINavigationController *)self.splitViewController.viewControllers[0] viewControllers][0];
            [view performSelector:@selector(selectAccount:) withObject:sender];
        }]];
        [ask addAction:[UIAlertAction actionWithTitle:CT(@"Cancelar", @"Cancel", @"Cancelar") style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ask animated:YES completion:nil];
        return;
    }

    [self setInteractionEnabled:NO forDownloading:YES];

    NSString *versionId = PLProfiles.current.selectedProfile[@"lastVersionId"];
    NSDictionary *object = [remoteVersionList filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"(id == %@)", versionId]].firstObject;
    if (!object) {
        object = @{
            @"id": versionId,
            @"type": @"custom"
        };
    }

    self.task = [MinecraftResourceDownloadTask new];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        __weak LauncherNavigationController *weakSelf = self;
        self.task.handleError = ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf setInteractionEnabled:YES forDownloading:YES];
                weakSelf.task = nil;
                weakSelf.progressVC = nil;
            });
        };
        [self.task downloadVersion:object];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.progressViewMain.observedProgress = self.task.progress;
            [self.task.progress addObserver:self
                forKeyPath:@"fractionCompleted"
                options:NSKeyValueObservingOptionInitial
                context:ProgressObserverContext];
        });
    });
}

- (void)performInstallOrShowDetails:(id)sender {
    if (self.task) {
        if (!self.progressVC) {
            UIViewController *vc = [[DownloadProgressViewController alloc] initWithTask:self.task];
            self.progressVC = [[UINavigationController alloc] initWithRootViewController:vc];
            self.progressVC.modalPresentationStyle = UIModalPresentationPopover;
        } else if (self.progressVC.popoverPresentationController._isDismissing) {
            // FIXME: stock bug? it crashes when users dismisses and presents this vc too fast
            // "UIPopoverPresentationController () should have a non-nil sourceView or barButtonItem set before the presentation occurs."
            return;
        }
        
        self.progressVC.popoverPresentationController.sourceView = sender;
        self.progressVC.popoverPresentationController.sourceRect = [sender bounds];
        [self presentViewController:self.progressVC animated:YES completion:nil];
    } else {
        [self launchMinecraft:sender];
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != ProgressObserverContext) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }

    // Calculate download speed and ETA
    static CGFloat lastMsTime;
    static NSUInteger lastSecTime, lastCompletedUnitCount;
    NSProgress *progress = self.task.textProgress;
    struct timeval tv;
    gettimeofday(&tv, NULL); 
    NSInteger completedUnitCount = self.task.progress.totalUnitCount * self.task.progress.fractionCompleted;
    progress.completedUnitCount = completedUnitCount;
    if (lastSecTime < tv.tv_sec) {
        CGFloat currentTime = tv.tv_sec + tv.tv_usec / 1000000.0;
        NSInteger throughput = (completedUnitCount - lastCompletedUnitCount) / (currentTime - lastMsTime);
        progress.throughput = @(throughput);
        progress.estimatedTimeRemaining = @((progress.totalUnitCount - completedUnitCount) / throughput);
        lastCompletedUnitCount = completedUnitCount;
        lastSecTime = tv.tv_sec;
        lastMsTime = currentTime;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        self.progressText.text = progress.localizedAdditionalDescription;

        if (!progress.finished) return;
        [self.progressVC dismissModalViewControllerAnimated:NO];

        self.progressViewMain.observedProgress = nil;
        if (self.task.metadata) {
            __block NSDictionary *metadata = self.task.metadata;
            [self invokeAfterJITEnabled:^{
                UIKit_launchMinecraftSurfaceVC(self.view.window, metadata);
            }];
        } else {
            [self reloadProfileList];
        }
        self.task = nil;
        [self setInteractionEnabled:YES forDownloading:YES];
    });
}

- (void)receiveNotification:(NSNotification *)notification {
    if (![notification.name isEqualToString:@"InstallModpack"]) {
        return;
    }
    [self setInteractionEnabled:NO forDownloading:YES];
    self.task = [MinecraftResourceDownloadTask new];
    NSDictionary *userInfo = notification.userInfo;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        __weak LauncherNavigationController *weakSelf = self;
        self.task.handleError = ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf setInteractionEnabled:YES forDownloading:YES];
                weakSelf.task = nil;
                weakSelf.progressVC = nil;
            });
        };
        [self.task downloadModpackFromAPI:notification.object detail:userInfo[@"detail"] atIndex:[userInfo[@"index"] unsignedLongValue]];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.progressViewMain.observedProgress = self.task.progress;
            [self.task.progress addObserver:self
                forKeyPath:@"fractionCompleted"
                options:NSKeyValueObservingOptionInitial
                context:ProgressObserverContext];
        });
    });
}

- (void)invokeAfterJITEnabled:(void(^)(void))handler {
    localVersionList = remoteVersionList = nil;
    BOOL hasTrollStoreJIT = getEntitlementValue(@"jb.pmap_cs.custom_trust");
    NSURL *enabler; // quem liga o JIT

    if (isJITEnabled(false)) {
        [ALTServerManager.sharedManager stopDiscovering];
        handler();
        return;
    } else if (hasTrollStoreJIT) {
        enabler = [NSURL URLWithString:[NSString stringWithFormat:@"apple-magnifier://enable-jit?bundle-id=%@", NSBundle.mainBundle.bundleIdentifier]];
        // Do not return, wait for TrollStore to enable JIT and jump back
    } else if (getPrefBool(@"debug.debug_skip_wait_jit")) {
        NSLog(@"Debug option skipped waiting for JIT. Java might not work.");
        handler();
        return;
    } else if (chJITBuiltIn() && (chJITPaired() || ![UIApplication.sharedApplication canOpenURL:[NSURL URLWithString:@"stikjit://"]])) {
        // Sem outro app. Quem ja usa o StikDebug e nunca pareou aqui continua com ele
        self.progressText.text = localize(@"launcher.wait_jit.title", nil);
        chJITEnable(self, handler, ^{ self.progressText.text = nil; });
        return;
    } else if (@available(iOS 17.4, *)) {
        NSString *scriptDataString = @"";
        if(DeviceHasJITFlags(JIT_FLAG_FORCE_MIRRORED | JIT_FLAG_HAS_TXM)) {
            NSData *scriptData = [NSData dataWithContentsOfFile:[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"UniversalJIT26.js"]];
            scriptDataString = [@"&script-data=" stringByAppendingString:[scriptData base64EncodedStringWithOptions:0]];
        }
        enabler = [NSURL URLWithString:[NSString stringWithFormat:@"stikjit://enable-jit?bundle-id=%@&pid=%d%@", NSBundle.mainBundle.bundleIdentifier, getpid(), scriptDataString]];
    } else {
        // Assuming 16.7-17.3.1. SideStore still lacks this URL scheme at the time of writing, so it only jumps to SideStore.
        enabler = [NSURL URLWithString:[NSString stringWithFormat:@"sidestore://sidejit-enable?pid=%d", getpid()]];
    }

    self.progressText.text = localize(@"launcher.wait_jit.title", nil);

    UIAlertController* alert = [UIAlertController alertControllerWithTitle:localize(@"launcher.wait_jit.title", nil)
        message:hasTrollStoreJIT ? localize(@"launcher.wait_jit_trollstore.message", nil) : localize(@"launcher.wait_jit.message", nil)
        preferredStyle:UIAlertControllerStyleAlert];
    __block BOOL canceled = NO;
    [alert addAction:[UIAlertAction actionWithTitle:CT(@"Cancelar", @"Cancel", @"Cancelar") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        canceled = YES;
        self.progressText.text = nil;
    }]];
    [self presentViewController:alert animated:YES completion:nil];
    [UIApplication.sharedApplication openURL:enabler options:@{} completionHandler:^(BOOL opened) {
        if (opened || hasTrollStoreJIT) return;
        // ninguem atendeu: o app que liga o JIT nao esta instalado. Espera o aviso acabar de aparecer para trocar por outro
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (canceled) return;
            canceled = YES;
            self.progressText.text = nil;
            [alert dismissViewControllerAnimated:YES completion:^{ [self offerJITApp:handler]; }];
        });
    }];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        while (!canceled && !isJITEnabled(false)) {
            // Perform check for every 200ms
            usleep(1000*200);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (canceled) return;
            canceled = YES;
            [alert dismissViewControllerAnimated:YES completion:handler];
        });
    });
}

- (void)offerJITApp:(void(^)(void))handler {
    BOOL stik = NO;
    if (@available(iOS 17.4, *)) stik = YES;
    NSString *name = stik ? @"StikDebug" : @"SideStore";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:CT(@"Falta o %@", @"%@ is missing", @"Falta %@"), name]
        message:[NSString stringWithFormat:CT(
            @"O Java só roda com o JIT, e a Apple só deixa outro app ligar isso. Instale e prepare o %@ uma vez. Depois, o Chaortic chama ele sozinho quando você tocar em Jogar.",
            @"Java only runs with JIT, and Apple only lets another app turn it on. Install and set up %@ once. After that, Chaortic calls it by itself when you tap Play.",
            @"Java solo funciona con JIT, y Apple solo deja que otra app lo active. Instala y prepara %@ una vez. Después, Chaortic lo llama solo cuando tocas Jugar."), name]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:CT(@"Baixar o %@", @"Get %@", @"Descargar %@"), name] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:stik ? @"https://github.com/StikDebug/StikDebug#download" : @"https://sidestore.io"] options:@{} completionHandler:nil];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:CT(@"Tentar de novo", @"Try again", @"Reintentar") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self invokeAfterJITEnabled:handler];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:CT(@"Cancelar", @"Cancel", @"Cancelar") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - UIPopoverPresentationControllerDelegate
- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:(UIPresentationController *)controller traitCollection:(UITraitCollection *)traitCollection {
    return UIModalPresentationNone;
}

#pragma mark - View controller UI mode

- (BOOL)prefersHomeIndicatorAutoHidden {
    return YES;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [sidebarViewController updateAccountInfo];
    // as páginas rolam até em cima das abas
    CGFloat panel = self.progressPanel.hidden ? 0 : 64, want = 64 + panel;
    if (self.additionalSafeAreaInsets.bottom != want) self.additionalSafeAreaInsets = UIEdgeInsetsMake(0, 0, want, 0);
    CGSize size = self.view.bounds.size;
    UIEdgeInsets safe = self.view.window ? self.view.window.safeAreaInsets : UIEdgeInsetsZero;
    CGFloat bottom = 64 + safe.bottom;
    self.tabs.frame = CGRectMake(0, size.height - bottom, size.width, bottom);
    self.progressPanel.frame = CGRectMake(0, size.height - bottom - panel, size.width, panel);
    CGFloat left = MAX(16, safe.left), right = size.width - MAX(16, safe.right), button = self.buttonInstall.hidden ? 0 : 104;
    self.progressViewMain.frame = CGRectMake(0, 0, size.width, 4);
    self.progressText.frame = CGRectMake(left, 8, right - left - button, 48);
    self.buttonInstall.frame = CGRectMake(right - 96, 8, 96, 48);
    [self.view bringSubviewToFront:self.progressPanel];
    [self.view bringSubviewToFront:self.tabs];
}

@end
