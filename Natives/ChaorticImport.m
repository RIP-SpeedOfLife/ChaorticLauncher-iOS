// Traz o Minecraft que a pessoa ja tem no computador: as pastas versions, libraries e assets do launcher oficial,
// em um .zip ou soltas. Nada do jogo e baixado aqui e nenhuma conta e pedida.
#import <CommonCrypto/CommonDigest.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "UnzipKit.h"
#import "ChaorticUI.h"
#import "ios_uikit_bridge.h"
#import "utils.h"

// Onde um arquivo do .minecraft fica aqui, ou nil se nao e do jogo (mundos, contas, mods e o resto ficam de fora)
static NSString *gamePath(NSString *path) {
    NSArray<NSString *> *all = [[path stringByReplacingOccurrencesOfString:@"\\" withString:@"/"] componentsSeparatedByString:@"/"];
    if ([all containsObject:@".."] || [all containsObject:@"__MACOSX"] || [all.lastObject hasPrefix:@"."]) return nil;
    NSUInteger i = [all indexOfObjectPassingTest:^BOOL(NSString *c, NSUInteger n, BOOL *stop) {
        return [@[@"versions", @"libraries", @"assets"] containsObject:c];
    }];
    if (i == NSNotFound) return nil;
    NSArray<NSString *> *c = [all subarrayWithRange:NSMakeRange(i, all.count - i)];
    NSString *last = c.lastObject, *kind = last.pathExtension.lowercaseString;
    BOOL ok = NO;
    if ([c[0] isEqualToString:@"versions"]) {
        ok = c.count == 3 && [last.stringByDeletingPathExtension isEqualToString:c[1]] && [@[@"json", @"jar"] containsObject:kind];
    } else if ([c[0] isEqualToString:@"libraries"]) {
        ok = c.count > 3 && [kind isEqualToString:@"jar"] && ![last containsString:@"natives-"];
    } else if (c.count == 3 && [c[1] isEqualToString:@"indexes"]) {
        ok = [kind isEqualToString:@"json"];
    } else if (c.count == 4 && [c[1] isEqualToString:@"objects"]) {
        ok = last.length == 40 && [last hasPrefix:c[2]];
    }
    return ok ? [c componentsJoinedByString:@"/"] : nil;
}

static NSString *sha1OfFile(NSString *path) {
    NSInputStream *in = [NSInputStream inputStreamWithFileAtPath:path];
    [in open];
    CC_SHA1_CTX ctx;
    CC_SHA1_Init(&ctx);
    uint8_t buffer[65536], digest[CC_SHA1_DIGEST_LENGTH];
    NSInteger n;
    while ((n = [in read:buffer maxLength:sizeof buffer]) > 0) CC_SHA1_Update(&ctx, buffer, (CC_LONG)n);
    [in close];
    CC_SHA1_Final(digest, &ctx);
    NSMutableString *hex = [NSMutableString new];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

// O que falta para esta versao abrir; nil quando esta completa
static NSString *missingIn(NSString *game, NSString *version, NSDictionary *json) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *jar = [NSString stringWithFormat:@"%1$@/versions/%2$@/%2$@.jar", game, version];
    if (![fm fileExistsAtPath:jar]) return [NSString stringWithFormat:@"versions/%1$@/%1$@.jar", version];
    NSString *sha = json[@"downloads"][@"client"][@"sha1"];
    if (sha && ![sha isEqualToString:sha1OfFile(jar)]) {
        return [NSString stringWithFormat:CT(@"o %@.jar original (esse está alterado ou incompleto)", @"the original %@.jar (this one is modified or incomplete)", @"el %@.jar original (ese está modificado o incompleto)"), version];
    }
    for (NSDictionary *library in json[@"libraries"]) {
        NSString *path = library[@"downloads"][@"artifact"][@"path"];
        if ([library[@"name"] hasPrefix:@"com.mojang:"] && path && ![path containsString:@"natives-"] &&
            ![fm fileExistsAtPath:[NSString stringWithFormat:@"%@/libraries/%@", game, path]]) return [@"libraries/" stringByAppendingString:path];
    }
    NSString *index = json[@"assetIndex"][@"id"];
    if (!index) return nil;
    NSString *name = [NSString stringWithFormat:@"assets/indexes/%@.json", index];
    NSDictionary *assets = parseJSONFromFile([game stringByAppendingPathComponent:name]);
    if (![assets[@"objects"] isKindOfClass:NSDictionary.class]) return name;
    BOOL loose = [assets[@"map_to_resources"] boolValue]; // ate a 1.5 o jogo le os sons fora de assets
    NSUInteger missing = 0;
    for (NSString *asset in assets[@"objects"]) {
        NSString *hash = assets[@"objects"][asset][@"hash"];
        if (hash.length != 40 || [asset hasSuffix:@"/minecraft.icns"]) continue;
        NSString *from = [NSString stringWithFormat:@"%@/assets/objects/%@/%@", game, [hash substringToIndex:2], hash];
        if (![fm fileExistsAtPath:from]) {
            missing++;
        } else if (loose && ![asset containsString:@".."]) {
            NSString *to = [NSString stringWithFormat:@"%@/resources/%@", game, asset];
            [fm createDirectoryAtPath:to.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
            [fm copyItemAtPath:from toPath:to error:nil];
        }
    }
    return missing ? [NSString stringWithFormat:CT(@"%lu arquivos de assets", @"%lu files from assets", @"%lu archivos de assets"), (unsigned long)missing] : nil;
}

NSArray<NSString *> *chImportGame(NSURL *source, void (^progress)(double part), NSString **message) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *game = @(getenv("GAME_DIR"));
    NSMutableSet<NSString *> *versions = [NSMutableSet new];
    __block NSError *error = nil;
    __block unsigned long long total = 0, done = 0;
    __block NSUInteger files = 0;
    BOOL folder = NO;
    [fm fileExistsAtPath:source.path isDirectory:&folder];

    // devolve NO quando nao deu para gravar
    BOOL (^bring)(NSString *, unsigned long long, BOOL (^)(NSString *)) = ^BOOL(NSString *path, unsigned long long size, BOOL (^write)(NSString *)) {
        NSString *to = [game stringByAppendingPathComponent:path];
        NSArray<NSString *> *parts = path.pathComponents;
        if ([parts[0] isEqualToString:@"versions"]) [versions addObject:parts[1]];
        BOOL same = [fm fileExistsAtPath:to] && [fm attributesOfItemAtPath:to error:nil].fileSize == size;
        if (!same || ![parts[0] isEqualToString:@"assets"]) {
            [fm createDirectoryAtPath:to.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
            if (!write(to)) return NO;
        }
        files++;
        done += size;
        if (progress && total) progress(MIN(1, (double)done / total));
        return YES;
    };
    BOOL (^fits)(void) = ^BOOL {
        NSNumber *free = nil;
        [[NSURL fileURLWithPath:game] getResourceValue:&free forKey:NSURLVolumeAvailableCapacityForImportantUsageKey error:nil];
        return free.unsignedLongLongValue == 0 || free.unsignedLongLongValue > total;
    };
    NSString *noSpace = CT(@"Não há espaço livre suficiente neste aparelho.", @"There is not enough free space on this device.", @"No hay suficiente espacio libre en este dispositivo.");

    if (folder) {
        // a propria pasta escolhida pode ser a versions, a libraries ou a assets
        NSString *name = source.lastPathComponent;
        for (int pass = 0; pass < 2 && !error; pass++) {
            NSDirectoryEnumerator<NSURL *> *all = [fm enumeratorAtURL:source includingPropertiesForKeys:@[NSURLFileSizeKey, NSURLIsRegularFileKey]
                options:0 errorHandler:^BOOL(NSURL *url, NSError *e) { return YES; }];
            NSUInteger base = source.URLByStandardizingPath.path.length;
            for (NSURL *url in all) @autoreleasepool {
                NSNumber *size = nil, *regular = nil;
                [url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil];
                NSString *full = url.URLByStandardizingPath.path;
                if (!regular.boolValue || full.length <= base) continue;
                NSString *path = gamePath([name stringByAppendingString:[full substringFromIndex:base]]);
                if (!path) continue;
                [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
                if (pass == 0) {
                    total += size.unsignedLongLongValue;
                    continue;
                }
                if (!bring(path, size.unsignedLongLongValue, ^BOOL(NSString *to) {
                    [fm removeItemAtPath:to error:nil];
                    NSError *e = nil;
                    BOOL ok = [fm copyItemAtPath:url.path toPath:to error:&e];
                    if (!ok) error = e;
                    return ok;
                })) break;
            }
            if (pass == 0 && !fits()) {
                *message = noSpace;
                return @[];
            }
        }
    } else {
        NSError *bad = nil;
        UZKArchive *zip = [[UZKArchive alloc] initWithPath:source.path error:&bad];
        NSArray<UZKFileInfo *> *list = [zip listFileInfo:&bad];
        if (!list) error = bad ?: [NSError errorWithDomain:source.lastPathComponent code:1 userInfo:nil];
        for (UZKFileInfo *info in list) if (gamePath(info.filename)) total += info.uncompressedSize;
        if (list && !fits()) {
            *message = noSpace;
            return @[];
        }
        for (UZKFileInfo *info in list) @autoreleasepool {
            NSString *path = info.isDirectory ? nil : gamePath(info.filename);
            if (!path) continue;
            if (!bring(path, info.uncompressedSize, ^BOOL(NSString *to) {
                NSError *e = nil;
                NSData *data = [zip extractData:info error:&e];
                BOOL ok = data && [data writeToFile:to options:NSDataWritingAtomic error:&e];
                if (!ok) error = e ?: [NSError errorWithDomain:info.filename code:1 userInfo:nil];
                return ok;
            })) break;
        }
    }
    NSLog(@"[Import] %lu files, %llu bytes, versions %@, error %@", (unsigned long)files, done, versions.allObjects, error);
    if (error) {
        *message = [NSString stringWithFormat:CT(@"Não deu para ler ou gravar os arquivos: %@", @"Could not read or write the files: %@", @"No se pudieron leer o guardar los archivos: %@"), error.localizedDescription];
        return @[];
    }

    NSMutableArray<NSString *> *ready = [NSMutableArray new], *problems = [NSMutableArray new];
    for (NSString *version in [versions.allObjects sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
        NSDictionary *json = parseJSONFromFile([NSString stringWithFormat:@"%1$@/versions/%2$@/%2$@.json", game, version]);
        if (json[@"inheritsFrom"]) continue; // Fabric e outros: valem pela versao do jogo que usam
        NSString *missing = json[@"NSErrorObject"] ? [NSString stringWithFormat:@"versions/%1$@/%1$@.json", version] : missingIn(game, version, json);
        if (missing) [problems addObject:[NSString stringWithFormat:CT(@"%@: falta %@", @"%@: missing %@", @"%@: falta %@"), version, missing]];
        else [ready addObject:version];
    }
    NSLog(@"[Import] ready %@, problems %@", ready, problems);
    NSMutableArray<NSString *> *text = [NSMutableArray new];
    if (ready.count) [text addObject:[NSString stringWithFormat:CT(@"Pronto para jogar: %@.", @"Ready to play: %@.", @"Listo para jugar: %@."), [ready componentsJoinedByString:@", "]]];
    if (problems.count) [text addObject:[NSString stringWithFormat:CT(@"Não ficou completo:\n%@\n\nNo computador, abra essa versão uma vez pelo launcher oficial e copie as três pastas de novo.",
        @"Not complete:\n%@\n\nOn the computer, open that version once in the official launcher and copy the three folders again.",
        @"No quedó completo:\n%@\n\nEn la computadora, abre esa versión una vez con el launcher oficial y copia las tres carpetas de nuevo."), [problems componentsJoinedByString:@"\n"]]];
    if (!text.count) [text addObject:CT(@"Não achei o Minecraft aí. O arquivo precisa ter as pastas versions, libraries e assets.",
        @"Minecraft was not found there. The file must contain the versions, libraries and assets folders.",
        @"No encontré Minecraft ahí. El archivo debe tener las carpetas versions, libraries y assets.")];
    *message = [text componentsJoinedByString:@"\n\n"];
    return ready;
}

#pragma mark - Tela

@interface ChaorticImport : NSObject <UIDocumentPickerDelegate>
@property(nonatomic) UIViewController *vc;
@property(nonatomic, copy) void (^done)(NSArray<NSString *> *versions);
@end

static ChaorticImport *running; // a lista de arquivos nao segura quem a abriu

@implementation ChaorticImport
- (void)pick {
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeZIP, UTTypeFolder] asCopy:NO];
    p.delegate = self;
    [self.vc presentViewController:p animated:YES completion:nil];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    running = nil;
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    UIAlertController *wait = [UIAlertController alertControllerWithTitle:CT(@"Importando o Minecraft", @"Importing Minecraft", @"Importando Minecraft")
        message:@"0%" preferredStyle:UIAlertControllerStyleAlert];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ // espera a lista de arquivos fechar
        UIApplication.sharedApplication.idleTimerDisabled = YES;
        [self.vc presentViewController:wait animated:YES completion:^{
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ [self bring:url showing:wait]; });
        }];
    });
}

- (void)bring:(NSURL *)url showing:(UIAlertController *)wait {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    __block NSArray<NSString *> *versions = @[];
    __block NSString *message = nil;
    __block int shown = 0;
    NSError *error = nil;
    // do iCloud o arquivo pode ainda nao estar no aparelho: a leitura coordenada espera ele chegar
    [[NSFileCoordinator new] coordinateReadingItemAtURL:url options:0 error:&error byAccessor:^(NSURL *real) {
        NSString *text = nil;
        versions = chImportGame(real, ^(double part) {
            int percent = part * 100;
            if (percent == shown) return;
            shown = percent;
            dispatch_async(dispatch_get_main_queue(), ^{ wait.message = [NSString stringWithFormat:@"%d%%", percent]; });
        }, &text);
        message = text;
    }];
    if (scoped) [url stopAccessingSecurityScopedResource];
    dispatch_async(dispatch_get_main_queue(), ^{
        UIApplication.sharedApplication.idleTimerDisabled = NO;
        [wait dismissViewControllerAnimated:YES completion:^{
            running = nil;
            if (versions.count) self.done(versions);
            showDialog(CT(@"Importar do computador", @"Import from computer", @"Importar de la computadora"), message ?: error.localizedDescription);
        }];
    });
}
@end

void chImportFromComputer(UIViewController *from, void (^done)(NSArray<NSString *> *versions)) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:CT(@"Importar do computador", @"Import from computer", @"Importar de la computadora")
        message:CT(@"Para quem já tem o Minecraft Java no computador. Não precisa entrar com a conta aqui.\n\n1. No computador, abra a versão uma vez pelo launcher oficial.\n2. Na pasta .minecraft, junte as pastas versions, libraries e assets em um .zip.\n3. Passe o .zip para este aparelho e escolha ele aqui.\n\nMundos, mods e contas não são copiados.",
            @"For people who already have Minecraft Java on a computer. No sign-in needed here.\n\n1. On the computer, open the version once in the official launcher.\n2. In the .minecraft folder, put the versions, libraries and assets folders in one .zip.\n3. Move the .zip to this device and choose it here.\n\nWorlds, mods and accounts are not copied.",
            @"Para quien ya tiene Minecraft Java en una computadora. No hace falta iniciar sesión aquí.\n\n1. En la computadora, abre la versión una vez con el launcher oficial.\n2. En la carpeta .minecraft, junta las carpetas versions, libraries y assets en un .zip.\n3. Pasa el .zip a este dispositivo y elígelo aquí.\n\nNo se copian mundos, mods ni cuentas.")
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:CT(@"Cancelar", @"Cancel", @"Cancelar") style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:CT(@"Escolher o arquivo", @"Choose the file", @"Elegir el archivo") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        running = [ChaorticImport new];
        running.vc = from;
        running.done = done;
        [running pick];
    }]];
    [from presentViewController:a animated:YES completion:nil];
}
