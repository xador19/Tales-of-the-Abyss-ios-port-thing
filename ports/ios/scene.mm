// iOS 26+ ends an app that does not adopt the scene lifecycle. Info.plist.in declares one scene with this delegate; SDL2
// (the patched 2.32.10 of the SSX port, SDL_iosport_attach_scene) puts its windows into it. Nothing else happens here.
#import <UIKit/UIKit.h>

@interface PS2SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property(strong, nonatomic) UIWindow *window;
@end

@implementation PS2SceneDelegate
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    (void)scene;
    (void)session;
    (void)options;
}
@end
