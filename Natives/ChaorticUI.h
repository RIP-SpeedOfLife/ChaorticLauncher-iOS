#pragma once
#import <UIKit/UIKit.h>

// A cara do Chaortic: as mesmas cores, cartões e abas da versão Android.
UIColor *chColor(unsigned rgb);
#define CH_BG     chColor(0x160602)
#define CH_CARD   chColor(0x2A0F08)
#define CH_CARD_H chColor(0x4A2015)
#define CH_ACCENT chColor(0xC8141E)
#define CH_GOLD   chColor(0xF5BE14)
#define CH_CREAM  chColor(0xFFF4C8)
#define CH_MUTED  chColor(0xC9B7AC)
#define CH_ON_GOLD chColor(0x2A1500)

NSString *CT(NSString *pt, NSString *en, NSString *es);
// Pede um nick e entra como conta offline; done roda depois de entrar
void chPlayOffline(UIViewController *from, NSString *problem, dispatch_block_t done);
// Copia o Minecraft de um .zip ou pasta vindos do computador; devolve as versoes completas e um texto para a pessoa
NSArray<NSString *> *chImportGame(NSURL *source, void (^progress)(double part), NSString **message);
void chImportFromComputer(UIViewController *from, void (^done)(NSArray<NSString *> *versions));
void ChaorticApplyTheme(UIWindow *window);
UIButton *chButton(NSString *title, UIColor *color, UIColor *text, void (^tap)(UIButton *b));
UILabel *chLabel(NSString *text, CGFloat size, UIColor *color, BOOL bold);

@interface ChaorticTabs : UIView
@property(nonatomic) NSInteger selected;
@property(nonatomic, copy) void (^pick)(NSInteger index);
@end

/// Tela que rola, com uma coluna de cartões.
@interface ChaorticPage : UIViewController
@property(nonatomic) UIStackView *body;
- (UIStackView *)cardIn:(UIStackView *)box;
- (void)title:(NSString *)text in:(UIStackView *)box;
- (void)clear:(UIStackView *)box;
- (void)refresh;
@end

NSArray<UIViewController *> *ChaorticTabPages(void);
