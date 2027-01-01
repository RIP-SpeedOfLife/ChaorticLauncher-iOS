#import "LauncherSplitViewController.h"
#import "LauncherMenuViewController.h"
#import "ChaorticUI.h"
#import "LauncherNavigationController.h"
#import "LauncherPreferences.h"
#import "utils.h"

extern NSMutableDictionary *prefDict;

@interface LauncherSplitViewController ()<UISplitViewControllerDelegate>{
}
@end

@implementation LauncherSplitViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = CH_BG;
    if ([getPrefObject(@"control.control_safe_area") length] == 0) {
        setPrefObject(@"control.control_safe_area", NSStringFromUIEdgeInsets(getDefaultSafeArea()));
    }

    self.delegate = self;

    UINavigationController *masterVc = [[UINavigationController alloc] initWithRootViewController:[[LauncherMenuViewController alloc] init]];
    LauncherNavigationController *detailVc = [[LauncherNavigationController alloc] initWithNibName:nil bundle:nil];

    // O menu do lado nunca aparece (as abas ficam embaixo), mas é ele que cuida da conta e do JIT
    self.presentsWithGesture = NO;
    self.preferredDisplayMode = UISplitViewControllerDisplayModeSecondaryOnly;
    self.viewControllers = @[masterVc, detailVc];
    [detailVc openTab:0];
    [masterVc.viewControllers[0] loadViewIfNeeded];
}

- (void)splitViewController:(UISplitViewController *)svc willChangeToDisplayMode:(UISplitViewControllerDisplayMode)displayMode {
    if (displayMode != UISplitViewControllerDisplayModeSecondaryOnly) dispatch_async(dispatch_get_main_queue(), ^{
        self.preferredDisplayMode = UISplitViewControllerDisplayModeSecondaryOnly;
    });
}

- (void)dismissViewController {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
