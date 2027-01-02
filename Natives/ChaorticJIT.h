#import <UIKit/UIKit.h>

// JIT sem outro app (iOS 17.4 em diante): o ajudante em PlugIns/ChaorticJIT.appex liga o JIT deste processo
BOOL chJITBuiltIn(void);   // o ajudante veio junto e este iOS aceita
BOOL chJITPaired(void);    // ja tem o arquivo de pareamento
// A assinatura do app deixa um depurador ligar o JIT?
BOOL chJITCanBeEnabled(void);
// Instalado com certificado de distribuicao: o iOS nunca deixa ligar o JIT; explica como reinstalar
void chJITWrongSigning(UIViewController *vc);
// Cuida de tudo (preparo da primeira vez, VPN, ajudante) e chama ready com o JIT ligado, ou canceled
void chJITEnable(UIViewController *vc, dispatch_block_t ready, dispatch_block_t canceled);
