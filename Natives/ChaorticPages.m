#import <CommonCrypto/CommonDigest.h>
#import <sys/utsname.h>
#import "authenticator/BaseAuthenticator.h"
#import "ChaorticUI.h"
#import "LauncherMenuViewController.h"
#import "LauncherNavigationController.h"
#import "LauncherNewsViewController.h"
#import "LauncherPreferences.h"
#import "LauncherPreferencesViewController.h"
#import "LauncherProfileEditorViewController.h"
#import "PLProfiles.h"
#import "installer/ForgeInstallViewController.h"
#import "installer/ModpackInstallViewController.h"
#import "ios_uikit_bridge.h"
#import "utils.h"

#pragma mark - Instâncias

static NSString *gameDirOf(NSDictionary *profile) {
    return [NSString stringWithFormat:@"%s/%@", getenv("GAME_DIR"),
        [PLProfiles profile:(id)profile resolveKey:@"gameDir"]].stringByStandardizingPath;
}

static NSArray<NSString *> *profileNames(void) {
    return [[PLProfiles.current.profiles allKeys] sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

static NSString *shownName(NSString *name) {
    return [name isEqualToString:@"(Default)"] ? @"Minecraft" : name;
}

static NSString *versionOf(NSDictionary *profile) {
    NSString *v = profile[@"lastVersionId"] ?: @"";
    if ([v isEqualToString:@"latest-release"]) return getPrefObject(@"internal.latest_version.release") ?: v;
    if ([v isEqualToString:@"latest-snapshot"]) return getPrefObject(@"internal.latest_version.snapshot") ?: v;
    return v;
}

static NSString *loaderOf(NSDictionary *profile) {
    NSString *v = versionOf(profile).lowercaseString;
    for (NSString *l in @[@"neoforge", @"fabric", @"quilt", @"forge"]) if ([v containsString:l]) return l;
    return nil;
}

/// A versão do jogo por baixo do Fabric/Forge.
static NSString *minecraftOf(NSDictionary *profile) {
    NSString *v = versionOf(profile);
    if (!loaderOf(profile)) return v;
    NSString *path = [NSString stringWithFormat:@"%1$s/versions/%2$@/%2$@.json", getenv("GAME_DIR"), v];
    NSData *data = [NSData dataWithContentsOfFile:path];
    NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [json isKindOfClass:NSDictionary.class] && json[@"inheritsFrom"] ? json[@"inheritsFrom"] : v;
}

static NSString *createProfile(NSString *base, NSString *version) {
    NSString *name = base;
    for (int i = 2; PLProfiles.current.profiles[name]; i++) name = [NSString stringWithFormat:@"%@ (%d)", base, i];
    // cada instância tem a própria pasta: mundos e mods não se misturam
    NSMutableDictionary *p = @{@"name": name, @"lastVersionId": version,
        @"gameDir": [NSString stringWithFormat:@"./instancias/%@", name]}.mutableCopy;
    [NSFileManager.defaultManager createDirectoryAtPath:gameDirOf(p) withIntermediateDirectories:YES attributes:nil error:nil];
    PLProfiles.current.profiles[name] = p;
    PLProfiles.current.selectedProfileName = name;
    return name;
}

static void getJSON(NSString *url, void (^done)(id json, NSString *error)) {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    r.timeoutInterval = 30;
    [r setValue:@"RIP-SpeedOfLife/ChaorticLauncher-iOS" forHTTPHeaderField:@"User-Agent"];
    [[NSURLSession.sharedSession dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger code = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        id json = data && code == 200 ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil] : nil;
        NSString *why = json ? nil : error.localizedDescription ?: [NSString stringWithFormat:@"HTTP %ld", (long)code];
        dispatch_async(dispatch_get_main_queue(), ^{ done(json, why); });
    }] resume];
}

static UIStackView *rowOf(NSArray<UIView *> *views) {
    UIStackView *r = [[UIStackView alloc] initWithArrangedSubviews:views];
    r.spacing = 8;
    r.distribution = UIStackViewDistributionFillEqually;
    return r;
}

static UITextField *searchField(NSString *hint) {
    UITextField *t = [UITextField new];
    t.attributedPlaceholder = [[NSAttributedString alloc] initWithString:hint attributes:@{NSForegroundColorAttributeName: CH_MUTED}];
    t.textColor = CH_CREAM;
    t.backgroundColor = CH_CARD;
    t.layer.cornerRadius = 12;
    t.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 1)];
    t.leftViewMode = UITextFieldViewModeAlways;
    t.clearButtonMode = UITextFieldViewModeWhileEditing;
    t.autocorrectionType = UITextAutocorrectionTypeNo;
    t.autocapitalizationType = UITextAutocapitalizationTypeNone;
    t.returnKeyType = UIReturnKeySearch;
    [t.heightAnchor constraintEqualToConstant:48].active = YES;
    [t addAction:[UIAction actionWithHandler:^(UIAction *a) {
        [(UITextField *)a.sender resignFirstResponder];
    }] forControlEvents:UIControlEventEditingDidEndOnExit];
    return t;
}

static UISegmentedControl *segments(NSArray *names, NSInteger now, void (^pick)(NSInteger i)) {
    UISegmentedControl *s = [[UISegmentedControl alloc] initWithItems:names];
    s.selectedSegmentIndex = now;
    [s.heightAnchor constraintEqualToConstant:40].active = YES;
    [s addAction:[UIAction actionWithHandler:^(UIAction *a) {
        pick(((UISegmentedControl *)a.sender).selectedSegmentIndex);
    }] forControlEvents:UIControlEventValueChanged];
    return s;
}

static void sheet(UIViewController *vc, UIView *from, NSString *title, NSArray<NSString *> *items, BOOL danger, void (^pick)(NSInteger i)) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSInteger i = 0; i < (NSInteger)items.count; i++) {
        [a addAction:[UIAlertAction actionWithTitle:items[i] style:danger ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault
            handler:^(UIAlertAction *x) { pick(i); }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:CT(@"Cancelar", @"Cancel", @"Cancelar") style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = from;
    a.popoverPresentationController.sourceRect = from.bounds;
    [vc presentViewController:a animated:YES completion:nil];
}

/// O botão que troca a instância usada na Loja e em Otimizar.
static UIButton *instanceButton(ChaorticPage *page) {
    __weak ChaorticPage *weakPage = page;
    NSString *now = PLProfiles.current.selectedProfileName ?: @"";
    return chButton([NSString stringWithFormat:@"%@: %@ ▾", CT(@"Instância", @"Instance", @"Instancia"), shownName(now)], CH_CARD_H, CH_CREAM, ^(UIButton *b) {
        NSArray *names = profileNames();
        NSMutableArray *shown = [NSMutableArray new];
        for (NSString *n in names) [shown addObject:shownName(n)];
        sheet(weakPage, b, CT(@"Escolha a instância", @"Choose the instance", @"Elige la instancia"), shown, NO, ^(NSInteger i) {
            PLProfiles.current.selectedProfileName = names[i];
            [weakPage refresh];
        });
    });
}

#pragma mark - Mods de uma instância

@interface ChaorticModsViewController : ChaorticPage
@property(nonatomic) NSString *dir;
@end

@implementation ChaorticModsViewController
- (void)refresh {
    [self clear:self.body];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray *kinds = @[@"mods", @"resourcepacks", @"shaderpacks"];
    NSArray *titles = @[@"Mods", CT(@"Texturas", @"Textures", @"Texturas"), @"Shaders"];
    __weak ChaorticModsViewController *weakSelf = self;
    for (NSInteger i = 0; i < 3; i++) {
        NSString *folder = [self.dir stringByAppendingPathComponent:kinds[i]];
        NSArray<NSString *> *files = [[fm contentsOfDirectoryAtPath:folder error:nil] sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
        [self title:titles[i] in:self.body];
        NSInteger shown = 0;
        for (NSString *file in files) {
            if ([file hasPrefix:@"."]) continue;
            NSString *path = [folder stringByAppendingPathComponent:file];
            BOOL off = [file hasSuffix:@".disabled"];
            if (i == 0 && !off && ![file hasSuffix:@".jar"]) continue;
            shown++;
            UIStackView *k = [self cardIn:self.body];
            [k addArrangedSubview:chLabel(off ? file.stringByDeletingPathExtension : file, 15, off ? CH_MUTED : CH_CREAM, YES)];
            UIButton *del = chButton(CT(@"Apagar", @"Delete", @"Borrar"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
                sheet(weakSelf, b, file, @[CT(@"Apagar este arquivo", @"Delete this file", @"Borrar este archivo")], YES, ^(NSInteger x) {
                    [fm removeItemAtPath:path error:nil];
                    [weakSelf refresh];
                });
            });
            if (i != 0) {
                [k addArrangedSubview:del];
                continue;
            }
            UIButton *sw = chButton(off ? CT(@"Ligar", @"Turn on", @"Activar") : CT(@"Desligar", @"Turn off", @"Desactivar"),
                off ? CH_GOLD : CH_CARD_H, off ? CH_ON_GOLD : CH_CREAM, ^(UIButton *b) {
                NSString *to = off ? path.stringByDeletingPathExtension : [path stringByAppendingString:@".disabled"];
                NSError *e;
                if (![fm moveItemAtPath:path toPath:to error:&e]) showDialog(localize(@"Error", nil), e.localizedDescription);
                [weakSelf refresh];
            });
            [k addArrangedSubview:rowOf(@[sw, del])];
        }
        if (!shown) [self.body addArrangedSubview:chLabel(CT(@"Nada aqui ainda. Use a Loja para instalar.", @"Nothing here yet. Use the Store to install.",
            @"Aún no hay nada. Usa la Tienda para instalar."), 14, CH_MUTED, NO)];
    }
}
@end

#pragma mark - Jogar

@interface ChaorticHomeViewController : ChaorticPage
@end

#define CH_SITE @"https://rip-speedoflife.github.io/ChaorticLauncher/"
static NSString *newVersion; // a que saiu depois desta, se houver

static NSString *myVersion(void) {
    return NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"];
}

// So avisa, uma vez por abertura: quem baixa e a pessoa, no site. Nada sobre o aparelho e enviado
static void lookForUpdate(dispatch_block_t found) {
    static BOOL asked;
    if (asked || !getPrefBool(@"general.update_notice")) return;
    asked = YES;
    getJSON(CH_SITE @"versions.json", ^(id json, NSString *error) {
        id latest = [json isKindOfClass:NSDictionary.class] ? json[@"latest"] : nil;
        NSString *v = [latest isKindOfClass:NSDictionary.class] ? latest[@"ios"] : nil;
        if (![v isKindOfClass:NSString.class] || [v isEqual:getPrefObject(@"internal.update_skip")]) return;
        if ([v compare:myVersion() options:NSNumericSearch] != NSOrderedDescending) return;
        newVersion = v;
        found();
    });
}

// So o nick: um jogador, LAN e servidores que aceitam offline. A conta Microsoft salva continua la
void chPlayOffline(UIViewController *from, NSString *problem, dispatch_block_t done) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:CT(@"Jogar offline", @"Play offline", @"Jugar offline")
        message:problem ?: CT(@"Escolha um nick. Serve para um jogador, LAN e servidores que aceitam offline.",
            @"Choose a nickname. It works in singleplayer, LAN and servers that accept offline players.",
            @"Elige un nick. Sirve para un jugador, LAN y servidores que aceptan offline.") preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.placeholder = @"Nick";
        f.autocorrectionType = UITextAutocorrectionTypeNo;
        f.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    __weak UIAlertController *weakAlert = a;
    [a addAction:[UIAlertAction actionWithTitle:CT(@"Cancelar", @"Cancel", @"Cancelar") style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *nick = weakAlert.textFields.firstObject.text ?: @"";
        if (![nick rangeOfString:@"^[A-Za-z0-9_]{3,16}$" options:NSRegularExpressionSearch].length)
            return chPlayOffline(from, CT(@"Use de 3 a 16 letras sem acento, números ou _.", @"Use 3 to 16 unaccented letters, numbers or _.", @"Usa de 3 a 16 letras sin acento, números o _."), done);
        NSString *file = [NSString stringWithFormat:@"%s/accounts/%@.json", getenv("AME_HOME"), nick];
        if ([NSFileManager.defaultManager fileExistsAtPath:file] && parseJSONFromFile(file)[@"xboxGamertag"]) // nao apaga a conta Microsoft
            return chPlayOffline(from, CT(@"Esse nick já é da sua conta Microsoft. Escolha outro ou use Trocar conta.",
                @"That nickname already belongs to your Microsoft account. Choose another one or use Switch account.", @"Ese nick ya es de tu cuenta de Microsoft. Elige otro o usa Cambiar cuenta."), done);
        [[[LocalAuthenticator alloc] initWithInput:nick] loginWithCallback:^(id status, BOOL success) {
            setPrefObject(@"internal.selected_account", nick);
            [((UINavigationController *)from.splitViewController.viewControllers[0]).viewControllers[0] performSelector:@selector(updateAccountInfo)];
            [NSNotificationCenter.defaultCenter postNotificationName:@"ChaorticAccountChanged" object:nil];
            if (done) done();
        }];
    }]];
    [from presentViewController:a animated:YES completion:nil];
}

@implementation ChaorticHomeViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:@"ChaorticAccountChanged" object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:@"ChaorticVersionsLoaded" object:nil];
    __weak ChaorticHomeViewController *weakSelf = self;
    lookForUpdate(^{ [weakSelf refresh]; });
}

- (void)refresh {
    if (!self.isViewLoaded || !self.splitViewController) return;
    [self clear:self.body];
    __weak ChaorticHomeViewController *weakSelf = self;
    LauncherNavigationController *nav = (id)self.navigationController;

    UIImageView *logo = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"AppIcon-Light60x60"]];
    logo.layer.cornerRadius = 10;
    logo.clipsToBounds = YES;
    [logo.widthAnchor constraintEqualToConstant:56].active = YES;
    [logo.heightAnchor constraintEqualToConstant:56].active = YES;
    UIStackView *head = [[UIStackView alloc] initWithArrangedSubviews:@[logo, chLabel(@"Chaortic Launcher", 24, CH_CREAM, YES)]];
    head.spacing = 12;
    head.alignment = UIStackViewAlignmentCenter;
    [self.body addArrangedSubview:head];

    if (newVersion) {
        UIStackView *n = [self cardIn:self.body];
        [n addArrangedSubview:chLabel([NSString stringWithFormat:CT(@"Saiu a versão %@", @"Version %@ is out", @"Salió la versión %@"), newVersion], 17, CH_GOLD, YES)];
        [n addArrangedSubview:chLabel([NSString stringWithFormat:CT(@"Você usa a %@. Atualizar é opcional: instale por cima para não perder os mundos.",
            @"You have %@. Updating is optional: install it on top so you keep your worlds.",
            @"Tienes la %@. Actualizar es opcional: instálala encima para no perder los mundos."), myVersion()], 14, CH_CREAM, NO)];
        [n addArrangedSubview:rowOf(@[
            chButton(CT(@"Pular esta versão", @"Skip this version", @"Saltar esta versión"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
                setPrefObject(@"internal.update_skip", newVersion);
                newVersion = nil;
                [weakSelf refresh];
            }),
            chButton(CT(@"Baixar no site", @"Get it on the site", @"Descargar en el sitio"), CH_GOLD, CH_ON_GOLD, ^(UIButton *b) {
                [UIApplication.sharedApplication openURL:[NSURL URLWithString:CH_SITE @"#beta-ios"] options:@{} completionHandler:nil];
            })])];
    }

    [[self cardIn:self.body] addArrangedSubview:chLabel(CT(
        @"Versão de teste. Abre o Minecraft Java com ou sem mods. Se algo fechar, mande o registro em Ajustes.",
        @"Test version. Opens Minecraft Java with or without mods. If something closes, send the log in Settings.",
        @"Versión de prueba. Abre Minecraft Java con o sin mods. Si algo se cierra, envía el registro en Ajustes."), 15, CH_CREAM, NO)];

    [self title:CT(@"Jogador", @"Player", @"Jugador") in:self.body];
    UIStackView *k = [self cardIn:self.body];
    NSDictionary *acc = [BaseAuthenticator.current authData];
    NSString *who = acc[@"username"];
    [k addArrangedSubview:chLabel(who ? [who stringByReplacingOccurrencesOfString:@"Demo." withString:@""]
        : CT(@"Nenhuma conta", @"No account", @"Ninguna cuenta"), 18, CH_CREAM, YES)];
    if (!acc[@"xboxGamertag"]) [k addArrangedSubview:chLabel(CT(
        @"Offline: dá para jogar só com o nick, até sem internet, as versões já baixadas. Para baixar, entre uma vez com a conta Microsoft que tem o Minecraft Java. Se já tem o jogo no computador, use Versões > Importar do computador, sem conta.",
        @"Offline: play downloaded versions with just a nickname, even without internet. To download, sign in once with the Microsoft account that owns Minecraft Java. If you already have the game on a computer, use Versions > Import from computer, no account needed.",
        @"Offline: juega las versiones descargadas solo con el nick, incluso sin internet. Para descargar, entra una vez con la cuenta de Microsoft que tiene Minecraft Java. Si ya tienes el juego en una computadora, usa Versiones > Importar de la computadora, sin cuenta."), 13, CH_MUTED, NO)];
    UIButton *account = chButton(who ? CT(@"Trocar conta", @"Switch account", @"Cambiar cuenta") : CT(@"Entrar (online)", @"Sign in (online)", @"Entrar (online)"),
        who ? CH_CARD_H : CH_GOLD, who ? CH_CREAM : CH_ON_GOLD, ^(UIButton *b) {
        ChaorticHomeViewController *self = weakSelf;
        if (self) [sidebarViewController selectAccount:b];
    });
    account.tag = CHAORTIC_ACCOUNT_BUTTON;
    [k addArrangedSubview:rowOf(@[account, chButton(CT(@"Só o nick (offline)", @"Nickname only (offline)", @"Solo el nick (offline)"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
        if (weakSelf) chPlayOffline(weakSelf, nil, nil);
    })])];

    [self title:CT(@"Instâncias", @"Instances", @"Instancias") in:self.body];
    for (NSString *name in profileNames()) {
        NSMutableDictionary *p = PLProfiles.current.profiles[name];
        UIStackView *c = [self cardIn:self.body];
        [c addArrangedSubview:chLabel(shownName(name), 18, CH_CREAM, YES)];
        NSString *loader = loaderOf(p), *mc = minecraftOf(p);
        [c addArrangedSubview:chLabel(loader ? [NSString stringWithFormat:@"%@ · %@", mc, loader.capitalizedString] : mc, 14, CH_MUTED, NO)];
        [c addArrangedSubview:chButton(CT(@"Jogar", @"Play", @"Jugar"), CH_GOLD, CH_ON_GOLD, ^(UIButton *b) {
            [nav playProfile:name from:b];
        })];
        UIButton *mods = chButton(@"Mods", CH_CARD_H, CH_CREAM, ^(UIButton *b) {
            ChaorticModsViewController *vc = [ChaorticModsViewController new];
            vc.dir = gameDirOf(p);
            vc.title = shownName(name);
            [nav pushViewController:vc animated:YES];
        });
        UIButton *edit = chButton(CT(@"Editar", @"Edit", @"Editar"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
            LauncherProfileEditorViewController *vc = [LauncherProfileEditorViewController new];
            vc.profile = p;
            [weakSelf presentViewController:[[UINavigationController alloc] initWithRootViewController:vc] animated:YES completion:nil];
        });
        UIButton *more = chButton(CT(@"Tirar", @"Remove", @"Quitar"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
            if (PLProfiles.current.profiles.count < 2) {
                showDialog(name, CT(@"Precisa sobrar pelo menos uma instância.", @"At least one instance must remain.", @"Debe quedar al menos una instancia."));
                return;
            }
            sheet(weakSelf, b, CT(@"Sai só da lista: os mundos e mods ficam na pasta do app.", @"Only leaves the list: worlds and mods stay in the app's folder.",
                @"Solo sale de la lista: los mundos y mods quedan en la carpeta de la app."), @[CT(@"Tirar da lista", @"Remove from the list", @"Quitar de la lista")], YES, ^(NSInteger i) {
                [PLProfiles.current.profiles removeObjectForKey:name];
                if ([PLProfiles.current.selectedProfileName isEqualToString:name]) PLProfiles.current.selectedProfileName = profileNames().firstObject;
                else [PLProfiles.current save];
                [weakSelf refresh];
            });
        });
        [c addArrangedSubview:rowOf(@[mods, edit, more])];
    }
    [self.body addArrangedSubview:chButton(CT(@"+ Nova instância", @"+ New instance", @"+ Nueva instancia"), CH_ACCENT, UIColor.whiteColor, ^(UIButton *b) {
        [nav openTab:1];
    })];
    [self.body addArrangedSubview:chButton(CT(@"Versões antigas do launcher", @"Old launcher versions", @"Versiones antiguas del launcher"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:CH_SITE @"versions.html"] options:@{} completionHandler:nil];
    })];
    [self.body addArrangedSubview:chLabel(CT(@"Não é um produto oficial do Minecraft. Não é aprovado nem associado à Mojang ou à Microsoft.",
        @"Not an official Minecraft product. Not approved by or associated with Mojang or Microsoft.",
        @"No es un producto oficial de Minecraft. No está aprobado ni asociado con Mojang o Microsoft."), 12, CH_MUTED, NO)];
}
@end

#pragma mark - Versões

@interface ChaorticVersionsViewController : ChaorticPage
@property(nonatomic) UITextField *search;
@property(nonatomic) UIStackView *list;
@property(nonatomic) NSInteger loader, limit;
@property(nonatomic) BOOL all, busy;
@end

@implementation ChaorticVersionsViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.limit = 40;
    __weak ChaorticVersionsViewController *weakSelf = self;
    self.search = searchField(CT(@"Buscar versão...", @"Search version...", @"Buscar versión..."));
    [self.search addAction:[UIAction actionWithHandler:^(UIAction *a) {
        weakSelf.limit = 40;
        [weakSelf fill];
    }] forControlEvents:UIControlEventEditingChanged];
    [self.body addArrangedSubview:self.search];
    [self.body addArrangedSubview:segments(@[CT(@"Sem mods", @"No mods", @"Sin mods"), @"Fabric", @"Quilt"], 0, ^(NSInteger i) { weakSelf.loader = i; })];
    [self.body addArrangedSubview:rowOf(@[
        chButton(@"Forge / NeoForge", CH_CARD_H, CH_CREAM, ^(UIButton *b) { [weakSelf open:[ForgeInstallViewController new]]; }),
        chButton(@"Modpack", CH_CARD_H, CH_CREAM, ^(UIButton *b) { [weakSelf open:[ModpackInstallViewController new]]; })])];
    [self.body addArrangedSubview:chButton(CT(@"Importar do computador", @"Import from computer", @"Importar de la computadora"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
        if (weakSelf) chImportFromComputer(weakSelf, ^(NSArray<NSString *> *versions) { [weakSelf imported:versions]; });
    })];
    UISwitch *s = [UISwitch new];
    [s addAction:[UIAction actionWithHandler:^(UIAction *a) {
        weakSelf.all = ((UISwitch *)a.sender).isOn;
        [weakSelf fill];
    }] forControlEvents:UIControlEventValueChanged];
    UIStackView *r = [[UIStackView alloc] initWithArrangedSubviews:@[
        chLabel(CT(@"Mostrar snapshots e antigas", @"Show snapshots and old versions", @"Mostrar snapshots y antiguas"), 15, CH_CREAM, NO), s]];
    r.alignment = UIStackViewAlignmentCenter;
    [self.body addArrangedSubview:r];
    self.list = [UIStackView new];
    self.list.axis = UILayoutConstraintAxisVertical;
    self.list.spacing = 8;
    [self.body addArrangedSubview:self.list];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(fill) name:@"ChaorticVersionsLoaded" object:nil];
}

- (void)open:(UIViewController *)vc {
    [self presentViewController:[[UINavigationController alloc] initWithRootViewController:vc] animated:YES completion:nil];
}

- (void)refresh {
    // a lista é esvaziada quando o jogo (ou um instalador) abre
    if (remoteVersionList.count <= 2) [(LauncherNavigationController *)self.navigationController fetchRemoteVersionList];
    [self fill];
}

- (void)fill {
    [self clear:self.list];
    __weak ChaorticVersionsViewController *weakSelf = self;
    NSString *q = [self.search.text.lowercaseString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSInteger shown = 0;
    for (NSDictionary *v in remoteVersionList) {
        if (!v[@"url"]) continue;                       // "latest-release" não é uma versão
        NSString *vid = v[@"id"];
        if (!self.all && ![v[@"type"] isEqualToString:@"release"]) continue;
        if (q.length && ![vid.lowercaseString containsString:q]) continue;
        if (shown++ >= self.limit) break;
        UIStackView *k = [self cardIn:self.list];
        UIStackView *names = [[UIStackView alloc] initWithArrangedSubviews:@[chLabel(vid, 17, CH_CREAM, YES),
            chLabel([v[@"releaseTime"] length] >= 10 ? [v[@"releaseTime"] substringToIndex:10] : @"", 13, CH_MUTED, NO)]];
        names.axis = UILayoutConstraintAxisVertical;
        UIButton *make = chButton(CT(@"Criar", @"Create", @"Crear"), CH_ACCENT, UIColor.whiteColor, ^(UIButton *b) {
            [weakSelf create:vid button:b];
        });
        [make.widthAnchor constraintEqualToConstant:96].active = YES;
        UIStackView *r = [[UIStackView alloc] initWithArrangedSubviews:@[names, make]];
        r.alignment = UIStackViewAlignmentCenter;
        r.spacing = 8;
        [k addArrangedSubview:r];
    }
    if (!shown) [self.list addArrangedSubview:chLabel(remoteVersionList.count > 2
        ? CT(@"Nenhuma versão com esse nome.", @"No version with that name.", @"Ninguna versión con ese nombre.")
        : CT(@"Carregando as versões... Precisa de internet.", @"Loading versions... Internet is needed.", @"Cargando las versiones... Hace falta internet."), 15, CH_MUTED, NO)];
    if (shown > self.limit) [self.list addArrangedSubview:chButton(CT(@"Mostrar mais", @"Show more", @"Mostrar más"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
        weakSelf.limit += 60;
        [weakSelf fill];
    })];
}

- (void)created {
    [(LauncherNavigationController *)self.navigationController openTab:0];
}

- (void)imported:(NSArray<NSString *> *)versions {
    [(LauncherNavigationController *)self.navigationController fetchLocalVersionList];
    NSMutableSet *have = [NSMutableSet new];
    for (NSString *name in profileNames()) [have addObject:versionOf(PLProfiles.current.profiles[name])];
    for (NSString *v in versions) if (![have containsObject:v]) createProfile(v, v);
    [self created];
}

- (void)create:(NSString *)mc button:(UIButton *)b {
    if (self.busy) return;
    if (self.loader == 0) {
        createProfile(mc, mc);
        [self created];
        return;
    }
    BOOL quilt = self.loader == 2;
    NSString *name = quilt ? @"Quilt" : @"Fabric";
    NSString *api = quilt ? @"https://meta.quiltmc.org/v3/versions/loader" : @"https://meta.fabricmc.net/v2/versions/loader";
    self.busy = YES;
    b.enabled = NO;
    void (^fail)(NSString *) = ^(NSString *why) {
        self.busy = NO;
        b.enabled = YES;
        showDialog(name, why);
    };
    getJSON([NSString stringWithFormat:@"%@/%@", api, mc], ^(NSArray *loaders, NSString *error) {
        if (![loaders isKindOfClass:NSArray.class] || loaders.count == 0) {
            BOOL none = [loaders isKindOfClass:NSArray.class] || [error hasPrefix:@"HTTP 4"];
            fail(none ? [NSString stringWithFormat:CT(@"O %@ não tem versão para o %@.", @"%@ has no version for %@.", @"%@ no tiene versión para %@."), name, mc] : error);
            return;
        }
        NSString *lv = nil;
        for (NSDictionary *l in loaders) if (!lv && ![l[@"loader"][@"version"] containsString:@"beta"]) lv = l[@"loader"][@"version"];
        if (!lv) lv = loaders[0][@"loader"][@"version"];
        getJSON([NSString stringWithFormat:@"%@/%@/%@/profile/json", api, mc, lv], ^(NSDictionary *json, NSString *why) {
            NSString *vid = [json isKindOfClass:NSDictionary.class] ? json[@"id"] : nil;
            if (!vid.length || [vid containsString:@"/"]) {
                fail(why ?: @"json");
                return;
            }
            NSString *path = [NSString stringWithFormat:@"%1$s/versions/%2$@/%2$@.json", getenv("GAME_DIR"), vid];
            [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
            NSError *e = saveJSONToFile(json, path);
            if (e) {
                fail(e.localizedDescription);
                return;
            }
            self.busy = NO;
            b.enabled = YES;
            [(LauncherNavigationController *)self.navigationController fetchLocalVersionList];
            createProfile([NSString stringWithFormat:@"%@ %@", mc, name], vid);
            [self created];
        });
    });
}
@end

#pragma mark - Instalar do Modrinth

static NSString *installedPath(NSString *dir) {
    return [dir stringByAppendingPathComponent:@"chaortic-modrinth.json"];
}

static NSMutableDictionary *installedIn(NSString *dir) {
    NSData *d = [NSData dataWithContentsOfFile:installedPath(dir)];
    id j = d ? [NSJSONSerialization JSONObjectWithData:d options:NSJSONReadingMutableContainers error:nil] : nil;
    return [j isKindOfClass:NSMutableDictionary.class] ? j : [NSMutableDictionary new];
}

static BOOL hasProject(NSString *dir, NSString *pid) {
    NSString *file = installedIn(dir)[pid];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *path = file ? [dir stringByAppendingPathComponent:file] : nil;
    return path && ([fm fileExistsAtPath:path] || [fm fileExistsAtPath:[path stringByAppendingString:@".disabled"]]);
}

static NSString *sha1Of(NSData *d) {
    unsigned char h[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(d.bytes, (CC_LONG)d.length, h);
    NSMutableString *s = [NSMutableString new];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) [s appendFormat:@"%02x", h[i]];
    return s;
}

static NSString *escaped(NSString *s) {
    NSMutableCharacterSet *ok = NSCharacterSet.alphanumericCharacterSet.mutableCopy;
    [ok addCharactersInString:@"-._~"];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:ok];
}

/// Instala um projeto e tudo de que ele precisa, um de cada vez. queue: ids de projeto.
static void installQueue(NSMutableArray<NSString *> *queue, NSMutableSet *seen, NSString *dir, NSString *mc, NSString *loader, NSString *folder, void (^done)(NSString *error)) {
    NSString *pid = nil;
    while (queue.count && !pid) {
        pid = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if ([seen containsObject:pid] || hasProject(dir, pid)) pid = nil;
    }
    if (!pid) {
        done(nil);
        return;
    }
    [seen addObject:pid];
    NSMutableString *url = [NSMutableString stringWithFormat:@"https://api.modrinth.com/v2/project/%@/version?game_versions=%@", escaped(pid),
        escaped([NSString stringWithFormat:@"[\"%@\"]", mc])];
    if ([folder isEqualToString:@"mods"]) [url appendFormat:@"&loaders=%@",
        escaped([loader isEqualToString:@"quilt"] ? @"[\"quilt\",\"fabric\"]" : [NSString stringWithFormat:@"[\"%@\"]", loader])];
    getJSON(url, ^(NSArray *versions, NSString *error) {
        if (![versions isKindOfClass:NSArray.class]) {
            done(error ?: @"json");
            return;
        }
        NSDictionary *v = versions.firstObject;
        NSDictionary *file = [v[@"files"] firstObject];
        for (NSDictionary *f in v[@"files"]) if ([f[@"primary"] boolValue]) file = f;
        NSURL *from = file ? [NSURL URLWithString:file[@"url"]] : nil;
        NSString *name = [file[@"filename"] lastPathComponent];
        if (!from || !name.length || ![from.host isEqualToString:@"cdn.modrinth.com"] || ![from.scheme isEqualToString:@"https"]) {
            done([NSString stringWithFormat:CT(@"Não há arquivo para o Minecraft %@.", @"There is no file for Minecraft %@.", @"No hay archivo para Minecraft %@."), mc]);
            return;
        }
        for (NSDictionary *d in v[@"dependencies"]) {
            id need = d[@"project_id"];
            if ([d[@"dependency_type"] isEqual:@"required"] && [need isKindOfClass:NSString.class]) [queue addObject:need];
        }
        [[NSURLSession.sharedSession dataTaskWithURL:from completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
            NSString *why = e.localizedDescription;
            NSString *sha = file[@"hashes"][@"sha1"];
            if (!why && (!data.length || (sha && ![sha1Of(data) isEqualToString:sha.lowercaseString])))
                why = CT(@"O arquivo veio com defeito. Tente de novo.", @"The file arrived damaged. Try again.", @"El archivo llegó dañado. Inténtalo de nuevo.");
            if (!why) {
                NSString *to = [dir stringByAppendingPathComponent:folder];
                [NSFileManager.defaultManager createDirectoryAtPath:to withIntermediateDirectories:YES attributes:nil error:nil];
                NSError *w;
                if (![data writeToFile:[to stringByAppendingPathComponent:name] options:NSDataWritingAtomic error:&w]) why = w.localizedDescription;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (why) {
                    done(why);
                    return;
                }
                NSMutableDictionary *all = installedIn(dir);
                // a busca pode ter vindo pelo apelido ("sodium"): guarda os dois nomes
                all[pid] = all[v[@"project_id"] ?: pid] = [folder stringByAppendingPathComponent:name];
                saveJSONToFile(all, installedPath(dir));
                installQueue(queue, seen, dir, mc, loader, folder, done);
            });
        }] resume];
    });
}

#pragma mark - Loja

@interface ChaorticStoreViewController : ChaorticPage
@property(nonatomic) UITextField *search;
@property(nonatomic) UIStackView *list, *top;
@property(nonatomic) NSInteger kind, token;
@property(nonatomic) NSMutableArray<NSDictionary *> *hits;
@property(nonatomic) NSInteger total;
@property(nonatomic) NSString *status;
@property(nonatomic) BOOL busy;
@end

@implementation ChaorticStoreViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.hits = [NSMutableArray new];
    __weak ChaorticStoreViewController *weakSelf = self;
    self.top = [UIStackView new];
    self.top.axis = UILayoutConstraintAxisVertical;
    [self.body addArrangedSubview:self.top];
    [self.body addArrangedSubview:segments(@[@"Mods", CT(@"Texturas", @"Textures", @"Texturas"), @"Shaders"], 0, ^(NSInteger i) {
        weakSelf.kind = i;
        [weakSelf searchStore:NO];
    })];
    self.search = searchField(CT(@"Buscar no Modrinth...", @"Search Modrinth...", @"Buscar en Modrinth..."));
    [self.search addAction:[UIAction actionWithHandler:^(UIAction *a) { [weakSelf searchStore:NO]; }] forControlEvents:UIControlEventEditingDidEndOnExit];
    [self.body addArrangedSubview:self.search];
    self.list = [UIStackView new];
    self.list.axis = UILayoutConstraintAxisVertical;
    self.list.spacing = 8;
    [self.body addArrangedSubview:self.list];
}

- (NSDictionary *)profile {
    return PLProfiles.current.selectedProfile;
}

- (NSString *)folder {
    return @[@"mods", @"resourcepacks", @"shaderpacks"][self.kind];
}

- (void)refresh {
    [self clear:self.top];
    [self.top addArrangedSubview:instanceButton(self)];
    [self searchStore:NO];
}

- (void)searchStore:(BOOL)more {
    NSInteger token = ++self.token;
    if (!more) {
        [self.hits removeAllObjects];
        self.total = 0;
    }
    if (self.kind == 0 && !loaderOf(self.profile)) {
        self.status = CT(@"Esta instância não tem mods. Crie uma com Fabric ou Quilt em Versões, ou instale o Forge.",
            @"This instance has no mod loader. Create one with Fabric or Quilt in Versions, or install Forge.",
            @"Esta instancia no usa mods. Crea una con Fabric o Quilt en Versiones, o instala Forge.");
        [self fill];
        return;
    }
    self.status = CT(@"Procurando...", @"Searching...", @"Buscando...");
    [self fill];
    NSString *loader = loaderOf(self.profile);
    NSMutableString *facets = [NSMutableString stringWithFormat:@"[[\"project_type:%@\"],[\"versions:%@\"]",
        @[@"mod", @"resourcepack", @"shader"][self.kind], minecraftOf(self.profile)];
    if (self.kind == 0) {
        [facets appendString:[loader isEqualToString:@"quilt"] ? @",[\"categories:quilt\",\"categories:fabric\"]"
            : [NSString stringWithFormat:@",[\"categories:%@\"]", loader]];
        [facets appendString:@",[\"client_side:required\",\"client_side:optional\"]"];
    }
    [facets appendString:@"]"];
    NSString *url = [NSString stringWithFormat:@"https://api.modrinth.com/v2/search?limit=20&offset=%lu&index=%@&query=%@&facets=%@",
        (unsigned long)self.hits.count, self.search.text.length ? @"relevance" : @"downloads", escaped(self.search.text ?: @""), escaped(facets)];
    getJSON(url, ^(NSDictionary *json, NSString *error) {
        if (token != self.token) return;
        if ([json isKindOfClass:NSDictionary.class]) {
            [self.hits addObjectsFromArray:json[@"hits"] ?: @[]];
            self.total = [json[@"total_hits"] integerValue];
            self.status = self.hits.count ? nil : CT(@"Nada encontrado para esta versão.", @"Nothing found for this version.", @"Nada encontrado para esta versión.");
        } else {
            self.status = error;
        }
        [self fill];
    });
}

- (void)fill {
    [self clear:self.list];
    __weak ChaorticStoreViewController *weakSelf = self;
    NSString *dir = gameDirOf(self.profile);
    for (NSDictionary *h in self.hits) {
        UIStackView *k = [self cardIn:self.list];
        UIImageView *icon = [UIImageView new];
        icon.backgroundColor = CH_CARD_H;
        icon.layer.cornerRadius = 8;
        icon.clipsToBounds = YES;
        [icon.widthAnchor constraintEqualToConstant:48].active = YES;
        [icon.heightAnchor constraintEqualToConstant:48].active = YES;
        [self icon:h[@"icon_url"] into:icon];
        UIStackView *names = [[UIStackView alloc] initWithArrangedSubviews:@[chLabel([h[@"title"] description], 16, CH_CREAM, YES),
            chLabel([h[@"author"] description], 12, CH_MUTED, NO)]];
        names.axis = UILayoutConstraintAxisVertical;
        UIStackView *r = [[UIStackView alloc] initWithArrangedSubviews:@[icon, names]];
        r.spacing = 10;
        r.alignment = UIStackViewAlignmentCenter;
        [k addArrangedSubview:r];
        UILabel *about = chLabel([h[@"description"] description], 13, CH_MUTED, NO);
        about.numberOfLines = 3;
        [k addArrangedSubview:about];
        NSString *pid = h[@"project_id"];
        BOOL has = hasProject(dir, pid);
        UIButton *b = chButton(has ? CT(@"Instalado", @"Installed", @"Instalado") : CT(@"Instalar", @"Install", @"Instalar"),
            has ? CH_CARD_H : CH_GOLD, has ? CH_CREAM : CH_ON_GOLD, ^(UIButton *b) { [weakSelf install:pid button:b]; });
        b.enabled = !has;
        [k addArrangedSubview:b];
    }
    if (self.status) [self.list addArrangedSubview:chLabel(self.status, 15, CH_MUTED, NO)];
    else if ((NSInteger)self.hits.count < self.total) [self.list addArrangedSubview:chButton(CT(@"Mais resultados", @"More results", @"Más resultados"),
        CH_CARD_H, CH_CREAM, ^(UIButton *b) { [weakSelf searchStore:YES]; })];
}

- (void)icon:(id)address into:(UIImageView *)view {
    NSURL *url = [address isKindOfClass:NSString.class] ? [NSURL URLWithString:address] : nil;
    if (![url.host isEqualToString:@"cdn.modrinth.com"]) return;
    __weak UIImageView *weak = view;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        UIImage *image = data ? [UIImage imageWithData:data] : nil;
        if (image) dispatch_async(dispatch_get_main_queue(), ^{ weak.image = image; });
    }] resume];
}

- (void)install:(NSString *)pid button:(UIButton *)b {
    if (self.busy) return;
    self.busy = YES;
    b.enabled = NO;
    [b setTitle:CT(@"Instalando...", @"Installing...", @"Instalando...") forState:UIControlStateNormal];
    installQueue(@[pid].mutableCopy, [NSMutableSet new], gameDirOf(self.profile), minecraftOf(self.profile), loaderOf(self.profile), self.folder, ^(NSString *error) {
        self.busy = NO;
        if (error) showDialog(localize(@"Error", nil), error);
        [self fill];
    });
}
@end

#pragma mark - Otimizar

@interface ChaorticBoostViewController : ChaorticPage
@property(nonatomic) BOOL busy;
@end

@implementation ChaorticBoostViewController
- (NSString *)options {
    return [gameDirOf(PLProfiles.current.selectedProfile) stringByAppendingPathComponent:@"options.txt"];
}

- (void)apply:(NSDictionary<NSString *, NSString *> *)want resolution:(int)resolution {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *path = self.options, *old = [path stringByAppendingString:@".antes"];
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    if (!text) {
        showDialog(CT(@"Otimizar", @"Optimize", @"Optimizar"), CT(@"Abra esta instância uma vez antes. Ela já começa com o vídeo leve.",
            @"Open this instance once first. It already starts with light video settings.", @"Abre esta instancia una vez antes. Ya empieza con el vídeo ligero."));
        return;
    }
    if (![fm fileExistsAtPath:old]) [fm copyItemAtPath:path toPath:old error:nil];
    NSMutableArray<NSString *> *lines = [text componentsSeparatedByString:@"\n"].mutableCopy;
    for (NSUInteger i = 0; i < lines.count; i++) {
        NSRange c = [lines[i] rangeOfString:@":"];
        if (c.location == NSNotFound) continue;
        NSString *key = [lines[i] substringToIndex:c.location], *now = [lines[i] substringFromIndex:c.location + 1], *v = want[key];
        // só troca número por número e sim/não por sim/não: o formato muda de versão para versão
        BOOL number = now.length && [now rangeOfString:@"^-?[0-9.]+$" options:NSRegularExpressionSearch].location != NSNotFound;
        BOOL flag = [now isEqualToString:@"true"] || [now isEqualToString:@"false"];
        if (v && (flag ? [v isEqualToString:@"true"] || [v isEqualToString:@"false"] : number && ![v isEqualToString:@"false"] && ![v isEqualToString:@"true"]))
            lines[i] = [NSString stringWithFormat:@"%@:%@", key, v];
    }
    NSError *e;
    [[lines componentsJoinedByString:@"\n"] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&e];
    setPrefInt(@"video.resolution", resolution);
    showDialog(CT(@"Otimizar", @"Optimize", @"Optimizar"), e ? e.localizedDescription : CT(@"Pronto. Vale na próxima vez que abrir o jogo.",
        @"Done. It applies next time you open the game.", @"Listo. Vale la próxima vez que abras el juego."));
    [self refresh];
}

- (void)refresh {
    [self clear:self.body];
    __weak ChaorticBoostViewController *weakSelf = self;
    [self title:CT(@"Otimizar", @"Optimize", @"Optimizar") in:self.body];
    [self.body addArrangedSubview:instanceButton(self)];

    UIStackView *k = [self cardIn:self.body];
    [k addArrangedSubview:chLabel(CT(@"Mais FPS", @"More FPS", @"Más FPS"), 17, CH_CREAM, YES)];
    [k addArrangedSubview:chLabel(CT(@"Tudo no mínimo e imagem a 60%: fica simples, mas é o mais leve.", @"Everything at minimum and 60% image: looks simple, but is the lightest.",
        @"Todo al mínimo e imagen al 60%: se ve simple, pero es lo más ligero."), 13, CH_MUTED, NO)];
    [k addArrangedSubview:chButton(CT(@"Usar", @"Use", @"Usar"), CH_GOLD, CH_ON_GOLD, ^(UIButton *b) {
        [weakSelf apply:@{@"renderDistance": @"4", @"simulationDistance": @"5", @"mipmapLevels": @"0", @"biomeBlendRadius": @"0", @"particles": @"2",
            @"graphicsMode": @"0", @"fancyGraphics": @"false", @"entityShadows": @"false", @"entityDistanceScaling": @"0.5", @"renderClouds": @"false"} resolution:60];
    })];

    k = [self cardIn:self.body];
    [k addArrangedSubview:chLabel(CT(@"Equilibrado", @"Balanced", @"Equilibrado"), 17, CH_CREAM, YES)];
    [k addArrangedSubview:chLabel(CT(@"Mantém a cara do jogo, com a imagem a 85%.", @"Keeps the look of the game, with 85% image.", @"Mantiene el aspecto del juego, con imagen al 85%."), 13, CH_MUTED, NO)];
    [k addArrangedSubview:chButton(CT(@"Usar", @"Use", @"Usar"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
        [weakSelf apply:@{@"renderDistance": @"8", @"simulationDistance": @"6", @"mipmapLevels": @"2", @"biomeBlendRadius": @"1", @"particles": @"1",
            @"entityShadows": @"false", @"entityDistanceScaling": @"0.75"} resolution:85];
    })];

    NSString *old = [self.options stringByAppendingString:@".antes"];
    if ([NSFileManager.defaultManager fileExistsAtPath:old]) {
        [self.body addArrangedSubview:chButton(CT(@"Voltar o vídeo como era", @"Restore the previous video settings", @"Volver el vídeo como estaba"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
            NSFileManager *fm = NSFileManager.defaultManager;
            NSString *now = weakSelf.options;
            NSData *data = [NSData dataWithContentsOfFile:old];
            if (data.length && [data writeToFile:now atomically:YES]) [fm removeItemAtPath:old error:nil];
            setPrefInt(@"video.resolution", 100);
            [weakSelf refresh];
        })];
    }

    NSDictionary *p = PLProfiles.current.selectedProfile;
    NSString *loader = loaderOf(p), *dir = gameDirOf(p);
    k = [self cardIn:self.body];
    [k addArrangedSubview:chLabel(CT(@"Mods que deixam mais leve", @"Mods that make it lighter", @"Mods que lo aligeran"), 17, CH_CREAM, YES)];
    [k addArrangedSubview:chLabel(@"Lithium + FerriteCore", 13, CH_MUTED, NO)];
    BOOL has = hasProject(dir, @"lithium") && hasProject(dir, @"ferrite-core");
    UIButton *b = chButton(!loader ? CT(@"Precisa de Fabric, Quilt ou Forge", @"Needs Fabric, Quilt or Forge", @"Necesita Fabric, Quilt o Forge")
        : has ? CT(@"Instalado", @"Installed", @"Instalado") : CT(@"Instalar", @"Install", @"Instalar"),
        loader && !has ? CH_GOLD : CH_CARD_H, loader && !has ? CH_ON_GOLD : CH_MUTED, ^(UIButton *b) {
        ChaorticBoostViewController *me = weakSelf;
        if (!me || me.busy) return;
        me.busy = YES;
        b.enabled = NO;
        installQueue(@[@"lithium", @"ferrite-core"].mutableCopy, [NSMutableSet new], dir, minecraftOf(p), loader, @"mods", ^(NSString *error) {
            me.busy = NO;
            if (error) showDialog(localize(@"Error", nil), error);
            [me refresh];
        });
    });
    b.enabled = loader && !has;
    [k addArrangedSubview:b];
}
@end

#pragma mark - Ajustes

@interface ChaorticSettingsViewController : ChaorticPage
@end

@implementation ChaorticSettingsViewController
- (void)refresh {
    [self clear:self.body];
    __weak ChaorticSettingsViewController *weakSelf = self;
    LauncherNavigationController *nav = (id)self.navigationController;
    [self title:CT(@"Ajustes", @"Settings", @"Ajustes") in:self.body];
    UIStackView *k = [self cardIn:self.body];
    [k addArrangedSubview:chButton(CT(@"Vídeo, controles e Java", @"Video, controls and Java", @"Vídeo, controles y Java"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
        [nav pushViewController:[LauncherPreferencesViewController new] animated:YES];
    })];
    [k addArrangedSubview:chButton(CT(@"Botões na tela", @"On-screen buttons", @"Botones en pantalla"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
        [nav performSelector:@selector(enterCustomControls)];
    })];
    [k addArrangedSubview:chButton(CT(@"Abrir um arquivo .jar", @"Open a .jar file", @"Abrir un archivo .jar"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
        [nav performSelector:@selector(enterModInstaller)];
    })];
    [k addArrangedSubview:chButton(CT(@"Novidades", @"News", @"Novedades"), CH_CARD_H, CH_CREAM, ^(UIButton *b) {
        [nav pushViewController:[LauncherNewsViewController new] animated:YES];
    })];

    [self title:CT(@"Aparelho", @"Device", @"Dispositivo") in:self.body];
    k = [self cardIn:self.body];
    UIDevice *d = UIDevice.currentDevice;
    [k addArrangedSubview:chLabel([NSString stringWithFormat:@"%@ · %@ %@", d.model, d.systemName, d.systemVersion], 15, CH_CREAM, NO)];
    [k addArrangedSubview:chLabel([NSString stringWithFormat:CT(@"Memória: %.1f GB", @"Memory: %.1f GB", @"Memoria: %.1f GB"),
        NSProcessInfo.processInfo.physicalMemory / 1073741824.0], 15, CH_CREAM, NO)];
    [k addArrangedSubview:chLabel(isJITEnabled(false) ? CT(@"JIT: ligado", @"JIT: on", @"JIT: activado")
        : CT(@"JIT: desligado. Ele liga quando você toca em Jogar.", @"JIT: off. It turns on when you tap Play.",
             @"JIT: desactivado. Se activa cuando tocas Jugar."), 15, CH_CREAM, NO)];

    [self title:CT(@"Algo deu errado?", @"Something went wrong?", @"¿Algo salió mal?") in:self.body];
    // Abre o relato no site com modelo e versoes prontos. O que vem depois do # nao e enviado ao site
    [self.body addArrangedSubview:chButton(CT(@"Contar como foi", @"Tell us how it ran", @"Contar cómo fue"), CH_GOLD, CH_ON_GOLD, ^(UIButton *b) {
        struct utsname u;
        uname(&u);
        NSURLComponents *c = [NSURLComponents new];
        c.queryItems = @[[NSURLQueryItem queryItemWithName:@"device" value:@(u.machine)],
            [NSURLQueryItem queryItemWithName:@"ios" value:UIDevice.currentDevice.systemVersion],
            [NSURLQueryItem queryItemWithName:@"app" value:myVersion()],
            [NSURLQueryItem queryItemWithName:@"lang" value:CT(@"pt", @"en", @"es")]];
        NSString *url = [NSString stringWithFormat:@"%@ios-report.html#%@", CH_SITE, c.percentEncodedQuery];
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:url] options:@{} completionHandler:nil];
    })];
    [self.body addArrangedSubview:chButton(CT(@"Mandar registro", @"Send log", @"Enviar registro"), CH_ACCENT, UIColor.whiteColor, ^(UIButton *b) {
        NSMutableArray *files = [NSMutableArray new];
        for (NSString *name in @[@"latestlog.old.txt", @"latestlog.txt"]) {
            NSString *path = [NSString stringWithFormat:@"%s/%@", getenv("AME_HOME"), name];
            if ([NSFileManager.defaultManager fileExistsAtPath:path]) [files addObject:[NSURL fileURLWithPath:path]];
        }
        UIActivityViewController *a = [[UIActivityViewController alloc] initWithActivityItems:files applicationActivities:nil];
        a.popoverPresentationController.sourceView = b;
        a.popoverPresentationController.sourceRect = b.bounds;
        [weakSelf presentViewController:a animated:YES completion:nil];
    })];
    [self.body addArrangedSubview:chLabel(CT(@"O registro pode mostrar o seu nick. Feito com base no Amethyst, da Angel Aura. Código aberto, licença GPLv3.",
        @"The log may show your nickname. Based on Amethyst by Angel Aura. Open source, GPLv3 license.",
        @"El registro puede mostrar tu nick. Basado en Amethyst, de Angel Aura. Código abierto, licencia GPLv3."), 12, CH_MUTED, NO)];
}
@end

NSArray<UIViewController *> *ChaorticTabPages(void) {
    return @[[ChaorticHomeViewController new], [ChaorticVersionsViewController new], [ChaorticStoreViewController new],
        [ChaorticBoostViewController new], [ChaorticSettingsViewController new]];
}
