//
//  DYYY
//
//  Copyright (c) 2024 huami. All rights reserved.
//  Channel: @huamidev
//  Created on: 2024/10/04
//
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <float.h>
#import <math.h>
#import <objc/runtime.h>
#import <substrate.h>
#import <syslog.h>

#import "AwemeHeaders.h"
#import "CityManager.h"
#import "DYYYBottomAlertView.h"
#import "DYYYManager.h"

#import "AWMSafeDispatchTimer.h"
#import "DYYYConstants.h"
#import "DYYYFloatClearButton.h"
#import "DYYYFloatAutoPlayButton.h"
#import "DYYYFloatSpeedButton.h"
#import "DYYYSettingViewController.h"
#import "DYYYToast.h"
#import "DYYYUtils.h"

static CGFloat gStartY = 0.0;
static CGFloat gStartVal = 0.0;
static DYEdgeMode gMode = DYEdgeModeNone;
static __weak UICollectionView *gFeedCV = nil;

static const CGFloat kInvalidAlpha = -1.0;
static const CGFloat kInvalidHeight = -1.0;
static CGFloat gGlobalTransparency = kInvalidAlpha;
static CGFloat gCurrentTabBarHeight = kInvalidHeight;
static CGFloat originalTabBarHeight = kInvalidHeight;
static NSString *const kDYYYGlobalTransparencyKey = @"DYYYGlobalTransparency";
static NSString *const kDYYYGlobalTransparencyDidChangeNotification = @"DYYYGlobalTransparencyDidChangeNotification";
static char kDYYYGlobalTransparencyBaseAlphaKey;
static char kDYYYGlobalTransparencyContainerKey;
static NSInteger dyyyGlobalTransparencyMutationDepth = 0;

static BOOL DYYYHasGlobalTransparencyAncestor(UIView *view) {
    UIView *cur = view.superview;
    for (int depth = 0; cur && depth < 8; depth++) {
        if ([objc_getAssociatedObject(cur, &kDYYYGlobalTransparencyContainerKey) boolValue]) {
            return YES;
        }
        if ([cur isKindOfClass:%c(AWEElementStackView)] ||
            [cur isKindOfClass:%c(IESLiveStackView)] ||
            [cur isKindOfClass:%c(AWEPlayInteractionProgressContainerView)] ||
            [cur isKindOfClass:%c(AWEDPlayerProgressContainerView)]) {
            return YES;
        }
        cur = cur.superview;
    }
    return NO;
}

static BOOL DYYYIsInDetailVideoPage(UIViewController *vc) {
    if (!vc) {
        return NO;
    }
    Class detailTableVC = %c(AWEAwemeDetailTableViewController);
    Class detailCellVC = %c(AWEAwemeDetailCellViewController);
    Class mixDetailVC = NSClassFromString(@"AWEMixVideoPanelDetailTableViewController");
    Class remoteFeedVC = %c(AFDPlayRemoteFeedTableViewController);

    UIViewController *cur = vc;
    for (int depth = 0; cur && depth < 10; depth++) {
        if ((detailTableVC && [cur isKindOfClass:detailTableVC]) ||
            (detailCellVC && [cur isKindOfClass:detailCellVC]) ||
            (mixDetailVC && [cur isKindOfClass:mixDetailVC]) ||
            (remoteFeedVC && [cur isKindOfClass:remoteFeedVC])) {
            return YES;
        }
        NSString *clsName = NSStringFromClass([cur class]);
        if ([clsName containsString:@"AwemeDetail"] ||
            [clsName containsString:@"DetailTableViewController"] ||
            [clsName containsString:@"UserHomeViewController"] ||
            [clsName containsString:@"ProfileViewController"] ||
            [clsName containsString:@"IMFeed"] ||
            [clsName containsString:@"ChatVideo"] ||
            [clsName containsString:@"Story25"] ||
            [clsName containsString:@"AWEStoryPlaySwiftImpl"] ||
            [clsName containsString:@"StoryDetail"] ||
            [clsName containsString:@"MomentDetail"] ||
            [clsName containsString:@"CloseFriendsMoment"]) {
            return YES;
        }
        if ([cur respondsToSelector:@selector(referString)]) {
            id refObj = [cur performSelector:@selector(referString)];
            if ([refObj isKindOfClass:[NSString class]]) {
                NSString *ref = (NSString *)refObj;
                if ([ref isEqualToString:@"chat"] ||
                    [ref isEqualToString:@"im_chat"] ||
                    [ref isEqualToString:@"message"] ||
                    [ref isEqualToString:@"others_homepage"] ||
                    [ref isEqualToString:@"personal_homepage"] ||
                    [ref isEqualToString:@"homepage_profile"] ||
                    [ref isEqualToString:@"general_search"] ||
                    [ref isEqualToString:@"search_result"] ||
                    [ref isEqualToString:@"search_ecommerce"] ||
                    [ref isEqualToString:@"close_friends_moment"] ||
                    [ref isEqualToString:@"offline_mode"] ||
                    [ref isEqualToString:@"challenge"] ||
                    [ref isEqualToString:@"general_search_scan"] ||
                    [ref isEqualToString:@"co_play_watch"]) {
                    return YES;
                }
            }
        }
        cur = cur.parentViewController;
    }
    return NO;
}

static CGRect DYYYSearchFastReplyRectInRoot(UIView *searchRoot, UIView *coordView) {
    if (!searchRoot || !coordView) {
        return CGRectNull;
    }
    Class newFastCls = %c(AFDNewFastReplyView);
    Class fastCls = %c(AFDFastReplyView);
    Class emojiBarCls = %c(AWECommentInputFastEmojiBar);

    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:searchRoot];
    NSInteger visited = 0;
    const NSInteger maxNodes = 1200;
    CGRect bestRect = CGRectNull;
    CGFloat coordH = coordView.bounds.size.height;

    while (queue.count > 0 && visited < maxNodes) {
        UIView *v = queue.firstObject;
        [queue removeObjectAtIndex:0];
        visited++;
        if (v.hidden || v.alpha <= 0.05) {
            continue;
        }
        const char *clsName = class_getName([v class]);
        BOOL isFastReply = (newFastCls && [v isKindOfClass:newFastCls]) ||
                           (fastCls && [v isKindOfClass:fastCls]) ||
                           (emojiBarCls && [v isKindOfClass:emojiBarCls]) ||
                           (clsName && strstr(clsName, "FastReplyView") != NULL);
        if (isFastReply) {
            CGRect r = [v convertRect:v.bounds toView:coordView];
            if (r.size.width >= 100.0 && r.size.height >= 18.0 && CGRectGetMinY(r) > coordH * 0.40) {
                bestRect = CGRectIsNull(bestRect) ? r : CGRectUnion(bestRect, r);
            }
            continue;
        }
        for (UIView *sub in v.subviews) {
            [queue addObject:sub];
        }
    }
    return bestRect;
}

static CGRect DYYYFindVisibleFastReplyRectInContainer(UIView *container) {
    if (!container) {
        return CGRectNull;
    }
    CGRect rect = DYYYSearchFastReplyRectInRoot(container, container);
    if (CGRectIsNull(rect) && container.superview) {
        rect = DYYYSearchFastReplyRectInRoot(container.superview, container);
    }
    return rect;
}

static void DYYYTriggerLeftStackRelayoutForFastReply(UIView *fastReplyView) {
    if (!fastReplyView || fastReplyView.hidden || fastReplyView.alpha <= 0.05) {
        return;
    }
    UIView *targetContainer = nil;
    UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:fastReplyView];
    Class playInterCls = %c(AWEPlayInteractionViewController);
    UIViewController *cur = vc;
    for (int depth = 0; cur && depth < 8; depth++) {
        if (playInterCls && [cur isKindOfClass:playInterCls] && cur.isViewLoaded && cur.view) {
            targetContainer = cur.view;
            break;
        }
        cur = cur.parentViewController;
    }
    if (!targetContainer) {
        UIView *p = fastReplyView.superview;
        for (int depth = 0; p && depth < 6; depth++) {
            if (p.bounds.size.height >= 300.0 && p.bounds.size.width >= 250.0) {
                targetContainer = p;
                break;
            }
            p = p.superview;
        }
    }
    if (!targetContainer) {
        return;
    }
    NSArray<UIView *> *stacks = [DYYYUtils findAllSubviewsOfClass:%c(AWEElementStackView) inContainer:targetContainer];
    for (UIView *stack in stacks) {
        if (!stack.hidden && stack.bounds.size.width > 80.0 && stack.bounds.size.width < targetContainer.bounds.size.width * 0.85) {
            [stack setNeedsLayout];
        }
    }
    __weak UIView *weakContainer = targetContainer;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *c = weakContainer;
        if (!c || !c.window) {
            return;
        }
        NSArray<UIView *> *delayedStacks = [DYYYUtils findAllSubviewsOfClass:%c(AWEElementStackView) inContainer:c];
        for (UIView *stack in delayedStacks) {
            if (!stack.hidden && stack.bounds.size.width > 80.0 && stack.bounds.size.width < c.bounds.size.width * 0.85) {
                [stack setNeedsLayout];
            }
        }
    });
}

static __weak id gDYYYPausedCommentStateDelegate = nil;
static __weak id gDYYYPausedPlayerObjForComment = nil;
static __weak UIViewController *gDYYYCommentHostTopVC = nil;
static __weak UIViewController *gDYYYActivePausedCommentVC = nil;
static BOOL gDYYYVideoLockedPausedByComment = NO;
static NSInteger gDYYYCommentMediaPreviewVisibleCount = 0;
static char kDYYYCommentReallyDismissingKey;

static BOOL DYYYShouldBlockAutoPlayForLockedPlayer(id playerObj) {
    if (!gDYYYVideoLockedPausedByComment || !DYYYGetBool(@"DYYYPauseVideoWhenCommentOpen") || !playerObj) {
        return NO;
    }
    id lockedPlayer = gDYYYPausedPlayerObjForComment;
    if (lockedPlayer && playerObj == lockedPlayer) {
        return YES;
    }
    id lockedDelegate = gDYYYPausedCommentStateDelegate;
    if (lockedDelegate && playerObj == lockedDelegate) {
        return YES;
    }
    if (lockedPlayer && [lockedPlayer respondsToSelector:@selector(playVideoViewController)]) {
        id inner = [lockedPlayer performSelector:@selector(playVideoViewController)];
        if (inner && inner == playerObj) {
            return YES;
        }
    }
    return NO;
}

static void DYYYReleaseCommentPauseLockIfRecycled(id playerObj) {
    if (!gDYYYVideoLockedPausedByComment || !playerObj) {
        return;
    }
    if (playerObj == gDYYYPausedPlayerObjForComment && !dyyyCommentViewVisible && gDYYYCommentMediaPreviewVisibleCount <= 0) {
        gDYYYVideoLockedPausedByComment = NO;
        gDYYYPausedCommentStateDelegate = nil;
        gDYYYPausedPlayerObjForComment = nil;
        gDYYYCommentHostTopVC = nil;
        gDYYYActivePausedCommentVC = nil;
    }
}

static UIViewController *DYYYTopVisibleViewControllerIgnoringComment(UIViewController *excludeVC) {
    UIWindow *win = [DYYYUtils getActiveWindow];
    UIViewController *cur = win.rootViewController;
    for (int depth = 0; cur && depth < 16; depth++) {
        if (cur.presentedViewController && cur.presentedViewController != excludeVC && !cur.presentedViewController.isBeingDismissed) {
            cur = cur.presentedViewController;
        } else if ([cur isKindOfClass:[UINavigationController class]]) {
            UIViewController *top = ((UINavigationController *)cur).topViewController;
            if (top && top != cur && top != excludeVC) {
                cur = top;
            } else {
                break;
            }
        } else if ([cur isKindOfClass:[UITabBarController class]]) {
            UIViewController *sel = ((UITabBarController *)cur).selectedViewController;
            if (sel && sel != cur) {
                cur = sel;
            } else {
                break;
            }
        } else {
            break;
        }
    }
    return cur;
}

static BOOL DYYYTopVCBlocksCommentVideoResume(UIViewController *commentVC) {
    if (gDYYYCommentMediaPreviewVisibleCount > 0) {
        return YES;
    }
    if (commentVC && commentVC.presentedViewController && !commentVC.presentedViewController.isBeingDismissed) {
        return YES;
    }
    UIViewController *topVC = DYYYTopVisibleViewControllerIgnoringComment(commentVC);
    if (!topVC) {
        return NO;
    }
    NSString *topCls = NSStringFromClass([topVC class]) ?: @"";
    if ([topCls containsString:@"CommentMedia"] ||
        [topCls containsString:@"PhotoBrowser"] ||
        [topCls containsString:@"ImagePreview"] ||
        [topCls containsString:@"PicturePreview"] ||
        [topCls containsString:@"MediaPreview"] ||
        [topCls containsString:@"UserHome"] ||
        [topCls containsString:@"UserProfile"] ||
        [topCls containsString:@"ProfileViewController"]) {
        return YES;
    }
    UIViewController *hostVC = gDYYYCommentHostTopVC;
    if (hostVC && topVC != hostVC) {
        // 如果已 push 到新页面（例如评论区点进用户主页）或弹窗在上方，不恢复后台视频播放
        return YES;
    }
    return NO;
}

static BOOL DYYYPlayerObjectIsPlaying(id playerObj) {
    if (!playerObj) {
        return NO;
    }
    if ([playerObj respondsToSelector:@selector(isPlaying)]) {
        if (((BOOL (*)(id, SEL))objc_msgSend)(playerObj, @selector(isPlaying))) {
            return YES;
        }
    }
    if ([playerObj respondsToSelector:@selector(feed_isPlaying)]) {
        if (((BOOL (*)(id, SEL))objc_msgSend)(playerObj, @selector(feed_isPlaying))) {
            return YES;
        }
    }
    if ([playerObj respondsToSelector:@selector(playState)]) {
        long long st = ((long long (*)(id, SEL))objc_msgSend)(playerObj, @selector(playState));
        if (st == 1) {
            return YES;
        }
    }
    if ([playerObj respondsToSelector:@selector(playerController)]) {
        id inner = [playerObj performSelector:@selector(playerController)];
        if (inner && inner != playerObj && [inner respondsToSelector:@selector(isPlaying)]) {
            if (((BOOL (*)(id, SEL))objc_msgSend)(inner, @selector(isPlaying))) {
                return YES;
            }
        }
    }
    return NO;
}

static id DYYYFindVisiblePlayingPlayerInWindow(BOOL requirePlaying) {
    UIWindow *win = [DYYYUtils getActiveWindow];
    if (!win || !win.rootViewController) {
        return nil;
    }
    NSArray<UIViewController *> *allVCs = findViewControllersInHierarchy(win.rootViewController);
    Class playCls1 = %c(AWEDPlayerFeedPlayerViewController);
    Class playCls2 = %c(AWEAwemePlayVideoViewController);
    Class playCls3 = objc_getClass("AWEDPlayerViewController_Merge");

    for (UIViewController *vc in allVCs) {
        BOOL isPlayer = (playCls1 && [vc isKindOfClass:playCls1]) ||
                        (playCls2 && [vc isKindOfClass:playCls2]) ||
                        (playCls3 && [vc isKindOfClass:playCls3]);
        if (!isPlayer || !vc.isViewLoaded || !vc.view.window || vc.view.hidden || vc.view.alpha <= 0.05) {
            continue;
        }
        CGRect rect = [vc.view convertRect:vc.view.bounds toView:win];
        if (!CGRectIntersectsRect(rect, win.bounds)) {
            continue;
        }
        if (!requirePlaying || DYYYPlayerObjectIsPlaying(vc)) {
            return vc;
        }
    }
    return nil;
}

static void DYYYPauseVideoForCommentVC(UIViewController *commentVC) {
    if (!commentVC || !DYYYGetBool(@"DYYYPauseVideoWhenCommentOpen")) {
        return;
    }
    gDYYYActivePausedCommentVC = commentVC;
    if (!gDYYYCommentHostTopVC) {
        gDYYYCommentHostTopVC = DYYYTopVisibleViewControllerIgnoringComment(commentVC);
    }
    if (gDYYYVideoLockedPausedByComment && (gDYYYPausedCommentStateDelegate || gDYYYPausedPlayerObjForComment)) {
        // 从放大图片或用户主页返回仍展开的评论区时，确保持续保持暂停状态
        id existingDelegate = gDYYYPausedCommentStateDelegate;
        id existingPlayer = gDYYYPausedPlayerObjForComment;
        if (existingDelegate && [existingDelegate respondsToSelector:@selector(pauseVideoIfPlaying)]) {
            ((BOOL (*)(id, SEL))objc_msgSend)(existingDelegate, @selector(pauseVideoIfPlaying));
        } else if (existingPlayer && DYYYPlayerObjectIsPlaying(existingPlayer)) {
            if ([existingPlayer respondsToSelector:@selector(pauseIfPlaying)]) {
                ((void (*)(id, SEL))objc_msgSend)(existingPlayer, @selector(pauseIfPlaying));
            } else if ([existingPlayer respondsToSelector:@selector(pause)]) {
                ((void (*)(id, SEL))objc_msgSend)(existingPlayer, @selector(pause));
            }
        }
        return;
    }

    // 先捕获当前正在播放的底层播放器控制器实例，用于后续实例级暂停锁（彻底阻断放大图片/进主页返回瞬间的自动续播）
    id capturedPlayer = nil;
    if ([commentVC respondsToSelector:@selector(videoPlayer)]) {
        id p = [commentVC performSelector:@selector(videoPlayer)];
        if (p) {
            capturedPlayer = p;
        }
    }
    if (!capturedPlayer) {
        capturedPlayer = DYYYFindVisiblePlayingPlayerInWindow(YES);
    }

    // 1. 优先使用抖音 41.7.0 评论容器自带的 videoStateChangeDelegate (AWECommentControlVideoStateProtocol)
    if ([commentVC respondsToSelector:@selector(videoStateChangeDelegate)]) {
        id delegate = [commentVC performSelector:@selector(videoStateChangeDelegate)];
        if (delegate && [delegate respondsToSelector:@selector(pauseVideoIfPlaying)]) {
            BOOL paused = ((BOOL (*)(id, SEL))objc_msgSend)(delegate, @selector(pauseVideoIfPlaying));
            if (paused) {
                gDYYYPausedCommentStateDelegate = delegate;
                gDYYYPausedPlayerObjForComment = capturedPlayer ?: DYYYFindVisiblePlayingPlayerInWindow(NO);
                gDYYYVideoLockedPausedByComment = YES;
                return;
            }
        }
    }

    // 2. 其次使用 capturedPlayer（commentVC.videoPlayer 或窗口内正在播放的播放器 VC）
    if (capturedPlayer && DYYYPlayerObjectIsPlaying(capturedPlayer)) {
        if ([capturedPlayer respondsToSelector:@selector(pauseIfPlaying)]) {
            ((void (*)(id, SEL))objc_msgSend)(capturedPlayer, @selector(pauseIfPlaying));
        } else if ([capturedPlayer respondsToSelector:@selector(pause)]) {
            ((void (*)(id, SEL))objc_msgSend)(capturedPlayer, @selector(pause));
        }
        gDYYYPausedPlayerObjForComment = capturedPlayer;
        gDYYYVideoLockedPausedByComment = YES;
        return;
    }
}

static void DYYYResumeVideoAfterCommentClosed(void) {
    id delegate = gDYYYPausedCommentStateDelegate;
    id player = gDYYYPausedPlayerObjForComment;
    // 必须先释放暂停锁，再触发恢复播放
    gDYYYVideoLockedPausedByComment = NO;
    gDYYYPausedCommentStateDelegate = nil;
    gDYYYPausedPlayerObjForComment = nil;
    gDYYYCommentHostTopVC = nil;
    gDYYYActivePausedCommentVC = nil;

    if (!DYYYGetBool(@"DYYYPauseVideoWhenCommentOpen")) {
        return;
    }
    if (delegate && [delegate respondsToSelector:@selector(recoverPlayIfPauseByComment)]) {
        ((void (*)(id, SEL))objc_msgSend)(delegate, @selector(recoverPlayIfPauseByComment));
        return;
    }
    if (player) {
        if ([player respondsToSelector:@selector(play)]) {
            ((void (*)(id, SEL))objc_msgSend)(player, @selector(play));
        } else if ([player respondsToSelector:@selector(feed_play)]) {
            ((void (*)(id, SEL))objc_msgSend)(player, @selector(feed_play));
        }
    }
}

static BOOL DYYYIsVisitorRecordURLString(NSString *urlString) {
    if (![urlString isKindOfClass:[NSString class]] || urlString.length == 0) {
        return NO;
    }
    return ([urlString containsString:@"/aweme/v1/profile/record"] ||
            [urlString containsString:@"/profile/record/"] ||
            [urlString containsString:@"/familiar/video/visitor/report"] ||
            [urlString containsString:@"/aweme/v1/view/history/record"] ||
            [urlString containsString:@"/view_history/report"] ||
            [urlString containsString:@"/browse_record/upload"] ||
            [urlString containsString:@"/visit/record"]);
}

static void DYYYHidePublishWorkGuideInView(UIView *rootView) {
    if (!rootView) {
        return;
    }
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:rootView];
    NSInteger visited = 0;
    const NSInteger maxNodes = 260;

    while (queue.count > 0 && visited < maxNodes) {
        UIView *v = queue.firstObject;
        [queue removeObjectAtIndex:0];
        visited++;

        NSString *text = nil;
        if ([v isKindOfClass:[UILabel class]]) {
            text = ((UILabel *)v).text;
        } else if ([v isKindOfClass:[UIButton class]]) {
            text = [(UIButton *)v currentTitle];
        }
        if (text.length == 0) {
            text = v.accessibilityLabel;
        }
        if (text.length > 0 && [text containsString:@"去发布作品"]) {
            v.hidden = YES;
            v.alpha = 0.0;
            // 若外层是一个小的「图标 + 去发布作品」胶囊容器（宽 < 150、高 <= 38），一并隐藏左侧小箭头图标
            UIView *parent = v.superview;
            if (parent && parent != rootView &&
                parent.bounds.size.width > 0 && parent.bounds.size.width < 150.0 &&
                parent.bounds.size.height > 0 && parent.bounds.size.height <= 38.0) {
                parent.hidden = YES;
                parent.alpha = 0.0;
            }
            continue;
        }
        for (UIView *sub in v.subviews) {
            [queue addObject:sub];
        }
    }
}

static BOOL DYYYViewContainsLiveRecommendText(UIView *view, NSInteger *visited) {
    if (!view || !visited || *visited >= 80) {
        return NO;
    }
    (*visited)++;
    if ([view isKindOfClass:[UILabel class]]) {
        NSString *text = ((UILabel *)view).text;
        if (text.length > 0 && ([text containsString:@"推荐主播"] || [text containsString:@"立即推荐"] || [text containsString:@"上滑看更多内容"])) {
            return YES;
        }
    } else if ([view isKindOfClass:[UIButton class]]) {
        NSString *title = [(UIButton *)view currentTitle];
        if (title.length > 0 && ([title containsString:@"推荐主播"] || [title containsString:@"立即推荐"])) {
            return YES;
        }
    }
    for (UIView *sub in view.subviews) {
        if (DYYYViewContainsLiveRecommendText(sub, visited)) {
            return YES;
        }
    }
    return NO;
}

static BOOL DYYYIsLiveRecommendCardObject(id obj) {
    if (!obj) {
        return NO;
    }
    NSString *clsName = NSStringFromClass([obj class]);
    if ([clsName containsString:@"RecommendGuide"] ||
        [clsName containsString:@"QuitRoomRecommend"] ||
        [clsName containsString:@"QuitRoomCommonAlert"] ||
        [clsName containsString:@"QuitRoomFollowGuide"] ||
        [clsName containsString:@"PreStreamRecommend"]) {
        return YES;
    }
    UIView *targetView = nil;
    if ([obj isKindOfClass:[UIView class]]) {
        targetView = (UIView *)obj;
    } else if ([obj respondsToSelector:@selector(elementView)]) {
        id ev = [obj performSelector:@selector(elementView)];
        if ([ev isKindOfClass:[UIView class]]) {
            targetView = (UIView *)ev;
        }
    }
    if (targetView) {
        NSInteger visited = 0;
        if (DYYYViewContainsLiveRecommendText(targetView, &visited)) {
            return YES;
        }
    }
    return NO;
}

static void updateGlobalTransparencyCache() {
    NSString *transparentValue = DYYYGetString(kDYYYGlobalTransparencyKey);
    if (transparentValue.length > 0) {
        float alphaValue;
        NSScanner *scanner = [NSScanner scannerWithString:transparentValue];
        if ([scanner scanFloat:&alphaValue] && scanner.isAtEnd) {
            gGlobalTransparency = MIN(MAX(alphaValue, 0.0), 1.0);
            return;
        }
    }
    gGlobalTransparency = kInvalidAlpha;
}

static NSDictionary<NSString *, NSString *> *DYYYTopTabTitleMapping(void) {
    static NSString *cachedRawValue = nil;
    static NSDictionary<NSString *, NSString *> *cachedMapping = nil;

    NSString *currentValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYModifyTopTabText"];
    BOOL rawValueChanged = (cachedRawValue != currentValue) && ![cachedRawValue isEqualToString:currentValue];

    if (!rawValueChanged) {
        return cachedMapping;
    }

    cachedRawValue = [currentValue copy];

    if (currentValue.length == 0) {
        cachedMapping = nil;
        return nil;
    }

    NSMutableDictionary<NSString *, NSString *> *mapping = [NSMutableDictionary dictionary];
    NSArray<NSString *> *titlePairs = [currentValue componentsSeparatedByString:@"#"];
    NSCharacterSet *whitespace = [NSCharacterSet whitespaceAndNewlineCharacterSet];

    for (NSString *pair in titlePairs) {
        NSArray<NSString *> *components = [pair componentsSeparatedByString:@"="];
        if (components.count != 2) {
            continue;
        }

        NSString *originalTitle = [components[0] stringByTrimmingCharactersInSet:whitespace];
        NSString *newTitle = [components[1] stringByTrimmingCharactersInSet:whitespace];

        if (originalTitle.length == 0 || newTitle.length == 0) {
            continue;
        }

        mapping[originalTitle] = newTitle;
    }

    cachedMapping = mapping.count > 0 ? [mapping copy] : nil;
    return cachedMapping;
}

static NSString *DYYYCustomAssetsDirectory(void) {
    static NSString *customDirectory = nil;
    static dispatch_once_t onceToken;

    dispatch_once(&onceToken, ^{
      NSString *documentsPath = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
      customDirectory = [documentsPath stringByAppendingPathComponent:@"DYYY"];
      [[NSFileManager defaultManager] createDirectoryAtPath:customDirectory withIntermediateDirectories:YES attributes:nil error:nil];
    });

    return customDirectory;
}

static NSString *DYYYCustomIconFileNameForButtonName(NSString *nameString) {
    if (nameString.length == 0) {
        return nil;
    }

    static NSDictionary<NSString *, NSString *> *prefixMapping = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
      prefixMapping = @{
          @"icon_home_like_after" : @"like_after.png",
          @"icon_home_like_before" : @"like_before.png",
          @"icon_home_comment" : @"comment.png",
          @"icon_home_unfavorite" : @"unfavorite.png",
          @"icon_home_favorite" : @"favorite.png",
          @"iconHomeShareRight" : @"share.png"
      };
    });

    for (NSString *prefix in prefixMapping) {
        if ([nameString hasPrefix:prefix]) {
            return prefixMapping[prefix];
        }
    }

    if ([nameString containsString:@"_comment"]) {
        return @"comment.png";
    }
    if ([nameString containsString:@"_like"]) {
        BOOL isLikedState = [nameString containsString:@"_after"] || [nameString containsString:@"_liked"];
        return isLikedState ? @"like_after.png" : @"like_before.png";
    }
    if ([nameString containsString:@"_collect"]) {
        return @"unfavorite.png";
    }
    if ([nameString containsString:@"_share"]) {
        return @"share.png";
    }

    return nil;
}

static UIImage *DYYYLoadCustomImage(NSString *fileName, CGSize targetSize) {
    if (fileName.length == 0) {
        return nil;
    }

    static NSCache<NSString *, UIImage *> *imageCache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
      imageCache = [[NSCache alloc] init];
      imageCache.name = @"com.dyyy.customIcons.cache";
    });

    NSString *cacheKey = (targetSize.width > 0.0 && targetSize.height > 0.0) ? [NSString stringWithFormat:@"%@_%0.1f_%0.1f", fileName, targetSize.width, targetSize.height] : fileName;

    UIImage *cachedImage = [imageCache objectForKey:cacheKey];
    if (cachedImage) {
        return cachedImage;
    }

    NSString *fullPath = [DYYYCustomAssetsDirectory() stringByAppendingPathComponent:fileName];
    UIImage *sourceImage = [UIImage imageWithContentsOfFile:fullPath];
    if (!sourceImage) {
        return nil;
    }

    if (targetSize.width <= 0.0 || targetSize.height <= 0.0) {
        [imageCache setObject:sourceImage forKey:cacheKey];
        return sourceImage;
    }

    CGSize originalSize = sourceImage.size;
    if (originalSize.width <= 0.0 || originalSize.height <= 0.0) {
        return sourceImage;
    }

    CGFloat widthScale = targetSize.width / originalSize.width;
    CGFloat heightScale = targetSize.height / originalSize.height;
    CGFloat scale = fmin(widthScale, heightScale);

    if (fabs(1.0 - scale) <= FLT_EPSILON) {
        [imageCache setObject:sourceImage forKey:cacheKey];
        return sourceImage;
    }

    CGSize newSize = CGSizeMake(originalSize.width * scale, originalSize.height * scale);
    UIGraphicsBeginImageContextWithOptions(newSize, NO, 0.0);
    [sourceImage drawInRect:CGRectMake(0, 0, newSize.width, newSize.height)];
    UIImage *resizedImage = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();

    UIImage *resultImage = resizedImage ?: sourceImage;
    [imageCache setObject:resultImage forKey:cacheKey];
    return resultImage;
}

static BOOL DYYYShouldHandleSpeedFeatures(void) {
    if (isFloatSpeedButtonEnabled) {
        return YES;
    }

    float defaultSpeed = [[NSUserDefaults standardUserDefaults] floatForKey:@"DYYYDefaultSpeed"];
    if (defaultSpeed <= 0.0f) {
        return NO;
    }

    return fabsf(defaultSpeed - 1.0f) > FLT_EPSILON;
}

@interface AWEFeedProgressSlider (DYYYProgressLabel)
- (NSString *)dyyy_formatTimeFromSeconds:(CGFloat)seconds;
- (CGFloat)dyyy_modelDurationInSeconds;
- (CGFloat)dyyy_scheduleVerticalOffset;
- (void)dyyy_removeScheduleLabels;
- (void)dyyy_updateScheduleLabelsWithCurrentTime:(CGFloat)currentTime totalDuration:(CGFloat)totalDuration;
- (void)dyyy_applyProgressGlobalTransparency;
@end

@interface AWEPlayInteractionProgressController (DYYYProgressLabel)
- (void)dyyy_syncScheduleLabelsWithCurrentTime:(CGFloat)currentTime totalDuration:(CGFloat)totalDuration;
@end

@interface AWEDProgressCoreContainer (DYYYProgressLabel)
- (void)dyyy_syncScheduleLabelsWithCurrentTime:(CGFloat)currentTime totalDuration:(CGFloat)totalDuration;
@end

@interface UIView (DYYYProgressLabelLegacy)
- (void)dyyy_updateScheduleLabelsLegacyWithCurrentTime:(CGFloat)currentTime totalDuration:(CGFloat)totalDuration model:(id)model;
@end

@implementation UIView (DYYYProgressLabelLegacy)

- (NSString *)dyyy_legacyFormatTimeFromSeconds:(CGFloat)seconds {
    CGFloat safeSeconds = seconds;
    if (safeSeconds < 0) {
        safeSeconds = 0;
    }

    NSInteger total = (NSInteger)floor(safeSeconds);
    NSInteger hours = total / 3600;
    NSInteger minutes = (total % 3600) / 60;
    NSInteger secs = total % 60;

    if (hours > 0) {
        return [NSString stringWithFormat:@"%02ld:%02ld:%02ld", (long)hours, (long)minutes, (long)secs];
    }
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)minutes, (long)secs];
}

- (CGFloat)dyyy_legacyScheduleVerticalOffset {
    CGFloat verticalOffset = -12.5;
    NSString *offsetValueString = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYTimelineVerticalPosition"];
    if (offsetValueString.length > 0) {
        CGFloat configuredOffset = [offsetValueString floatValue];
        if (configuredOffset != 0) {
            verticalOffset = configuredOffset;
        }
    }
    return verticalOffset;
}

- (CGFloat)dyyy_legacyModelDurationInSeconds:(id)model {
    if (!model || ![model respondsToSelector:@selector(videoDuration)]) {
        return 0;
    }

    CGFloat videoDurationMs = [[model valueForKey:@"videoDuration"] doubleValue];
    if (videoDurationMs <= 0) {
        return 0;
    }
    return videoDurationMs / 1000.0;
}

- (void)dyyy_updateScheduleLabelsLegacyWithCurrentTime:(CGFloat)currentTime totalDuration:(CGFloat)totalDuration model:(id)model {
    if (!DYYYGetBool(@"DYYYShowScheduleDisplay")) {
        UIView *parentView = self.superview;
        if (parentView) {
            [[parentView viewWithTag:10001] removeFromSuperview];
            [[parentView viewWithTag:10002] removeFromSuperview];
        }
        return;
    }

    if (![NSThread isMainThread]) {
        __weak __typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
          [weakSelf dyyy_updateScheduleLabelsLegacyWithCurrentTime:currentTime totalDuration:totalDuration model:model];
        });
        return;
    }

    UIView *parentView = self.superview;
    if (!parentView) {
        return;
    }
    [parentView layoutIfNeeded];
    [self layoutIfNeeded];

    NSString *scheduleStyle = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYScheduleStyle"];
    BOOL showRightRemainingTime = [scheduleStyle isEqualToString:@"进度条右侧剩余"];
    BOOL showRightCompleteTime = [scheduleStyle isEqualToString:@"进度条右侧完整"];
    BOOL showLeftRemainingTime = [scheduleStyle isEqualToString:@"进度条左侧剩余"];
    BOOL showLeftCompleteTime = [scheduleStyle isEqualToString:@"进度条左侧完整"];

    BOOL shouldShowLeftLabel = !showRightRemainingTime && !showRightCompleteTime;
    BOOL shouldShowRightLabel = !showLeftRemainingTime && !showLeftCompleteTime;

    CGFloat modelDuration = [self dyyy_legacyModelDurationInSeconds:model];
    CGFloat effectiveTotalDuration = totalDuration > 0 ? totalDuration : modelDuration;
    if (effectiveTotalDuration < 0) {
        effectiveTotalDuration = 0;
    }

    CGFloat effectiveCurrentTime = currentTime;
    if (effectiveCurrentTime < 0) {
        effectiveCurrentTime = 0;
    }
    if (effectiveTotalDuration > 0 && effectiveCurrentTime > effectiveTotalDuration) {
        effectiveCurrentTime = effectiveTotalDuration;
    }

    CGRect sliderFrameInParent = [self convertRect:self.bounds toView:parentView];
    if (CGRectGetWidth(sliderFrameInParent) <= 1.0 || CGRectGetHeight(sliderFrameInParent) <= 1.0) {
        return;
    }
    CGFloat labelYPosition = CGRectGetMinY(sliderFrameInParent) + [self dyyy_legacyScheduleVerticalOffset];
    CGFloat labelHeight = 15.0;
    UIFont *labelFont = [UIFont systemFontOfSize:8];
    NSString *labelColorHex = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYProgressLabelColor"];

    UILabel *leftLabel = (UILabel *)[parentView viewWithTag:10001];
    if (leftLabel && ![leftLabel isKindOfClass:[UILabel class]]) {
        [leftLabel removeFromSuperview];
        leftLabel = nil;
    }

    if (shouldShowLeftLabel) {
        if (!leftLabel) {
            leftLabel = [[UILabel alloc] init];
            leftLabel.backgroundColor = [UIColor clearColor];
            leftLabel.tag = 10001;
            [parentView addSubview:leftLabel];
        }
        leftLabel.font = labelFont;

        NSString *newLeftText = nil;
        if (showLeftRemainingTime) {
            newLeftText = [self dyyy_legacyFormatTimeFromSeconds:MAX(effectiveTotalDuration - effectiveCurrentTime, 0)];
        } else if (showLeftCompleteTime) {
            newLeftText = [NSString stringWithFormat:@"%@/%@", [self dyyy_legacyFormatTimeFromSeconds:effectiveCurrentTime], [self dyyy_legacyFormatTimeFromSeconds:effectiveTotalDuration]];
        } else {
            newLeftText = [self dyyy_legacyFormatTimeFromSeconds:effectiveCurrentTime];
        }

        if (![leftLabel.text isEqualToString:newLeftText]) {
            leftLabel.text = newLeftText;
        }
        [leftLabel sizeToFit];
        leftLabel.frame = CGRectMake(CGRectGetMinX(sliderFrameInParent), labelYPosition, CGRectGetWidth(leftLabel.bounds), labelHeight);
        [DYYYUtils applyColorSettingsToLabel:leftLabel colorHexString:labelColorHex];
        CGFloat labelAlpha = (gGlobalTransparency != kInvalidAlpha && !DYYYHasGlobalTransparencyAncestor(parentView)) ? gGlobalTransparency : 1.0;
        leftLabel.alpha = labelAlpha;
    } else {
        [leftLabel removeFromSuperview];
    }

    UILabel *rightLabel = (UILabel *)[parentView viewWithTag:10002];
    if (rightLabel && ![rightLabel isKindOfClass:[UILabel class]]) {
        [rightLabel removeFromSuperview];
        rightLabel = nil;
    }

    if (shouldShowRightLabel) {
        if (!rightLabel) {
            rightLabel = [[UILabel alloc] init];
            rightLabel.backgroundColor = [UIColor clearColor];
            rightLabel.tag = 10002;
            [parentView addSubview:rightLabel];
        }
        rightLabel.font = labelFont;

        NSString *newRightText = nil;
        if (showRightRemainingTime) {
            newRightText = [self dyyy_legacyFormatTimeFromSeconds:MAX(effectiveTotalDuration - effectiveCurrentTime, 0)];
        } else if (showRightCompleteTime) {
            newRightText = [NSString stringWithFormat:@"%@/%@", [self dyyy_legacyFormatTimeFromSeconds:effectiveCurrentTime], [self dyyy_legacyFormatTimeFromSeconds:effectiveTotalDuration]];
        } else {
            newRightText = [self dyyy_legacyFormatTimeFromSeconds:effectiveTotalDuration];
        }

        if (![rightLabel.text isEqualToString:newRightText]) {
            rightLabel.text = newRightText;
        }
        [rightLabel sizeToFit];
        CGFloat rightLabelX = MAX(CGRectGetMaxX(sliderFrameInParent) - CGRectGetWidth(rightLabel.bounds), CGRectGetMinX(sliderFrameInParent));
        rightLabel.frame = CGRectMake(rightLabelX, labelYPosition, CGRectGetWidth(rightLabel.bounds), labelHeight);
        [DYYYUtils applyColorSettingsToLabel:rightLabel colorHexString:labelColorHex];
        CGFloat labelAlpha = (gGlobalTransparency != kInvalidAlpha && !DYYYHasGlobalTransparencyAncestor(parentView)) ? gGlobalTransparency : 1.0;
        rightLabel.alpha = labelAlpha;
    } else {
        [rightLabel removeFromSuperview];
    }

    // 41.7.0 适配：同步进度条本身在独立容器下的全局透明度
    if (![self isKindOfClass:%c(AWEFeedProgressSlider)] && !DYYYHasGlobalTransparencyAncestor(self)) {
        if (DYYYGetBool(@"DYYYHideVideoProgress")) {
            if (self.alpha > 0.01) {
                self.alpha = 0.0;
            }
        } else if (gGlobalTransparency != kInvalidAlpha) {
            if (fabs(self.alpha - gGlobalTransparency) >= 0.01) {
                self.alpha = gGlobalTransparency;
            }
        }
    }
}

@end

// 关闭不可见水印
%hook AWEHPChannelInvisibleWaterMarkModel

- (BOOL)isEnter {
    return NO;
}

- (BOOL)isAppear {
    return NO;
}

%end

// 长按复制个人简介
%hook AWEProfileMentionLabel

- (void)layoutSubviews {
    %orig;

    if (!DYYYGetBool(@"DYYYBioCopyText")) {
        return;
    }

    BOOL hasLongPressGesture = NO;
    for (UIGestureRecognizer *gesture in self.gestureRecognizers) {
        if ([gesture isKindOfClass:[UILongPressGestureRecognizer class]]) {
            hasLongPressGesture = YES;
            break;
        }
    }

    if (!hasLongPressGesture) {
        UILongPressGestureRecognizer *longPressGesture = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
        longPressGesture.minimumPressDuration = 0.5;
        [self addGestureRecognizer:longPressGesture];
        self.userInteractionEnabled = YES;
    }
}

%new
- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        NSString *bioText = self.text;
        if (bioText && bioText.length > 0) {
            [[UIPasteboard generalPasteboard] setString:bioText];
            [DYYYToast showSuccessToastWithMessage:@"个人简介已复制"];
        }
    }
}

%end

// 默认视频流最高画质
%hook AWEVideoModel

- (AWEURLModel *)playURL {
    if (!DYYYGetBool(@"DYYYEnableVideoHighestQuality")) {
        return %orig;
    }

    // 获取比特率模型数组
    NSArray *bitrateModels = [self bitrateModels];
    if (!bitrateModels || bitrateModels.count == 0) {
        return %orig;
    }

    // 查找比特率最高的模型
    id highestBitrateModel = nil;
    NSInteger highestBitrate = 0;

    for (id model in bitrateModels) {
        NSInteger bitrate = 0;
        BOOL validModel = NO;

        if ([model isKindOfClass:NSClassFromString(@"AWEVideoBSModel")]) {
            id bitrateValue = [model bitrate];
            if (bitrateValue) {
                bitrate = [bitrateValue integerValue];
                validModel = YES;
            }
        }

        if (validModel && bitrate > highestBitrate) {
            highestBitrate = bitrate;
            highestBitrateModel = model;
        }
    }

    // 如果找到了最高比特率模型，获取其播放地址
    if (highestBitrateModel) {
        id playAddr = [highestBitrateModel valueForKey:@"playAddr"];
        if (playAddr && [playAddr isKindOfClass:%c(AWEURLModel)]) {
            return playAddr;
        }
    }

    return %orig;
}

- (NSArray *)bitrateModels {

    NSArray *originalModels = %orig;

    if (!DYYYGetBool(@"DYYYEnableVideoHighestQuality")) {
        return originalModels;
    }

    if (originalModels.count == 0) {
        return originalModels;
    }

    // 查找比特率最高的模型
    id highestBitrateModel = nil;
    NSInteger highestBitrate = 0;

    for (id model in originalModels) {

        NSInteger bitrate = 0;
        BOOL validModel = NO;

        if ([model isKindOfClass:NSClassFromString(@"AWEVideoBSModel")]) {
            id bitrateValue = [model bitrate];
            if (bitrateValue) {
                bitrate = [bitrateValue integerValue];
                validModel = YES;
            }
        }

        if (validModel) {
            if (bitrate > highestBitrate) {
                highestBitrate = bitrate;
                highestBitrateModel = model;
            }
        }
    }

    if (highestBitrateModel) {
        return @[ highestBitrateModel ];
    }

    return originalModels;
}

%end

// 直播间真实人数
%hook IESLiveUserSeqlistFragment

- (void)refreshVerticalUserCount:(id)arg1 horizontalUserCount:(id)arg2 trueValue:(NSInteger)trueValue {
    if ( trueValue > 0 && DYYYGetBool(@"DYYYEnableLiveRealCount") ) {
        NSString *realStr = [NSString stringWithFormat:@"%ld", (long)trueValue];
        %orig(realStr, realStr, trueValue);
    } else {
        %orig;
    }
}

%end

// 评论具体时间：仅在评论区作用域内生效，且直接输出格式化时间，杜绝作品文案/日常昵称等非评论页面泄漏 10 位裸时间戳
static _Thread_local NSInteger tDYYYInCommentTimeScope = 0;

static NSString *DYYYFormatExactTimestamp(double timestamp) {
    double seconds = (timestamp > 100000000000.0) ? (timestamp / 1000.0) : timestamp;
    if (seconds <= 0.0) {
        return nil;
    }
    NSMutableDictionary *threadDict = [[NSThread currentThread] threadDictionary];
    NSDateFormatter *formatter = threadDict[@"DYYYExactTimeFormatter"];
    if (!formatter) {
        formatter = [[NSDateFormatter alloc] init];
        [formatter setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
        threadDict[@"DYYYExactTimeFormatter"] = formatter;
    }
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:seconds]];
}

%hook AWEDateTimeFormatter

+ (id)formattedDateForTimestamp:(double)timestamp {
    if (!DYYYGetBool(@"DYYYCommentExactTime")) {
        return %orig(timestamp);
    }
    if (tDYYYInCommentTimeScope > 0 || dyyyCommentViewVisible) {
        NSString *formatted = DYYYFormatExactTimestamp(timestamp);
        if (formatted.length > 0) {
            return formatted;
        }
    }
    return %orig(timestamp);
}

%end

%group DYYYCommentTimeComponentGroup
%hook AWECommentPanelListSwiftImpl_CommentCellTimeComponent

- (id)buildVirtualView:(id)view {
    tDYYYInCommentTimeScope++;
    id result = %orig(view);
    tDYYYInCommentTimeScope--;
    return result;
}

%end
%end

static BOOL DYYYIsViewInsideCommentPanel(UIView *view) {
    UIView *cur = view;
    for (int depth = 0; cur && depth < 12; depth++) {
        const char *name = class_getName([cur class]);
        if (name && (strstr(name, "Comment") != NULL || strstr(name, "comment") != NULL)) {
            return YES;
        }
        cur = cur.superview;
    }
    return NO;
}

static void DYYYClearCommentVirtualRenderedViewIfNeeded(id virtualSelf, id renderedView) {
    if (!DYYYGetBool(@"DYYYEnableCommentBlur") || ![renderedView isKindOfClass:[UIView class]]) {
        return;
    }
    const char *clsName = class_getName([virtualSelf class]);
    if (!clsName || strstr(clsName, "Comment") == NULL) {
        return;
    }
    UIView *v = (UIView *)renderedView;
    if (v.layer.cornerRadius >= 2.0) {
        return;
    }
    BOOL isFlat = [DYYYUtils isFlatCommentBackgroundColor:v.backgroundColor forView:v];
    if (!isFlat && v.layer.backgroundColor) {
        UIColor *lc = [UIColor colorWithCGColor:v.layer.backgroundColor];
        isFlat = [DYYYUtils isFlatCommentBackgroundColor:lc forView:v];
    }
    if (isFlat) {
        v.backgroundColor = [UIColor clearColor];
        v.layer.backgroundColor = [UIColor clearColor].CGColor;
        v.opaque = NO;
        v.layer.opaque = NO;
    }
}

%hook AWERLVirtualView

- (void)__updateMountedView:(id)view context:(id)context {
    %orig(view, context);
    DYYYClearCommentVirtualRenderedViewIfNeeded(self, view);
}

%end

%hook AWERLVirtualLabel

- (CGSize)layoutThatFits:(CGSize)fits {
    const char *clsName = class_getName([self class]);
    BOOL isCommentTime = (clsName && (strstr(clsName, "Comment") != NULL || strstr(clsName, "Time") != NULL));
    if (isCommentTime) {
        tDYYYInCommentTimeScope++;
    }
    CGSize res = %orig(fits);
    if (isCommentTime) {
        tDYYYInCommentTimeScope--;
    }
    return res;
}

- (void)updateAttributesForRenderedView:(id)view {
    %orig(view);
    DYYYClearCommentVirtualRenderedViewIfNeeded(self, view);
}

- (void)setText:(NSString *)text {
    if (!DYYYGetBool(@"DYYYCommentExactTime") || !text || text.length == 0) {
        %orig(text);
        return;
    }

    if ([text isEqualToString:@"回复"]) {
        %orig(@"");
        return;
    }

    NSError *error = nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"^(\\d{10,13})([\\s\\S]*)" options:0 error:&error];
    
    NSTextCheckingResult *match = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];

    if (match) {
        NSString *rawTs = [text substringWithRange:[match rangeAtIndex:1]];
        NSString *suffix = [text substringWithRange:[match rangeAtIndex:2]];
        
        long long ts = [rawTs longLongValue];
        
        if (ts > 100000000000) {
            ts = ts / 1000;
        }
        
        NSDate *date = [NSDate dateWithTimeIntervalSince1970:ts];
        NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
        [formatter setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
        NSString *formattedDate = [formatter stringFromDate:date];
        
        NSString *newText = [NSString stringWithFormat:@"%@%@", formattedDate, suffix];
        %orig(newText);
    } else {
        %orig(text);
    }
}

%end

%group DYYYCommentExactTimeGroup
%hook AWECommentSwiftBizUI_CommentInteractionBaseLabel

- (void)setText:(NSString *)text {
    %orig(text); // 先让系统把文本赋上去
    
    if (!DYYYGetBool(@"DYYYCommentExactTime")) {
        return;
    }

    UILabel *label = (UILabel *)self;
    if (!text || text.length == 0) return;

    // --- 1. 拦截翻译文本，将其绝对定位在屏幕右侧 100 像素 ---
    if ([text isEqualToString:@"翻译"] || [text isEqualToString:@"隐藏翻译"]) {
        CGRect currentFrame = label.frame;
        CGFloat screenWidth = [UIScreen mainScreen].bounds.size.width;
        // 重新计算 X 坐标：屏幕宽度 - 100 - 标签自身宽度
        currentFrame.origin.x = screenWidth - 100.0 - currentFrame.size.width;
        label.frame = currentFrame;
        return;
    }

    // --- 2. 拦截时间文本，如果不够宽则扩充宽度 ---
    UIFont *font = label.font;
    if (font) {
        CGFloat expectedWidth = ceilf([text sizeWithAttributes:@{NSFontAttributeName: font}].width);
        CGRect currentFrame = label.frame;
        
        // 如果当前宽度不够，并且不是尚未初始化的状态（>0），则强行修改并重新赋值
        if (currentFrame.size.width < expectedWidth && currentFrame.size.width > 0) {
            currentFrame.size.width = expectedWidth;
            label.frame = currentFrame; 
            label.clipsToBounds = NO;
        }
    }
}

- (void)setFrame:(CGRect)frame {
    if (!DYYYGetBool(@"DYYYCommentExactTime") || ![self respondsToSelector:@selector(text)]) {
        %orig(frame);
        return;
    }

    UILabel *label = (UILabel *)self;
    NSString *text = label.text;

    if (text && text.length > 0) {
        // --- 1. 拦截翻译文本，将其绝对定位在屏幕右侧 100 像素 ---
        if ([text isEqualToString:@"翻译"] || [text isEqualToString:@"隐藏翻译"]) {
            CGFloat screenWidth = [UIScreen mainScreen].bounds.size.width;
            frame.origin.x = screenWidth - 100.0 - frame.size.width;
        } 
        // --- 2. 拦截时间文本，如果不够宽则扩充宽度 ---
        else if ([self respondsToSelector:@selector(font)]) {
            UIFont *font = label.font;
            if (font) {
                CGFloat expectedWidth = ceilf([text sizeWithAttributes:@{NSFontAttributeName: font}].width);
                if (frame.size.width < expectedWidth && frame.size.width > 0) {
                    frame.size.width = expectedWidth;
                    label.clipsToBounds = NO;
                }
            }
        }
    }

    %orig(frame);
}

%end
%end

// 前面的AWEDateTimeFormatter会导致图文视频展开时间文本变成时间戳，这里处理下
%hook YYLabel

- (void)setBackgroundColor:(UIColor *)backgroundColor {
    UIView *selfView = (UIView *)self;
    if (DYYYGetBool(@"DYYYEnableCommentBlur") &&
        backgroundColor &&
        backgroundColor != [UIColor clearColor] &&
        selfView.layer.cornerRadius < 2.0 &&
        DYYYIsViewInsideCommentPanel(selfView) &&
        [DYYYUtils isFlatCommentBackgroundColor:backgroundColor forView:selfView]) {
        %orig([UIColor clearColor]);
        selfView.opaque = NO;
        selfView.layer.opaque = NO;
        return;
    }
    %orig(backgroundColor);
}

// 1. Hook 富文本赋值方法 (核心)
- (void)setAttributedText:(NSAttributedString *)attributedText {
    if (!DYYYGetBool(@"DYYYCommentExactTime") || !attributedText || attributedText.length == 0) {
        %orig(attributedText);
        return;
    }

    NSString *plainText = [attributedText string];

    NSError *error = nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"^(\\d{10,13})" options:0 error:&error];
    NSTextCheckingResult *match = [regex firstMatchInString:plainText options:0 range:NSMakeRange(0, plainText.length)];

    if (match) {
        NSString *rawTs = [plainText substringWithRange:[match rangeAtIndex:1]];
        long long ts = [rawTs longLongValue];
        
        if (ts > 100000000000) {
            ts = ts / 1000;
        }
        
        NSDate *date = [NSDate dateWithTimeIntervalSince1970:ts];
        NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
        [formatter setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
        NSString *formattedDate = [formatter stringFromDate:date];
        
        NSMutableAttributedString *newAttrStr = [attributedText mutableCopy];
        [newAttrStr replaceCharactersInRange:[match rangeAtIndex:1] withString:formattedDate];
        
        %orig(newAttrStr);
    } else {
        %orig(attributedText);
    }
}

%end

// 禁用自动进入直播间
%hook AWELiveGuideElement

- (BOOL)enableAutoEnterRoom {
    if (DYYYGetBool(@"DYYYDisableAutoEnterLive")) {
        return NO;
    }
    return %orig;
}

- (BOOL)enableNewAutoEnter {
    if (DYYYGetBool(@"DYYYDisableAutoEnterLive")) {
        return NO;
    }
    return %orig;
}

%end

%hook AWEFeedChannelManager

- (void)reloadChannelWithChannelModels:(id)arg1 currentChannelIDList:(id)arg2 reloadType:(id)arg3 selectedChannelID:(id)arg4 {
    NSArray *channelModels = arg1;
    NSMutableArray *newChannelModels = [NSMutableArray array];
    NSArray *currentChannelIDList = arg2;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableArray *newCurrentChannelIDList = [NSMutableArray arrayWithArray:currentChannelIDList];

    if (!arg1 || !arg2) {
        %orig(arg1, arg2, arg3, arg4);
        return;
    }

    if (![channelModels isKindOfClass:[NSArray class]] || ![currentChannelIDList isKindOfClass:[NSArray class]]) {
        %orig(arg1, arg2, arg3, arg4);
        return;
    }

    if (channelModels.count == 0) {
        %orig(arg1, arg2, arg3, arg4);
        return;
    }

    for (AWEHPTopTabItemModel *tabItemModel in channelModels) {
        NSString *channelID = tabItemModel.channelID;
        BOOL isHideChannel = NO;

        if ([channelID isEqualToString:@"homepage_hot_container"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHideHotContainer"];
        } else if ([channelID isEqualToString:@"homepage_follow"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHideFollow"];
        } else if ([channelID isEqualToString:@"homepage_mall"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHideMall"];
        } else if ([channelID isEqualToString:@"homepage_nearby"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHideNearby"];
        } else if ([channelID isEqualToString:@"homepage_groupon"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHideGroupon"];
        } else if ([channelID isEqualToString:@"homepage_tablive"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHideTabLive"];
        } else if ([channelID isEqualToString:@"homepage_pad_hot"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHidePadHot"];
        } else if ([channelID isEqualToString:@"homepage_hangout"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHideHangout"];
        } else if ([channelID isEqualToString:@"homepage_familiar"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHideFriend"];
        } else if ([channelID isEqualToString:@"homepage_playlet_stream"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHidePlaylet"];
        } else if ([channelID isEqualToString:@"homepage_pad_cinema"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHideCinema"];
        } else if ([channelID isEqualToString:@"homepage_pad_kids_v2"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHideKidsV2"];
        } else if ([channelID isEqualToString:@"homepage_pad_game"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHideGame"];
        } else if ([channelID isEqualToString:@"homepage_mediumvideo"]) {
            isHideChannel = [defaults boolForKey:@"DYYYHideMediumVideo"];
        }

        if (!isHideChannel) {
            [newChannelModels addObject:tabItemModel];
        } else {
            [newCurrentChannelIDList removeObject:channelID];
        }
    }

    %orig(newChannelModels, newCurrentChannelIDList, arg3, arg4);
}

%end

%hook AWELandscapeFeedViewController
- (void)viewDidLoad {
    %orig;

    // 尝试优先走属性
    gFeedCV = self.collectionView;

    // 保险起见再fallback,遍历 subviews
    if (!gFeedCV) {
        gFeedCV = [DYYYUtils findSubviewOfClass:[UICollectionView class] inContainer:self.view];
    }
}
%end

%hook UICollectionView

// 拦截手指拖动
- (void)handlePan:(UIPanGestureRecognizer *)pan {

    /* 仅处理横屏Feed列表。其余collectionView直接走系统逻辑 */
    if (self != gFeedCV || !DYYYGetBool(@"DYYYVideoGesture")) {
        %orig;
        return;
    }

    /* 取触点坐标、手势状态 */
    CGPoint loc = [pan locationInView:self];
    CGFloat w = self.bounds.size.width;
    CGFloat xPct = loc.x / w; // 0.0 ~ 1.0
    UIGestureRecognizerState st = pan.state;

    /* BEGAN：判定左右 20 % 区域 → 进入亮度 / 音量模式 */
    if (st == UIGestureRecognizerStateBegan) {

        gStartY = loc.y;

        if (xPct <= 0.20) { // 左边缘 → 亮度
            gMode = DYEdgeModeBrightness;
            gStartVal = [UIScreen mainScreen].brightness;

        } else if (xPct >= 0.80) { // 右边缘 → 音量
            gMode = DYEdgeModeVolume;
            gStartVal = [[objc_getClass("AVSystemController") sharedAVSystemController] volumeForCategory:@"Audio/Video"];

        } else {
            gMode = DYEdgeModeNone; // 中间区域走原逻辑
        }
    }

    /* 调节阶段：左右边缘时吞掉滚动、修改亮度/音量 */
    if (gMode != DYEdgeModeNone) {

        if (st == UIGestureRecognizerStateChanged) {

            CGFloat delta = (gStartY - loc.y) / self.bounds.size.height; // ↑ 为正
            const CGFloat kScale = 2.0;                                  // 灵敏度
            float newVal = gStartVal + delta * kScale;
            newVal = fminf(fmaxf(newVal, 0.0), 1.0); // Clamp 0~1

            if (gMode == DYEdgeModeBrightness) {
                [UIScreen mainScreen].brightness = newVal;
                // 弹系统亮度 HUD
                [[%c(SBHUDController) sharedInstance] presentHUDWithIcon:@"Brightness" level:newVal];

            } else { // DYEdgeModeVolume
                // iOS 18 音量控制 + 系统音量 HUD
                [[objc_getClass("AVSystemController") sharedAVSystemController] setVolumeTo:newVal forCategory:@"Audio/Video"];
            }

            // 吞掉滚动：归零 translation，防止内容位移
            [pan setTranslation:CGPointZero inView:self];
        }

        /* 结束／取消：状态复位 */
        if (st == UIGestureRecognizerStateEnded || st == UIGestureRecognizerStateCancelled || st == UIGestureRecognizerStateFailed) {
            gMode = DYEdgeModeNone;
        }

        return; // 左右边缘：彻底阻断 %orig，避免翻页
    }

    /* 中间区域：直接执行原先翻页逻辑 */
    %orig;
}

%end

%hook AWELeftSideBarAddChildTransitionObject

- (void)handleShowSliderPanGesture:(id)gr {
    if (DYYYGetBool(@"DYYYDisableSidebarGesture")) {
        return;
    }
    %orig(gr);
}

%end

static BOOL dyyyIsConfirmingFollow = NO;
static NSString *dyyyLastConfirmedFollowUserID = nil;
static CFAbsoluteTime dyyyLastConfirmedFollowTime = 0;
static NSString *const kDYYYInvisibleMaskName = @"DYYYInvisibleMask";
static char kDYYYDisabledFollowPromptKey;
static char kDYYYFollowPromptTouchedKey;
static char kDYYYHiddenByAvatarSwitchKey;
static char kDYYYAvatarOrigBorderWidthKey;
static char kDYYYAvatarOrigBgColorKey;

static UIView *DYYYGetExistingIvarView(id obj, const char *ivarName) {
    if (!obj || !ivarName) {
        return nil;
    }
    Ivar ivar = class_getInstanceVariable([obj class], ivarName);
    if (!ivar) {
        return nil;
    }
    id val = object_getIvar(obj, ivar);
    return [val isKindOfClass:[UIView class]] ? (UIView *)val : nil;
}

// 使用空 CALayer 遮罩实现视觉完全透明（0 像素绘制），同时完全保留视图及子视图的点击命中与手势响应
static void DYYYApplyInvisibleMask(UIView *view, BOOL shouldMask) {
    if (!view || ![view isKindOfClass:[UIView class]]) {
        return;
    }
    if (shouldMask) {
        if (![view.layer.mask.name isEqualToString:kDYYYInvisibleMaskName]) {
            CALayer *emptyMask = [CALayer layer];
            emptyMask.name = kDYYYInvisibleMaskName;
            emptyMask.frame = CGRectZero;
            view.layer.mask = emptyMask;
        }
    } else {
        if ([view.layer.mask.name isEqualToString:kDYYYInvisibleMaskName]) {
            view.layer.mask = nil;
        }
    }
}

static BOOL DYYYIsAvatarDecorationImageView(UIView *sub) {
    NSString *clsName = NSStringFromClass([sub class]);
    if (!clsName) {
        return NO;
    }
    NSArray<NSString *> *keepKeywords = @[ @"Live", @"Story", @"Ring", @"Follow", @"Prompt", @"Decorat", @"Mark", @"Plus", @"Add", @"Badge", @"Pendant" ];
    for (NSString *kw in keepKeywords) {
        if ([clsName rangeOfString:kw options:NSCaseInsensitiveSearch].location != NSNotFound) {
            return YES;
        }
    }
    return NO;
}

// 仅在渲染层隐藏头像按钮本身的头像图片与白边，不改动 hidden / alpha / userInteractionEnabled，彻底避免误藏或触发隐藏周边直播/日常/加号
static void DYYYSetAvatarOnlyHidden(UIView *view, BOOL shouldHide) {
    if (!view || ![view isKindOfClass:[UIView class]]) {
        return;
    }
    if (shouldHide) {
        if (![objc_getAssociatedObject(view, &kDYYYHiddenByAvatarSwitchKey) boolValue]) {
            objc_setAssociatedObject(view, &kDYYYHiddenByAvatarSwitchKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(view, &kDYYYAvatarOrigBorderWidthKey, @(view.layer.borderWidth), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (view.backgroundColor) {
                objc_setAssociatedObject(view, &kDYYYAvatarOrigBgColorKey, view.backgroundColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
        view.layer.borderWidth = 0.0;
        view.backgroundColor = [UIColor clearColor];

        if ([view isKindOfClass:[UIButton class]]) {
            UIButton *btn = (UIButton *)view;
            if (btn.imageView) {
                DYYYApplyInvisibleMask(btn.imageView, YES);
            }
            if ([btn respondsToSelector:@selector(imageContentView)]) {
                UIView *imgContent = nil;
                @try {
                    imgContent = [btn valueForKey:@"imageContentView"];
                } @catch (__unused NSException *exception) {
                }
                if ([imgContent isKindOfClass:[UIView class]]) {
                    DYYYApplyInvisibleMask(imgContent, YES);
                }
            }
        }
        for (UIView *sub in view.subviews) {
            if ([sub isKindOfClass:[UIImageView class]] && !DYYYIsAvatarDecorationImageView(sub)) {
                DYYYApplyInvisibleMask(sub, YES);
            }
        }
    } else if ([objc_getAssociatedObject(view, &kDYYYHiddenByAvatarSwitchKey) boolValue]) {
        objc_setAssociatedObject(view, &kDYYYHiddenByAvatarSwitchKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSNumber *origBorder = objc_getAssociatedObject(view, &kDYYYAvatarOrigBorderWidthKey);
        if (origBorder) {
            view.layer.borderWidth = [origBorder doubleValue];
            objc_setAssociatedObject(view, &kDYYYAvatarOrigBorderWidthKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        UIColor *origBg = objc_getAssociatedObject(view, &kDYYYAvatarOrigBgColorKey);
        if (origBg) {
            view.backgroundColor = origBg;
            objc_setAssociatedObject(view, &kDYYYAvatarOrigBgColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if ([view isKindOfClass:[UIButton class]]) {
            UIButton *btn = (UIButton *)view;
            if (btn.imageView) {
                DYYYApplyInvisibleMask(btn.imageView, NO);
            }
            if ([btn respondsToSelector:@selector(imageContentView)]) {
                UIView *imgContent = nil;
                @try {
                    imgContent = [btn valueForKey:@"imageContentView"];
                } @catch (__unused NSException *exception) {
                }
                if ([imgContent isKindOfClass:[UIView class]]) {
                    DYYYApplyInvisibleMask(imgContent, NO);
                }
            }
        }
        for (UIView *sub in view.subviews) {
            if ([sub isKindOfClass:[UIImageView class]]) {
                DYYYApplyInvisibleMask(sub, NO);
            }
        }
    }
}

static void DYYYSetFollowPromptRemoved(UIView *view, BOOL shouldRemove) {
    if (!view || ![view isKindOfClass:[UIView class]]) {
        return;
    }
    if (shouldRemove) {
        objc_setAssociatedObject(view, &kDYYYDisabledFollowPromptKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.hidden = YES;
        view.userInteractionEnabled = NO;
    } else if ([objc_getAssociatedObject(view, &kDYYYDisabledFollowPromptKey) boolValue]) {
        objc_setAssociatedObject(view, &kDYYYDisabledFollowPromptKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.hidden = NO;
        view.userInteractionEnabled = YES;
    }
}

static NSString *DYYYExtractUserID(AWEUserModel *author) {
    if (!author) {
        return nil;
    }
    @try {
        if ([author respondsToSelector:@selector(userID)]) {
            id uid = [author valueForKey:@"userID"];
            if ([uid isKindOfClass:[NSString class]] && ((NSString *)uid).length > 0) {
                return (NSString *)uid;
            }
        }
    } @catch (__unused NSException *exception) {
    }
    return nil;
}

static void DYYYShowFollowConfirmForUserIfNeeded(AWEUserModel *author, void (^proceedBlock)(void)) {
    if (!DYYYGetBool(@"DYYYFollowTips") || dyyyIsConfirmingFollow) {
        if (proceedBlock) {
            proceedBlock();
        }
        return;
    }

    NSString *authorUID = DYYYExtractUserID(author);
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - dyyyLastConfirmedFollowTime < 2.0) {
        if ((authorUID.length > 0 && [authorUID isEqualToString:dyyyLastConfirmedFollowUserID]) ||
            (authorUID.length == 0 && now - dyyyLastConfirmedFollowTime < 0.6)) {
            if (proceedBlock) {
                proceedBlock();
            }
            return;
        }
    }

    NSString *nickname = @"";
    NSString *signature = @"";
    NSString *avatarURL = @"";

    if (author) {
        @try {
            if ([author respondsToSelector:@selector(nickname)]) {
                nickname = [author valueForKey:@"nickname"] ?: @"";
            }
            if ([author respondsToSelector:@selector(signature)]) {
                signature = [author valueForKey:@"signature"] ?: @"";
            }
            if ([author respondsToSelector:@selector(avatarThumb)]) {
                AWEURLModel *avatarThumb = [author valueForKey:@"avatarThumb"];
                if (avatarThumb && avatarThumb.originURLList.count > 0) {
                    avatarURL = avatarThumb.originURLList.firstObject;
                }
            }
        } @catch (__unused NSException *exception) {
        }
    }

    NSString *messageContent = signature.length > 0 ? signature : @"";
    NSString *title = nickname.length > 0 ? nickname : @"关注确认";

    void (^showAlertBlock)(void) = ^{
      [DYYYBottomAlertView showAlertWithTitle:title
                                      message:messageContent
                                    avatarURL:avatarURL
                             cancelButtonText:@"取消"
                            confirmButtonText:@"关注"
                                 cancelAction:nil
                                  closeAction:nil
                                confirmAction:^{
                                  dyyyLastConfirmedFollowUserID = [authorUID copy];
                                  dyyyLastConfirmedFollowTime = CFAbsoluteTimeGetCurrent();
                                  dyyyIsConfirmingFollow = YES;
                                  if (proceedBlock) {
                                      proceedBlock();
                                  }
                                  dyyyIsConfirmingFollow = NO;
                                }];
    };

    if ([NSThread isMainThread]) {
        showAlertBlock();
    } else {
        dispatch_async(dispatch_get_main_queue(), showAlertBlock);
    }
}

static void DYYYShowFollowConfirmIfNeeded(id modelObj, void (^proceedBlock)(void)) {
    if (!DYYYGetBool(@"DYYYFollowTips") || dyyyIsConfirmingFollow) {
        if (proceedBlock) {
            proceedBlock();
        }
        return;
    }

    AWEUserModel *author = nil;
    if (modelObj && [modelObj isKindOfClass:NSClassFromString(@"AWEUserModel")]) {
        author = (AWEUserModel *)modelObj;
    } else if (modelObj && [modelObj isKindOfClass:NSClassFromString(@"AWEAwemeModel")]) {
        @try {
            author = [modelObj valueForKey:@"author"];
        } @catch (__unused NSException *exception) {
            author = nil;
        }
    }

    DYYYShowFollowConfirmForUserIfNeeded(author, proceedBlock);
}

static AWEUserModel *DYYYExtractUserFromProfileHeaderContext(id headerContext) {
    if (!headerContext) {
        return nil;
    }
    @try {
        if ([headerContext respondsToSelector:@selector(userModel)]) {
            id u = [headerContext valueForKey:@"userModel"];
            if (u && [u isKindOfClass:NSClassFromString(@"AWEUserModel")]) {
                return (AWEUserModel *)u;
            }
        }
    } @catch (__unused NSException *exception) {
    }
    return nil;
}

static AWEUserModel *DYYYExtractUserFromRelationContext(id relationContext) {
    if (!relationContext) {
        return nil;
    }
    if ([relationContext isKindOfClass:NSClassFromString(@"AWEUserModel")]) {
        return (AWEUserModel *)relationContext;
    }
    @try {
        if ([relationContext respondsToSelector:@selector(user)]) {
            id u = [relationContext valueForKey:@"user"];
            if (u && [u isKindOfClass:NSClassFromString(@"AWEUserModel")]) {
                return (AWEUserModel *)u;
            }
        }
    } @catch (__unused NSException *exception) {
    }
    return nil;
}

static BOOL DYYYIsUserUnfollowed(AWEUserModel *user) {
    if (!user) {
        return YES;
    }
    @try {
        if ([user respondsToSelector:@selector(followStatus)]) {
            NSNumber *status = [user valueForKey:@"followStatus"];
            if (status && [status integerValue] != 0) {
                return NO;
            }
        }
    } @catch (__unused NSException *exception) {
    }
    return YES;
}

%hook AWEPlayInteractionUserAvatarElement
- (void)onFollowViewClicked:(UITapGestureRecognizer *)gesture {
    id modelObj = [self respondsToSelector:@selector(model)] ? [self model] : nil;
    DYYYShowFollowConfirmIfNeeded(modelObj, ^{
      %orig(gesture);
    });
}
%end

%hook AWEPlayInteractionUserAvatarFollowController
- (void)onFollowViewClicked:(UITapGestureRecognizer *)gesture {
    id modelObj = [self respondsToSelector:@selector(model)] ? [self model] : nil;
    DYYYShowFollowConfirmIfNeeded(modelObj, ^{
      %orig(gesture);
    });
}
%end

// 41.7.0 兜底：视频播放页头像 ViewModel 层关注点击二次确认
%hook AWEPlayInteractionUserAvatarElementViewModel
- (void)onFollowViewClicked:(id)clicked {
    id modelObj = nil;
    @try {
        if ([self respondsToSelector:@selector(model)]) {
            modelObj = [self valueForKey:@"model"];
        }
    } @catch (__unused NSException *exception) {
    }
    DYYYShowFollowConfirmIfNeeded(modelObj, ^{
      %orig(clicked);
    });
}
%end

// 41.7.0 适配：个人主页关系按钮状态机（点击「关注」前先拦截，避免 UI 闪烁）
%hook AWEUserButtonStateMachine
- (void)clickButton {
    if (!DYYYGetBool(@"DYYYFollowTips") || dyyyIsConfirmingFollow) {
        %orig;
        return;
    }
    AWEUserModel *user = [self respondsToSelector:@selector(userModel)] ? self.userModel : nil;
    if (!user || !DYYYIsUserUnfollowed(user)) {
        %orig;
        return;
    }
    DYYYShowFollowConfirmForUserIfNeeded(user, ^{
      %orig;
    });
}

- (void)accessibilityClickButton {
    if (!DYYYGetBool(@"DYYYFollowTips") || dyyyIsConfirmingFollow) {
        %orig;
        return;
    }
    AWEUserModel *user = [self respondsToSelector:@selector(userModel)] ? self.userModel : nil;
    if (!user || !DYYYIsUserUnfollowed(user)) {
        %orig;
        return;
    }
    DYYYShowFollowConfirmForUserIfNeeded(user, ^{
      %orig;
    });
}
%end

// 41.7.0 适配：个人主页（含顶部吸顶关注按钮）点击关注二次确认
%hook AWEProfileFollowAreaFollowComponent
- (void)handleFollowEventWithHeaderContext:(id)context enterMethod:(id)method fromTopButton:(BOOL)button completion:(id)completion {
    if (!DYYYGetBool(@"DYYYFollowTips") || dyyyIsConfirmingFollow) {
        %orig;
        return;
    }
    AWEUserModel *user = DYYYExtractUserFromProfileHeaderContext(context);
    if (!DYYYIsUserUnfollowed(user)) {
        // 已关注状态（如点击管理/取关菜单）不拦截
        %orig;
        return;
    }
    DYYYShowFollowConfirmForUserIfNeeded(user, ^{
      %orig(context, method, button, completion);
    });
}
%end

%hook AWEProfileFollowAreaFollowActionCoordinator
- (void)requireLoginThenFollowFromTopButton:(BOOL)button sourceTag:(long long)tag enterMethod:(id)method completion:(id)completion {
    if (!DYYYGetBool(@"DYYYFollowTips") || dyyyIsConfirmingFollow) {
        %orig;
        return;
    }
    AWEUserModel *user = DYYYExtractUserFromProfileHeaderContext([self respondsToSelector:@selector(headerContext)] ? self.headerContext : nil);
    DYYYShowFollowConfirmForUserIfNeeded(user, ^{
      %orig(button, tag, method, completion);
    });
}

- (void)p_followFromTopButton:(BOOL)button completion:(id)completion {
    if (!DYYYGetBool(@"DYYYFollowTips") || dyyyIsConfirmingFollow) {
        %orig;
        return;
    }
    AWEUserModel *user = DYYYExtractUserFromProfileHeaderContext([self respondsToSelector:@selector(headerContext)] ? self.headerContext : nil);
    DYYYShowFollowConfirmForUserIfNeeded(user, ^{
      %orig(button, completion);
    });
}
%end

// 41.7.0 全局兜底：拦截统一关注服务入口，覆盖所有用户主页（含 V1/V2/顶栏/推荐卡片等全部关注入口）
%hook AWEConcernRelation
+ (void)follow:(id)follow completion:(id)completion {
    if (!DYYYGetBool(@"DYYYFollowTips") || dyyyIsConfirmingFollow) {
        %orig;
        return;
    }
    AWEUserModel *user = DYYYExtractUserFromRelationContext(follow);
    DYYYShowFollowConfirmForUserIfNeeded(user, ^{
      %orig(follow, completion);
    });
}

+ (void)follow:(id)follow completionWithErrorToastControl:(id)control {
    if (!DYYYGetBool(@"DYYYFollowTips") || dyyyIsConfirmingFollow) {
        %orig;
        return;
    }
    AWEUserModel *user = DYYYExtractUserFromRelationContext(follow);
    DYYYShowFollowConfirmForUserIfNeeded(user, ^{
      %orig(follow, control);
    });
}
%end

// 41.7.0 适配：右侧头像关注按钮由 AWEPlayInteractionUserAvatarFollowPromptController 处理
// 注意：未开启加号开关时零干预（绝不触发懒加载 getter），且 DYYYHideAvatarButton 绝不联动加号
%hook AWEPlayInteractionUserAvatarFollowPromptController
%new
- (void)dyyy_applyFollowPromptVisibility {
    BOOL removePrompt = DYYYGetBool(@"DYYYHideFollowPromptView");
    BOOL hideAddOnly = DYYYGetBool(@"DYYYHideLOTAnimationView");
    BOOL wasTouched = [objc_getAssociatedObject(self, &kDYYYFollowPromptTouchedKey) boolValue];

    if (!removePrompt && !hideAddOnly && !wasTouched) {
        return;
    }

    // 仅读取已创建的 ivar，避免调用懒加载 getter 破坏抖音原生动画/点击状态
    UIView *promptView = DYYYGetExistingIvarView(self, "_followPromptView");
    UIView *addView = DYYYGetExistingIvarView(self, "_followAddView");
    UIView *addImgView = DYYYGetExistingIvarView(self, "_followAddImageView");
    UIView *animView = DYYYGetExistingIvarView(self, "_followAnimationView");
    UIView *staticAnimView = DYYYGetExistingIvarView(self, "_staticFollowAnimationView");

    if (removePrompt) {
        objc_setAssociatedObject(self, &kDYYYFollowPromptTouchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // 完全移除：隐藏且禁用点击（记录标记以便关闭开关后自动恢复）
        DYYYApplyInvisibleMask(promptView, NO);
        DYYYApplyInvisibleMask(addView, NO);
        DYYYApplyInvisibleMask(addImgView, NO);
        DYYYApplyInvisibleMask(animView, NO);
        DYYYApplyInvisibleMask(staticAnimView, NO);
        DYYYSetFollowPromptRemoved(promptView, YES);
        DYYYSetFollowPromptRemoved(addView, YES);
        DYYYSetFollowPromptRemoved(addImgView, YES);
        DYYYSetFollowPromptRemoved(animView, YES);
        DYYYSetFollowPromptRemoved(staticAnimView, YES);
    } else if (hideAddOnly) {
        objc_setAssociatedObject(self, &kDYYYFollowPromptTouchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // 先恢复之前可能被「移除头像加号」禁用的状态，再仅通过空遮罩实现视觉隐藏，保留原点击热区与二次确认
        DYYYSetFollowPromptRemoved(promptView, NO);
        DYYYSetFollowPromptRemoved(addView, NO);
        DYYYSetFollowPromptRemoved(addImgView, NO);
        DYYYSetFollowPromptRemoved(animView, NO);
        DYYYSetFollowPromptRemoved(staticAnimView, NO);
        DYYYApplyInvisibleMask(promptView, YES);
        DYYYApplyInvisibleMask(addView, YES);
        DYYYApplyInvisibleMask(addImgView, YES);
        DYYYApplyInvisibleMask(animView, YES);
        DYYYApplyInvisibleMask(staticAnimView, YES);
    } else {
        // 仅在之前被插件修改过的情况下恢复原状
        objc_setAssociatedObject(self, &kDYYYFollowPromptTouchedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DYYYApplyInvisibleMask(promptView, NO);
        DYYYApplyInvisibleMask(addView, NO);
        DYYYApplyInvisibleMask(addImgView, NO);
        DYYYApplyInvisibleMask(animView, NO);
        DYYYApplyInvisibleMask(staticAnimView, NO);
        DYYYSetFollowPromptRemoved(promptView, NO);
        DYYYSetFollowPromptRemoved(addView, NO);
        DYYYSetFollowPromptRemoved(addImgView, NO);
        DYYYSetFollowPromptRemoved(animView, NO);
        DYYYSetFollowPromptRemoved(staticAnimView, NO);
    }
}

- (void)setUp {
    %orig;
    [self dyyy_applyFollowPromptVisibility];
}

- (void)layoutElementView {
    %orig;
    [self dyyy_applyFollowPromptVisibility];
}

- (void)updateFollowStatus {
    %orig;
    [self dyyy_applyFollowPromptVisibility];
}

- (void)updateFollowStatusByUserAction:(BOOL)action {
    %orig;
    [self dyyy_applyFollowPromptVisibility];
}

- (void)showFollowAddView:(BOOL)show {
    %orig;
    [self dyyy_applyFollowPromptVisibility];
}

- (void)updateFollowPromptLayout {
    %orig;
    [self dyyy_applyFollowPromptVisibility];
}

- (void)viewController_willDisplay {
    %orig;
    [self dyyy_applyFollowPromptVisibility];
}

- (void)_ensureStaticFollowAnimationView {
    %orig;
    [self dyyy_applyFollowPromptVisibility];
}

- (void)onFollowViewClicked:(id)clicked {
    if (DYYYGetBool(@"DYYYHideFollowPromptView")) {
        return;
    }
    id modelObj = nil;
    @try {
        id ctx = [self respondsToSelector:@selector(userAvatarContext)] ? self.userAvatarContext : nil;
        if (ctx && [ctx respondsToSelector:@selector(model)]) {
            modelObj = [ctx valueForKey:@"model"];
        }
    } @catch (__unused NSException *exception) {
    }
    DYYYShowFollowConfirmIfNeeded(modelObj, ^{
      %orig(clicked);
    });
}

- (void)followPromptViewClicked:(id)clicked {
    if (DYYYGetBool(@"DYYYHideFollowPromptView")) {
        return;
    }
    id modelObj = nil;
    @try {
        id ctx = [self respondsToSelector:@selector(userAvatarContext)] ? self.userAvatarContext : nil;
        if (ctx && [ctx respondsToSelector:@selector(model)]) {
            modelObj = [ctx valueForKey:@"model"];
        }
    } @catch (__unused NSException *exception) {
    }
    DYYYShowFollowConfirmIfNeeded(modelObj, ^{
      %orig(clicked);
    });
}
%end

// 41.7.0 适配：静态加号动效视图视觉隐藏（保留点击）
%hook AWEPlayInteractionStaticFollowAnimationView
- (void)layoutSubviews {
    %orig;
    BOOL hideAddOnly = DYYYGetBool(@"DYYYHideLOTAnimationView") && !DYYYGetBool(@"DYYYHideFollowPromptView");
    DYYYApplyInvisibleMask(self, hideAddOnly);
}

- (void)prepareForDisplay {
    %orig;
    BOOL hideAddOnly = DYYYGetBool(@"DYYYHideLOTAnimationView") && !DYYYGetBool(@"DYYYHideFollowPromptView");
    DYYYApplyInvisibleMask(self, hideAddOnly);
}

- (void)resetToPlus {
    %orig;
    BOOL hideAddOnly = DYYYGetBool(@"DYYYHideLOTAnimationView") && !DYYYGetBool(@"DYYYHideFollowPromptView");
    DYYYApplyInvisibleMask(self, hideAddOnly);
}
%end

// 41.7.0 适配：仅隐藏头像按钮本体（avatarButton），绝不隐藏 AWEPlayInteractionUserProfileContainerView 或 avatarPicView 容器，避免误藏加号/光圈/直播等周边元素
%hook AWEPlayInteractionUserProfilePictureView
- (void)layoutSubviews {
    %orig;
    BOOL hideAvatar = DYYYGetBool(@"DYYYHideAvatarButton");
    if ([self respondsToSelector:@selector(avatarButton)] && self.avatarButton) {
        DYYYSetAvatarOnlyHidden(self.avatarButton, hideAvatar);
    }
}

- (void)configWithUser:(id)user enterFrom:(id)from {
    %orig;
    BOOL hideAvatar = DYYYGetBool(@"DYYYHideAvatarButton");
    if ([self respondsToSelector:@selector(avatarButton)] && self.avatarButton) {
        DYYYSetAvatarOnlyHidden(self.avatarButton, hideAvatar);
    }
}

- (void)configWithUser:(id)user enterFrom:(id)from awemodel:(id)awemodel {
    %orig;
    BOOL hideAvatar = DYYYGetBool(@"DYYYHideAvatarButton");
    if ([self respondsToSelector:@selector(avatarButton)] && self.avatarButton) {
        DYYYSetAvatarOnlyHidden(self.avatarButton, hideAvatar);
    }
}
%end

%hook AWEPlayInteractionUserAvatarMainBusinessController
%new
- (void)dyyy_applyMainAvatarHiddenIfNeeded {
    BOOL hideAvatar = DYYYGetBool(@"DYYYHideAvatarButton");
    @try {
        AWEPlayInteractionUserProfilePictureView *picView = [self respondsToSelector:@selector(avatarPicView)] ? self.avatarPicView : nil;
        if (picView && [picView respondsToSelector:@selector(avatarButton)] && picView.avatarButton) {
            DYYYSetAvatarOnlyHidden(picView.avatarButton, hideAvatar);
        }
    } @catch (__unused NSException *exception) {
    }
}

- (void)setUpMainView {
    %orig;
    [self dyyy_applyMainAvatarHiddenIfNeeded];
}

- (void)layoutElementView {
    %orig;
    [self dyyy_applyMainAvatarHiddenIfNeeded];
}

- (void)updateMainViewLayout {
    %orig;
    [self dyyy_applyMainAvatarHiddenIfNeeded];
}

- (void)updateAvatarButtonBorderWidth:(double)width {
    if (DYYYGetBool(@"DYYYHideAvatarButton")) {
        %orig(0.0);
        return;
    }
    %orig(width);
}

- (void)onUserAvatarViewClicked:(id)clicked {
    if (DYYYGetBool(@"DYYYHideAvatarButton")) {
        return;
    }
    %orig(clicked);
}
%end

// 41.7.0 适配：右侧头像元素仅隐藏 avatarButton 本体，绝不隐藏任何容器视图或周边元素
%hook AWEPlayInteractionUserAvatarOptElementElement
%new
- (void)dyyy_applyAvatarHiddenIfNeeded {
    BOOL hideAvatar = DYYYGetBool(@"DYYYHideAvatarButton");
    @try {
        AWEPlayInteractionUserAvatarContext *ctx = [self respondsToSelector:@selector(userAvatarContext)] ? self.userAvatarContext : nil;
        if (ctx && ctx.avatarPicAvatarButton) {
            DYYYSetAvatarOnlyHidden(ctx.avatarPicAvatarButton, hideAvatar);
        }
        if ([self respondsToSelector:@selector(getUserAvatarButton)]) {
            UIView *btn = [self getUserAvatarButton];
            if ([btn isKindOfClass:[UIView class]]) {
                DYYYSetAvatarOnlyHidden(btn, hideAvatar);
            }
        }
    } @catch (__unused NSException *exception) {
    }
}

- (void)layoutElementView {
    %orig;
    [self dyyy_applyAvatarHiddenIfNeeded];
}

- (void)setUpView {
    %orig;
    [self dyyy_applyAvatarHiddenIfNeeded];
}

- (void)viewController_willDisplay {
    %orig;
    [self dyyy_applyAvatarHiddenIfNeeded];
}
%end

%hook AWEFeedTopBarContainer
- (void)didMoveToSuperview {
    %orig;
    applyTopBarTransparency(self);
}
- (void)setAlpha:(CGFloat)alpha {
    NSString *transparentValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYTopBarTransparent"];
    if (transparentValue && transparentValue.length > 0) {
        CGFloat alphaValue = [transparentValue floatValue];
        if (alphaValue >= 0.0 && alphaValue <= 1.0) {
            CGFloat finalAlpha = (alphaValue < 0.011) ? 0.011 : alphaValue;
            %orig(finalAlpha);
        } else {
            %orig(1.0);
        }
    } else {
        %orig(1.0);
    }
}
%end

// 设置修改顶栏标题
%hook AWEHPTopTabItemTextContentView

- (void)layoutSubviews {
    %orig;
    NSDictionary<NSString *, NSString *> *titleMapping = DYYYTopTabTitleMapping();
    if (titleMapping.count == 0) {
        return;
    }

    NSString *accessibilityLabel = nil;
    if ([self.superview respondsToSelector:@selector(accessibilityLabel)]) {
        accessibilityLabel = self.superview.accessibilityLabel;
    }
    if (accessibilityLabel.length == 0) {
        return;
    }

    NSString *newTitle = titleMapping[accessibilityLabel];
    if (newTitle.length == 0) {
        return;
    }

    if ([self respondsToSelector:@selector(setContentText:)]) {
        [self setContentText:newTitle];
    } else {
        [self setValue:newTitle forKey:@"contentText"];
    }
}

%end

%hook AWEDanmakuContentLabel
- (void)setTextColor:(UIColor *)textColor {
    if (DYYYGetBool(@"DYYYEnableDanmuColor")) {
        NSString *danmuColor = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYDanmuColor"];
        if (DYYYGetBool(@"DYYYDanmuRainbowRotating")) {
            danmuColor = @"rainbow_rotating";
        }
        [DYYYUtils applyColorSettingsToLabel:self colorHexString:danmuColor];
    } else {
        %orig(textColor);
    }
}

- (void)setStrokeWidth:(double)strokeWidth {
    if (DYYYGetBool(@"DYYYEnableDanmuColor")) {
        %orig(FLT_MIN);
    } else {
        %orig(strokeWidth);
    }
}

- (void)setStrokeColor:(UIColor *)strokeColor {
    if (DYYYGetBool(@"DYYYEnableDanmuColor")) {
        %orig(nil);
    } else {
        %orig(strokeColor);
    }
}

%end

%hook XIGDanmakuPlayerView

- (id)initWithFrame:(CGRect)frame {
    id orig = %orig;

    ((UIView *)orig).tag = DYYY_IGNORE_GLOBAL_ALPHA_TAG;

    return orig;
}

- (void)setAlpha:(CGFloat)alpha {
    if (DYYYGetBool(@"DYYYCommentShowDanmaku") && alpha == 0.0) {
        return;
    } else {
        %orig(alpha);
    }
}

%end

%hook DDanmakuPlayerView

- (id)initWithFrame:(CGRect)frame {
    id orig = %orig;

    ((UIView *)orig).tag = DYYY_IGNORE_GLOBAL_ALPHA_TAG;

    return orig;
}

- (void)setAlpha:(CGFloat)alpha {
    if (DYYYGetBool(@"DYYYCommentShowDanmaku") && alpha == 0.0) {
        return;
    } else {
        %orig(alpha);
    }
}

%end

%hook AWEMarkView

- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideLocation")) {
        self.hidden = YES;
        return;
    }
}

%end

%group DYYYSettingsGesture

%hook UIWindow
- (instancetype)initWithFrame:(CGRect)frame {
    UIWindow *window = %orig(frame);
    if (window) {
        UILongPressGestureRecognizer *doubleFingerLongPressGesture = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleDoubleFingerLongPressGesture:)];
        doubleFingerLongPressGesture.numberOfTouchesRequired = 2;
        [window addGestureRecognizer:doubleFingerLongPressGesture];
    }
    return window;
}

%new
- (void)handleDoubleFingerLongPressGesture:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        UIViewController *rootViewController = self.rootViewController;
        if (rootViewController) {
            UIViewController *settingVC = [[DYYYSettingViewController alloc] init];

            if (settingVC) {
                BOOL isIPad = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
                if (@available(iOS 15.0, *)) {
                    if (!isIPad) {
                        settingVC.modalPresentationStyle = UIModalPresentationPageSheet;
                    } else {
                        settingVC.modalPresentationStyle = UIModalPresentationFullScreen;
                    }
                } else {
                    settingVC.modalPresentationStyle = UIModalPresentationFullScreen;
                }

                if (settingVC.modalPresentationStyle == UIModalPresentationFullScreen) {
                    UIButton *closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
                    [closeButton setTitle:@"关闭" forState:UIControlStateNormal];
                    closeButton.translatesAutoresizingMaskIntoConstraints = NO;

                    [settingVC.view addSubview:closeButton];

                    [NSLayoutConstraint activateConstraints:@[
                        [closeButton.trailingAnchor constraintEqualToAnchor:settingVC.view.trailingAnchor constant:-10],
                        [closeButton.topAnchor constraintEqualToAnchor:settingVC.view.topAnchor constant:40], [closeButton.widthAnchor constraintEqualToConstant:80],
                        [closeButton.heightAnchor constraintEqualToConstant:40]
                    ]];

                    [closeButton addTarget:self action:@selector(closeSettings:) forControlEvents:UIControlEventTouchUpInside];
                }

                UIView *handleBar = [[UIView alloc] init];
                handleBar.backgroundColor = [UIColor whiteColor];
                handleBar.layer.cornerRadius = 2.5;
                handleBar.translatesAutoresizingMaskIntoConstraints = NO;
                [settingVC.view addSubview:handleBar];

                [NSLayoutConstraint activateConstraints:@[
                    [handleBar.centerXAnchor constraintEqualToAnchor:settingVC.view.centerXAnchor], [handleBar.topAnchor constraintEqualToAnchor:settingVC.view.topAnchor constant:8],
                    [handleBar.widthAnchor constraintEqualToConstant:40], [handleBar.heightAnchor constraintEqualToConstant:5]
                ]];

                [rootViewController presentViewController:settingVC animated:YES completion:nil];
            }
        }
    }
}

%new
- (void)closeSettings:(UIButton *)button {
    [button.superview.window.rootViewController dismissViewControllerAnimated:YES completion:nil];
}

- (void)makeKeyAndVisible {
    %orig;

    if (!isFloatSpeedButtonEnabled)
        return;

    if (speedButton && ![speedButton isDescendantOfView:self]) {
        dispatch_async(dispatch_get_main_queue(), ^{
          [self addSubview:speedButton];
          [speedButton loadSavedPosition];
          [speedButton resetFadeTimer];
        });
    }
}
%end

%end

static CGFloat DYYYGetCustomCommentCornerRadius(BOOL *hasCustom) {
    id rawObj = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYCommentCornerRadius"];
    NSString *rawStr = nil;
    if ([rawObj isKindOfClass:[NSString class]]) {
        rawStr = [(NSString *)rawObj stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    } else if ([rawObj isKindOfClass:[NSNumber class]]) {
        rawStr = [(NSNumber *)rawObj stringValue];
    }
    if (rawStr.length == 0) {
        if (hasCustom) {
            *hasCustom = NO;
        }
        return -1.0;
    }
    double val = 0.0;
    NSScanner *scanner = [NSScanner scannerWithString:rawStr];
    if (![scanner scanDouble:&val] || !scanner.isAtEnd) {
        if (hasCustom) {
            *hasCustom = NO;
        }
        return -1.0;
    }
    if (val < 0.0) {
        val = 0.0;
    } else if (val > 60.0) {
        val = 60.0;
    }
    if (hasCustom) {
        *hasCustom = YES;
    }
    return (CGFloat)val;
}

static void DYYYApplyTopCornerRadiusToLayerView(UIView *view, CGFloat radius) {
    if (!view) {
        return;
    }
    if (view.layer.mask) {
        view.layer.mask = nil;
    }
    view.layer.cornerRadius = radius;
    view.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    view.layer.masksToBounds = YES;
    view.clipsToBounds = YES;
}

static void DYYYApplyCommentTopCornerRadiusIfNeeded(UIView *panelView) {
    if (!panelView || panelView.bounds.size.width <= 0.0) {
        return;
    }
    BOOL hasCustom = NO;
    CGFloat radius = DYYYGetCustomCommentCornerRadius(&hasCustom);
    if (!hasCustom) {
        return;
    }
    DYYYApplyTopCornerRadiusToLayerView(panelView, radius);
    // 同步处理全宽顶对齐子层（含毛玻璃层 tag==999 及抖音自带顶部圆角/mask 容器），避免内外圆角不一致露边
    CGFloat panelWidth = panelView.bounds.size.width;
    for (UIView *sub in panelView.subviews) {
        BOOL isBlur = ([sub isKindOfClass:[UIVisualEffectView class]] && sub.tag == 999);
        BOOL isTopFullWidth = (sub.bounds.size.width >= panelWidth - 4.0 && fabs(sub.frame.origin.y) <= 2.0);
        if (isBlur || (isTopFullWidth && (sub.layer.mask != nil || sub.layer.cornerRadius > 0.0))) {
            DYYYApplyTopCornerRadiusToLayerView(sub, radius);
        }
        if (isTopFullWidth) {
            for (UIView *child in sub.subviews) {
                BOOL childTopFull = (child.bounds.size.width >= panelWidth - 4.0 && fabs(child.frame.origin.y) <= 2.0);
                if (childTopFull && (child.layer.mask != nil || child.layer.cornerRadius > 0.0)) {
                    DYYYApplyTopCornerRadiusToLayerView(child, radius);
                }
            }
        }
    }
}

%hook AWEBaseListViewController
- (void)viewDidLayoutSubviews {
    %orig;
    [self applyBlurEffectIfNeeded];
}

%new
- (void)applyBlurEffectIfNeeded {
    NSString *clsName = NSStringFromClass([self class]) ?: @"";
    BOOL isInnerContainer = [self isKindOfClass:NSClassFromString(@"AWECommentPanelContainerSwiftImpl.CommentContainerInnerViewController")] ||
                            [clsName containsString:@"CommentContainerInnerViewController"];
    BOOL isCommentSubList = [clsName containsString:@"AWECommentPanelListSwiftImpl"] ||
                            [clsName containsString:@"CommentViewController"] ||
                            [clsName containsString:@"CommentVCHeaderContainerViewController"] ||
                            [clsName containsString:@"CommentInteractionContainerViewController"];

    if (DYYYGetBool(@"DYYYEnableCommentBlur")) {
        if (isInnerContainer) {
            // 动态获取用户设置的透明度
            float userTransparency = [[[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYCommentBlurTransparent"] floatValue];
            if (userTransparency <= 0 || userTransparency > 1) {
                userTransparency = 0.85f;
            }

            // 41.7.0 适配：先清掉上层列表/容器实心背景，再在底层挂载毛玻璃
            [DYYYUtils clearCommentPanelBackgroundsInView:self.view blurViewTag:999];
            [DYYYUtils applyBlurEffectToView:self.view transparency:userTransparency blurViewTag:999];
        } else if (isCommentSubList) {
            // 子评论列表/头部容器背景置透明，让父容器毛玻璃透出
            [DYYYUtils clearCommentPanelBackgroundsInView:self.view blurViewTag:999];
        }
    }

    // 评论区上半圆角自定义（无论是否开启毛玻璃均生效）
    if (isInnerContainer && self.isViewLoaded && self.view) {
        DYYYApplyCommentTopCornerRadiusIfNeeded(self.view);
    }
}
%end

%hook AWEFeedVideoButton
- (id)touchUpInsideBlock {
    id r = %orig;

    // 只有收藏按钮才显示确认弹窗
    if (DYYYGetBool(@"DYYYCollectTips") && [self.accessibilityLabel isEqualToString:@"收藏"]) {

        dispatch_async(dispatch_get_main_queue(), ^{
          [DYYYBottomAlertView showAlertWithTitle:@"收藏确认"
                                          message:@"是否确认/取消收藏？"
                                        avatarURL:nil
                                 cancelButtonText:nil
                                confirmButtonText:nil
                                     cancelAction:nil
                                      closeAction:nil
                                    confirmAction:^{
                                      if (r && [r isKindOfClass:NSClassFromString(@"NSBlock")]) {
                                          ((void (^)(void))r)();
                                      }
                                    }];
        });

        return nil;
    }

    return r;
}
%end

static void DYYYRefreshAllFloatingButtonsVisibility(void);
static void DYYYScheduleFloatingButtonsVisibilityRefresh(void);

static BOOL DYYYIsDarkOpaqueColor(UIColor *color) {
    if (!color) {
        return NO;
    }
    CGFloat h = 0, s = 0, v = 0, a = 0;
    if ([color getHue:&h saturation:&s brightness:&v alpha:&a]) {
        return (a > 0.05 && v < 0.25);
    }
    CGFloat w = 0;
    if ([color getWhite:&w alpha:&a]) {
        return (a > 0.05 && w < 0.25);
    }
    return NO;
}

static void DYYYClearProgressContainerDarkBackgrounds(UIView *container) {
    if (!container || !DYYYGetBool(@"DYYYEnableFullScreen")) {
        return;
    }
    if (DYYYIsDarkOpaqueColor(container.backgroundColor)) {
        container.backgroundColor = [UIColor clearColor];
    }
    Class gradientCls = NSClassFromString(@"AWEGradientView");
    for (UIView *subview in container.subviews) {
        if (gradientCls && [subview isKindOfClass:gradientCls]) {
            subview.hidden = YES;
            subview.alpha = 0.0;
            continue;
        }
        if ([subview isMemberOfClass:[UIView class]]) {
            if (!subview.backgroundColor || DYYYIsDarkOpaqueColor(subview.backgroundColor)) {
                subview.backgroundColor = [UIColor clearColor];
            }
            if (subview.layer.backgroundColor) {
                UIColor *layerColor = [UIColor colorWithCGColor:subview.layer.backgroundColor];
                if (DYYYIsDarkOpaqueColor(layerColor)) {
                    subview.layer.backgroundColor = [UIColor clearColor].CGColor;
                }
            }
        }
    }
}

%hook AWEPlayInteractionProgressContainerView

- (void)setBackgroundColor:(UIColor *)backgroundColor {
    if (DYYYGetBool(@"DYYYEnableFullScreen") && DYYYIsDarkOpaqueColor(backgroundColor)) {
        %orig([UIColor clearColor]);
        return;
    }
    %orig;
}

- (void)didAddSubview:(UIView *)subview {
    %orig;
    if (DYYYGetBool(@"DYYYEnableFullScreen") && [subview isMemberOfClass:[UIView class]]) {
        if (DYYYIsDarkOpaqueColor(subview.backgroundColor)) {
            subview.backgroundColor = [UIColor clearColor];
        }
    }
}

- (void)setAlpha:(CGFloat)alpha {
    BOOL isApplyingGlobal = (dyyyGlobalTransparencyMutationDepth > 0);
    if (!isApplyingGlobal) {
        objc_setAssociatedObject(self, &kDYYYGlobalTransparencyBaseAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(self, &kDYYYGlobalTransparencyContainerKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    CGFloat finalAlpha = alpha;
    if (!isApplyingGlobal && self.tag != DYYY_IGNORE_GLOBAL_ALPHA_TAG && gGlobalTransparency != kInvalidAlpha && !DYYYHasGlobalTransparencyAncestor(self)) {
        CGFloat clampedAlpha = MIN(MAX(alpha, 0.0), 1.0);
        finalAlpha = clampedAlpha * gGlobalTransparency;
    }

    if (fabs(self.alpha - finalAlpha) >= 0.01) {
        %orig(finalAlpha);
    }
}

- (void)didMoveToWindow {
    %orig;
    objc_setAssociatedObject(self, &kDYYYGlobalTransparencyContainerKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DYYYClearProgressContainerDarkBackgrounds(self);
    if (self.window) {
        [self dyyy_applyGlobalTransparency];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dyyy_applyGlobalTransparency) name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    } else {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    %orig;
}

- (void)layoutSubviews {
    %orig;
    DYYYClearProgressContainerDarkBackgrounds(self);
}

%end

%hook AWEFeedProgressSlider

- (void)setAlpha:(CGFloat)alpha {
    BOOL isApplyingGlobal = (dyyyGlobalTransparencyMutationDepth > 0);
    BOOL showScheduleDisplay = DYYYGetBool(@"DYYYShowScheduleDisplay");
    BOOL hideVideoProgress = DYYYGetBool(@"DYYYHideVideoProgress");

    if (showScheduleDisplay && hideVideoProgress) {
        %orig(0);
        return;
    }

    CGFloat baseAlpha = showScheduleDisplay ? 1.0 : alpha;
    if (!isApplyingGlobal) {
        objc_setAssociatedObject(self, &kDYYYGlobalTransparencyBaseAlphaKey, @(baseAlpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CGFloat finalAlpha = baseAlpha;
    if (!isApplyingGlobal && self.tag != DYYY_IGNORE_GLOBAL_ALPHA_TAG && gGlobalTransparency != kInvalidAlpha && !DYYYHasGlobalTransparencyAncestor(self)) {
        CGFloat clampedAlpha = MIN(MAX(baseAlpha, 0.0), 1.0);
        finalAlpha = clampedAlpha * gGlobalTransparency;
    }

    %orig(finalAlpha);
}

%new
- (void)dyyy_applyProgressGlobalTransparency {
    if (![NSThread isMainThread]) {
        __weak __typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
          [weakSelf dyyy_applyProgressGlobalTransparency];
        });
        return;
    }
    if (!self.window) {
        return;
    }

    BOOL showScheduleDisplay = DYYYGetBool(@"DYYYShowScheduleDisplay");
    BOOL hideVideoProgress = DYYYGetBool(@"DYYYHideVideoProgress");
    if (showScheduleDisplay && hideVideoProgress) {
        self.alpha = 0;
    } else if (!DYYYHasGlobalTransparencyAncestor(self)) {
        [self dyyy_applyGlobalTransparency];
    } else {
        NSNumber *stored = objc_getAssociatedObject(self, &kDYYYGlobalTransparencyBaseAlphaKey);
        CGFloat baseAlpha = stored ? stored.floatValue : 1.0;
        dyyyGlobalTransparencyMutationDepth++;
        self.alpha = showScheduleDisplay ? 1.0 : baseAlpha;
        dyyyGlobalTransparencyMutationDepth--;
    }

    UIView *parentView = self.superview;
    if (parentView) {
        CGFloat labelAlpha = (gGlobalTransparency != kInvalidAlpha && !DYYYHasGlobalTransparencyAncestor(parentView)) ? gGlobalTransparency : 1.0;
        UIView *leftLabel = [parentView viewWithTag:10001];
        UIView *rightLabel = [parentView viewWithTag:10002];
        if (leftLabel) {
            leftLabel.alpha = labelAlpha;
        }
        if (rightLabel) {
            rightLabel.alpha = labelAlpha;
        }
    }
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) {
        [self dyyy_applyProgressGlobalTransparency];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dyyy_applyProgressGlobalTransparency) name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    } else {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    %orig;
}

%new
- (NSString *)dyyy_formatTimeFromSeconds:(CGFloat)seconds {
    CGFloat safeSeconds = seconds;
    if (safeSeconds < 0) {
        safeSeconds = 0;
    }

    NSInteger total = (NSInteger)floor(safeSeconds);
    NSInteger hours = total / 3600;
    NSInteger minutes = (total % 3600) / 60;
    NSInteger secs = total % 60;

    if (hours > 0) {
        return [NSString stringWithFormat:@"%02ld:%02ld:%02ld", (long)hours, (long)minutes, (long)secs];
    }
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)minutes, (long)secs];
}

%new
- (CGFloat)dyyy_modelDurationInSeconds {
    id delegate = self.progressSliderDelegate;
    if (!delegate || ![delegate respondsToSelector:@selector(model)]) {
        return 0;
    }

    id model = [delegate valueForKey:@"model"];
    if (!model || ![model respondsToSelector:@selector(videoDuration)]) {
        return 0;
    }

    CGFloat videoDurationMs = [[model valueForKey:@"videoDuration"] doubleValue];
    if (videoDurationMs <= 0) {
        return 0;
    }
    return videoDurationMs / 1000.0;
}

%new
- (CGFloat)dyyy_scheduleVerticalOffset {
    CGFloat verticalOffset = -12.5;
    NSString *offsetValueString = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYTimelineVerticalPosition"];
    if (offsetValueString.length > 0) {
        CGFloat configuredOffset = [offsetValueString floatValue];
        if (configuredOffset != 0) {
            verticalOffset = configuredOffset;
        }
    }
    return verticalOffset;
}

%new
- (void)dyyy_removeScheduleLabels {
    UIView *parentView = self.superview;
    if (!parentView) {
        return;
    }
    [parentView layoutIfNeeded];
    [self layoutIfNeeded];
    [[parentView viewWithTag:10001] removeFromSuperview];
    [[parentView viewWithTag:10002] removeFromSuperview];
}

%new
- (void)dyyy_updateScheduleLabelsWithCurrentTime:(CGFloat)currentTime totalDuration:(CGFloat)totalDuration {
    if (!DYYYGetBool(@"DYYYShowScheduleDisplay")) {
        [self dyyy_removeScheduleLabels];
        return;
    }

    if (![NSThread isMainThread]) {
        __weak __typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
          [weakSelf dyyy_updateScheduleLabelsWithCurrentTime:currentTime totalDuration:totalDuration];
        });
        return;
    }

    UIView *parentView = self.superview;
    if (!parentView) {
        return;
    }
    [parentView layoutIfNeeded];
    [self layoutIfNeeded];

    NSString *scheduleStyle = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYScheduleStyle"];
    BOOL showRightRemainingTime = [scheduleStyle isEqualToString:@"进度条右侧剩余"];
    BOOL showRightCompleteTime = [scheduleStyle isEqualToString:@"进度条右侧完整"];
    BOOL showLeftRemainingTime = [scheduleStyle isEqualToString:@"进度条左侧剩余"];
    BOOL showLeftCompleteTime = [scheduleStyle isEqualToString:@"进度条左侧完整"];

    BOOL shouldShowLeftLabel = !showRightRemainingTime && !showRightCompleteTime;
    BOOL shouldShowRightLabel = !showLeftRemainingTime && !showLeftCompleteTime;

    CGFloat modelDuration = [self dyyy_modelDurationInSeconds];
    CGFloat effectiveTotalDuration = totalDuration > 0 ? totalDuration : modelDuration;
    if (effectiveTotalDuration < 0) {
        effectiveTotalDuration = 0;
    }

    CGFloat effectiveCurrentTime = currentTime;
    if (effectiveCurrentTime < 0) {
        effectiveCurrentTime = 0;
    }
    if (effectiveTotalDuration > 0 && effectiveCurrentTime > effectiveTotalDuration) {
        effectiveCurrentTime = effectiveTotalDuration;
    }

    CGRect sliderFrameInParent = [self convertRect:self.bounds toView:parentView];
    if (CGRectGetWidth(sliderFrameInParent) <= 1.0 || CGRectGetHeight(sliderFrameInParent) <= 1.0) {
        return;
    }
    CGFloat labelYPosition = CGRectGetMinY(sliderFrameInParent) + [self dyyy_scheduleVerticalOffset];
    CGFloat labelHeight = 15.0;
    UIFont *labelFont = [UIFont systemFontOfSize:8];
    NSString *labelColorHex = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYProgressLabelColor"];

    UILabel *leftLabel = (UILabel *)[parentView viewWithTag:10001];
    if (leftLabel && ![leftLabel isKindOfClass:[UILabel class]]) {
        [leftLabel removeFromSuperview];
        leftLabel = nil;
    }

    if (shouldShowLeftLabel) {
        if (!leftLabel) {
            leftLabel = [[UILabel alloc] init];
            leftLabel.backgroundColor = [UIColor clearColor];
            leftLabel.tag = 10001;
            [parentView addSubview:leftLabel];
        }

        leftLabel.font = labelFont;
        NSString *newLeftText = nil;
        if (showLeftRemainingTime) {
            newLeftText = [self dyyy_formatTimeFromSeconds:MAX(effectiveTotalDuration - effectiveCurrentTime, 0)];
        } else if (showLeftCompleteTime) {
            newLeftText = [NSString stringWithFormat:@"%@/%@", [self dyyy_formatTimeFromSeconds:effectiveCurrentTime], [self dyyy_formatTimeFromSeconds:effectiveTotalDuration]];
        } else {
            newLeftText = [self dyyy_formatTimeFromSeconds:effectiveCurrentTime];
        }

        if (![leftLabel.text isEqualToString:newLeftText]) {
            leftLabel.text = newLeftText;
        }
        [leftLabel sizeToFit];
        leftLabel.frame = CGRectMake(CGRectGetMinX(sliderFrameInParent), labelYPosition, CGRectGetWidth(leftLabel.bounds), labelHeight);
        [DYYYUtils applyColorSettingsToLabel:leftLabel colorHexString:labelColorHex];
        CGFloat labelAlpha = (gGlobalTransparency != kInvalidAlpha && !DYYYHasGlobalTransparencyAncestor(parentView)) ? gGlobalTransparency : 1.0;
        leftLabel.alpha = labelAlpha;
    } else {
        [leftLabel removeFromSuperview];
    }

    UILabel *rightLabel = (UILabel *)[parentView viewWithTag:10002];
    if (rightLabel && ![rightLabel isKindOfClass:[UILabel class]]) {
        [rightLabel removeFromSuperview];
        rightLabel = nil;
    }

    if (shouldShowRightLabel) {
        if (!rightLabel) {
            rightLabel = [[UILabel alloc] init];
            rightLabel.backgroundColor = [UIColor clearColor];
            rightLabel.tag = 10002;
            [parentView addSubview:rightLabel];
        }

        rightLabel.font = labelFont;
        NSString *newRightText = nil;
        if (showRightRemainingTime) {
            newRightText = [self dyyy_formatTimeFromSeconds:MAX(effectiveTotalDuration - effectiveCurrentTime, 0)];
        } else if (showRightCompleteTime) {
            newRightText = [NSString stringWithFormat:@"%@/%@", [self dyyy_formatTimeFromSeconds:effectiveCurrentTime], [self dyyy_formatTimeFromSeconds:effectiveTotalDuration]];
        } else {
            newRightText = [self dyyy_formatTimeFromSeconds:effectiveTotalDuration];
        }

        if (![rightLabel.text isEqualToString:newRightText]) {
            rightLabel.text = newRightText;
        }
        [rightLabel sizeToFit];
        CGFloat rightLabelX = MAX(CGRectGetMaxX(sliderFrameInParent) - CGRectGetWidth(rightLabel.bounds), CGRectGetMinX(sliderFrameInParent));
        rightLabel.frame = CGRectMake(rightLabelX, labelYPosition, CGRectGetWidth(rightLabel.bounds), labelHeight);
        [DYYYUtils applyColorSettingsToLabel:rightLabel colorHexString:labelColorHex];
        CGFloat labelAlpha = (gGlobalTransparency != kInvalidAlpha && !DYYYHasGlobalTransparencyAncestor(parentView)) ? gGlobalTransparency : 1.0;
        rightLabel.alpha = labelAlpha;
    } else {
        [rightLabel removeFromSuperview];
    }
}

- (void)setLimitUpperActionArea:(BOOL)arg1 {
    %orig;
    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
      [weakSelf dyyy_updateScheduleLabelsWithCurrentTime:0 totalDuration:0];
    });
}

- (void)setHidden:(BOOL)hidden {
    %orig;
    BOOL hideVideoProgress = DYYYGetBool(@"DYYYHideVideoProgress");
    BOOL showScheduleDisplay = DYYYGetBool(@"DYYYShowScheduleDisplay");
    if (hideVideoProgress && showScheduleDisplay && !hidden) {
        self.alpha = 0;
    }
}

%end

%hook AWEPlayInteractionTimestampElement

- (id)timestampLabel {
    UILabel *label = %orig;
    BOOL isEnableArea = DYYYGetBool(@"DYYYEnableArea");
    if (!isEnableArea) {
        return label;
    }

    NSString *labelColorHex = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYLabelColor"];
    if (DYYYGetBool(@"DYYYEnableRandomGradient")) {
        labelColorHex = @"random_gradient";
    }

    BOOL boldEnabled = DYYYGetBool(@"DYYYBoldTimestamp");
    if (boldEnabled && label.font) {
        UIFont *boldFont = [UIFont boldSystemFontOfSize:label.font.pointSize];
        label.font = boldFont;
    }

    NSString *cityCode = self.model.cityCode;
    NSString *regionCode = nil;
    if ([self.model respondsToSelector:@selector(region)]) {
        regionCode = [self.model performSelector:@selector(region)];
    }

    if (cityCode && ([cityCode isEqualToString:@"0"] || [cityCode integerValue] == 0)) {
        cityCode = nil;
    }

    static NSCache *locationCache;
    static NSMutableSet *inFlight;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        locationCache = [[NSCache alloc] init];
        locationCache.countLimit = 100;
        inFlight = [[NSMutableSet alloc] init];
    });

    void (^updateLabelWithLocation)(UILabel *, NSString *) = ^(UILabel *lbl, NSString *location) {
        if (location.length == 0) return;

        NSString *currentText = lbl.text ?: @"";
        if ([currentText containsString:location]) return;

        if ([currentText containsString:@"IP属地："]) {
            NSRange range = [currentText rangeOfString:@"IP属地："];
            NSString *baseText = [currentText substringToIndex:range.location];
            lbl.text = [NSString stringWithFormat:@"%@IP属地：%@", baseText, location];
        } else if (currentText.length > 0) {
            lbl.text = [NSString stringWithFormat:@"%@  IP属地：%@", currentText, location];
        }

        [DYYYUtils applyColorSettingsToLabel:lbl colorHexString:labelColorHex];
    };

    if (cityCode.length == 0 && regionCode.length == 0) {
        updateLabelWithLocation(label, @"未知地区");
        return label;
    }

    NSString *cacheKey = cityCode.length > 0 ? cityCode : regionCode;

    NSString *cachedLocation = [locationCache objectForKey:cacheKey];
    if (cachedLocation) {
        updateLabelWithLocation(label, cachedLocation);

        NSString *ipScaleValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYNicknameScale"];
        if (ipScaleValue.length > 0) {
            UIFont *originalFont = label.font;
            CGFloat offset = DYYYGetFloat(@"DYYYIPLabelVerticalOffset");
            if (offset > 0) {
                label.transform = CGAffineTransformMakeTranslation(0, -offset);
            } else {
                label.transform = CGAffineTransformMakeTranslation(0, -3);
            }
            label.font = originalFont;
        }
        return label;
    }

    NSString *displayLocation = nil;

    if (cityCode.length > 0) {
        displayLocation = [CityManager.sharedInstance getCityNameWithCode:cityCode];

        if (!displayLocation && regionCode.length > 0) {
            displayLocation = [CityManager.sharedInstance getCountryNameWithCode:regionCode];
        }

        if (!displayLocation) {
            @synchronized(inFlight) {
                if ([inFlight containsObject:cityCode]) {
                    return label;
                }
                [inFlight addObject:cityCode];
            }

            [CityManager fetchLocationWithGeonameId:cityCode completionHandler:^(NSDictionary *locationInfo, NSError *error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    @synchronized(inFlight) {
                        [inFlight removeObject:cityCode];
                    }

                    NSString *apiLocation = nil;

                    if (!error && locationInfo) {
                        NSString *cityName = locationInfo[@"adminName1"];
                        NSString *countryName = locationInfo[@"countryName"];

                        if (cityName && countryName) {
                            if ([cityName isEqualToString:countryName]) {
                                apiLocation = countryName;
                            } else {
                                apiLocation = [NSString stringWithFormat:@"%@ %@", countryName, cityName];
                            }
                        } else if (countryName) {
                            apiLocation = countryName;
                        } else if (cityName) {
                            apiLocation = cityName;
                        }
                    }

                    if (apiLocation) {
                        [locationCache setObject:apiLocation forKey:cacheKey];
                        updateLabelWithLocation(label, apiLocation);
                    }
                });
            }];

            return label;
        }
    }

    if (!displayLocation && !cityCode && regionCode.length > 0) {
        displayLocation = [CityManager.sharedInstance getCountryNameWithCode:regionCode];
    }

    if (!displayLocation) {
        displayLocation = @"未知地区";
        updateLabelWithLocation(label, displayLocation);
        return label;
    }

    [locationCache setObject:displayLocation forKey:cacheKey];
    updateLabelWithLocation(label, displayLocation);

    NSString *ipScaleValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYNicknameScale"];
    if (ipScaleValue.length > 0) {
        UIFont *originalFont = label.font;
        CGFloat offset = DYYYGetFloat(@"DYYYIPLabelVerticalOffset");
        if (offset > 0) {
            label.transform = CGAffineTransformMakeTranslation(0, -offset);
        } else {
            label.transform = CGAffineTransformMakeTranslation(0, -3);
        }
        label.font = originalFont;
    }
    return label;
}

+ (BOOL)shouldActiveWithData:(id)arg1 context:(id)arg2 {
    return DYYYGetBool(@"DYYYEnableArea");
}

%end

%hook AWEPlayInteractionProgressController

%new
- (void)dyyy_syncScheduleLabelsWithCurrentTime:(CGFloat)currentTime totalDuration:(CGFloat)totalDuration {
    if (!DYYYGetBool(@"DYYYShowScheduleDisplay")) {
        return;
    }

    id progressSlider = self.progressSlider;
    if (progressSlider && [progressSlider respondsToSelector:@selector(dyyy_updateScheduleLabelsWithCurrentTime:totalDuration:)]) {
        [progressSlider dyyy_updateScheduleLabelsWithCurrentTime:currentTime totalDuration:totalDuration];
    }

    if ([progressSlider isKindOfClass:[UIView class]]) {
        [(UIView *)progressSlider dyyy_updateScheduleLabelsLegacyWithCurrentTime:currentTime totalDuration:totalDuration model:self.model];
    }
}

- (void)updateProgressSliderWithTime:(CGFloat)arg1 totalDuration:(CGFloat)arg2 {
    %orig;
    [self dyyy_syncScheduleLabelsWithCurrentTime:arg1 totalDuration:arg2];
}

// 41.7.0 适配：开启首页全屏时彻底禁用进度条下方黑色托底视图（progressSliderUnderView）与底部渐变遮罩
static void DYYYHideProgressUnderViewIfNeeded(id owner) {
    if (!owner || !DYYYGetBool(@"DYYYEnableFullScreen")) {
        return;
    }
    if ([owner respondsToSelector:@selector(progressSliderUnderView)]) {
        id uv = [owner performSelector:@selector(progressSliderUnderView)];
        if ([uv isKindOfClass:[UIView class]]) {
            UIView *underView = (UIView *)uv;
            underView.hidden = YES;
            underView.alpha = 0.0;
            underView.backgroundColor = [UIColor clearColor];
        }
    }
}

- (BOOL)progressV4NeedUnderViewBackgroundColorBlack {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return NO;
    }
    return %orig;
}

- (BOOL)shouldUseTransparentProgressSliderUnderView {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return YES;
    }
    return %orig;
}

- (BOOL)shouldRemoveProgressSliderUnderView {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return YES;
    }
    return %orig;
}

- (BOOL)shouldHideProgressSliderUnderViewByAdapter {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return YES;
    }
    return %orig;
}

- (BOOL)isNeedHiddenProgressSliderUnderView {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return YES;
    }
    return %orig;
}

- (void)setProgressUnderViewColor {
    %orig;
    DYYYHideProgressUnderViewIfNeeded(self);
}

- (void)updateProgressSliderUnderView {
    %orig;
    DYYYHideProgressUnderViewIfNeeded(self);
}

- (double)transparentBottomBarOverlayHeight {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return 0.0;
    }
    return %orig;
}

- (void)showGradientBackgroundView {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        if ([self respondsToSelector:@selector(gradientBackgroundView)]) {
            UIView *gv = [self performSelector:@selector(gradientBackgroundView)];
            if ([gv isKindOfClass:[UIView class]]) {
                gv.hidden = YES;
                gv.alpha = 0.0;
            }
        }
        return;
    }
    %orig;
}

%end

%hook AWEDProgressFeedContainer

- (BOOL)progressV4NeedUnderViewBackgroundColorBlack {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return NO;
    }
    return %orig;
}

- (BOOL)shouldUseTransparentProgressSliderUnderView {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return YES;
    }
    return %orig;
}

- (BOOL)shouldRemoveProgressSliderUnderView {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return YES;
    }
    return %orig;
}

- (BOOL)shouldHideProgressSliderUnderViewByAdapter {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return YES;
    }
    return %orig;
}

- (BOOL)isNeedHiddenProgressSliderUnderView {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return YES;
    }
    return %orig;
}

- (void)setProgressUnderViewColor {
    %orig;
    DYYYHideProgressUnderViewIfNeeded(self);
}

- (void)refreshProgressUnderViewColorIfNeeded {
    %orig;
    DYYYHideProgressUnderViewIfNeeded(self);
}

- (void)viewDidAppear {
    %orig;
    DYYYHideProgressUnderViewIfNeeded(self);
}

- (void)setupProgressContainer {
    %orig;
    DYYYHideProgressUnderViewIfNeeded(self);
}

%end

%hook AWEDProgressStateChangeContainer

- (BOOL)isNeedHiddenProgressSliderUnderView {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return YES;
    }
    return %orig;
}

- (void)updateProgressSliderUnderView {
    %orig;
    DYYYHideProgressUnderViewIfNeeded(self);
}

%end

%hook AWEDProgressUIContainer

- (double)transparentBottomBarOverlayHeight {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return 0.0;
    }
    return %orig;
}

- (void)showGradientBackgroundView {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        if ([self respondsToSelector:@selector(gradientBackgroundView)] && self.gradientBackgroundView) {
            self.gradientBackgroundView.hidden = YES;
            self.gradientBackgroundView.alpha = 0.0;
        }
        return;
    }
    %orig;
}

%end

%hook AWEDProgressCoreContainer

- (BOOL)isNeedHiddenProgressSliderUnderView {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return YES;
    }
    return %orig;
}

%new
- (void)dyyy_syncScheduleLabelsWithCurrentTime:(CGFloat)currentTime totalDuration:(CGFloat)totalDuration {
    if (!DYYYGetBool(@"DYYYShowScheduleDisplay")) {
        return;
    }

    id progressSlider = self.progressSlider;
    if (progressSlider && [progressSlider respondsToSelector:@selector(dyyy_updateScheduleLabelsWithCurrentTime:totalDuration:)]) {
        [progressSlider dyyy_updateScheduleLabelsWithCurrentTime:currentTime totalDuration:totalDuration];
    }

    id model = nil;
    if ([self respondsToSelector:@selector(model)]) {
        model = [self valueForKey:@"model"];
    }

    if ([progressSlider isKindOfClass:[UIView class]]) {
        [(UIView *)progressSlider dyyy_updateScheduleLabelsLegacyWithCurrentTime:currentTime totalDuration:totalDuration model:model];
    }
}

- (void)updateProgressSliderWithTime:(CGFloat)arg1 totalDuration:(CGFloat)arg2 {
    %orig;
    [self dyyy_syncScheduleLabelsWithCurrentTime:arg1 totalDuration:arg2];
}

%end

%hook AWEPlayInteractionDescriptionScrollView

- (void)layoutSubviews {
    %orig;

    self.transform = CGAffineTransformIdentity;

    NSString *descriptionOffsetValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYDescriptionVerticalOffset"];
    CGFloat verticalOffset = 0;
    if (descriptionOffsetValue.length > 0) {
        verticalOffset = [descriptionOffsetValue floatValue];
    }

    UIView *parentView = self.superview;
    UIView *grandParentView = nil;

    if (parentView) {
        grandParentView = parentView.superview;
    }

    if (grandParentView && verticalOffset != 0) {
        CGAffineTransform translationTransform = CGAffineTransformMakeTranslation(0, verticalOffset);
        grandParentView.transform = translationTransform;
    }
}

%end

// 对新版文案的偏移（33.0以上）
%hook AWEPlayInteractionDescriptionLabel

static char kLongPressGestureKey;
static NSString *const kDYYYLongPressCopyEnabledKey = @"DYYYLongPressCopyTextEnabled";

- (void)didMoveToWindow {
    %orig;

    BOOL longPressCopyEnabled = DYYYGetBool(kDYYYLongPressCopyEnabledKey);

    if (![[NSUserDefaults standardUserDefaults] objectForKey:kDYYYLongPressCopyEnabledKey]) {
        longPressCopyEnabled = NO;
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:kDYYYLongPressCopyEnabledKey];
    }

    UIGestureRecognizer *existingGesture = objc_getAssociatedObject(self, &kLongPressGestureKey);
    if (existingGesture && !longPressCopyEnabled) {
        [self removeGestureRecognizer:existingGesture];
        objc_setAssociatedObject(self, &kLongPressGestureKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    if (longPressCopyEnabled && !objc_getAssociatedObject(self, &kLongPressGestureKey)) {
        UILongPressGestureRecognizer *highPriorityLongPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleHighPriorityLongPress:)];
        highPriorityLongPress.minimumPressDuration = 0.3;

        [self addGestureRecognizer:highPriorityLongPress];

        UIView *currentView = self;
        while (currentView.superview) {
            currentView = currentView.superview;

            for (UIGestureRecognizer *recognizer in currentView.gestureRecognizers) {
                if ([recognizer isKindOfClass:[UILongPressGestureRecognizer class]] || [recognizer isKindOfClass:[UIPinchGestureRecognizer class]]) {
                    [recognizer requireGestureRecognizerToFail:highPriorityLongPress];
                }
            }
        }

        objc_setAssociatedObject(self, &kLongPressGestureKey, highPriorityLongPress, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%new
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    if ([gestureRecognizer.view isEqual:self] && [gestureRecognizer isKindOfClass:[UILongPressGestureRecognizer class]]) {
        return NO;
    }
    return YES;
}

%new
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    if ([gestureRecognizer.view isEqual:self] && [gestureRecognizer isKindOfClass:[UILongPressGestureRecognizer class]]) {
        return YES;
    }
    return NO;
}

%new
- (void)handleHighPriorityLongPress:(UILongPressGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer.state == UIGestureRecognizerStateBegan) {

        NSString *description = self.text;

        if (description.length > 0) {
            [[UIPasteboard generalPasteboard] setString:description];
            [DYYYToast showSuccessToastWithMessage:@"视频文案已复制"];
        }
    }
}

- (void)layoutSubviews {
    %orig;

    self.transform = CGAffineTransformIdentity;

    NSString *descriptionOffsetValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYDescriptionVerticalOffset"];
    CGFloat verticalOffset = 0;
    if (descriptionOffsetValue.length > 0) {
        verticalOffset = [descriptionOffsetValue floatValue];
    }

    UIView *parentView = self.superview;
    UIView *grandParentView = nil;

    if (parentView) {
        grandParentView = parentView.superview;
    }

    if (grandParentView && verticalOffset != 0) {
        CGAffineTransform translationTransform = CGAffineTransformMakeTranslation(0, verticalOffset);
        grandParentView.transform = translationTransform;
    }
}

%end

%hook AWEUserNameLabel

- (void)layoutSubviews {
    %orig;

    self.transform = CGAffineTransformIdentity;

    // 添加垂直偏移支持（41.7.0 改为向上遍历查找 AWEBaseElementView，兼容层级变化）
    NSString *verticalOffsetValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYNicknameVerticalOffset"];
    CGFloat verticalOffset = 0;
    if (verticalOffsetValue.length > 0) {
        verticalOffset = [verticalOffsetValue floatValue];
    }
    if (fabs(verticalOffset) < 0.01) {
        return;
    }

    Class baseElementClass = %c(AWEBaseElementView);
    UIView *targetContainer = nil;
    UIView *cur = self.superview;
    for (int depth = 0; cur && depth < 6; depth++) {
        if (baseElementClass && [cur.superview isKindOfClass:baseElementClass]) {
            targetContainer = cur;
            break;
        }
        cur = cur.superview;
    }

    if (targetContainer && ![targetContainer isKindOfClass:%c(AWEElementStackView)]) {
        // 若父级容器已被 AWEPlayInteractionStandardAuthorElement 偏移过，避免重复叠加
        if (fabs(targetContainer.transform.ty - verticalOffset) > 0.1) {
            CGRect scaledFrame = targetContainer.frame;
            CGFloat translationX = (targetContainer == self.superview.superview) ? -scaledFrame.origin.x : targetContainer.transform.tx;
            targetContainer.transform = CGAffineTransformMakeTranslation(translationX, verticalOffset);
        }
    }
}

%end

// 41.7.0 适配：Feed 作者昵称由 AWEPlayInteractionStandardAuthorElement 的 authorContainerView 承载
%hook AWEPlayInteractionStandardAuthorElement

- (void)layoutElementView {
    %orig;
    NSString *verticalOffsetValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYNicknameVerticalOffset"];
    CGFloat verticalOffset = verticalOffsetValue.length > 0 ? [verticalOffsetValue floatValue] : 0;
    UIView *container = [self respondsToSelector:@selector(authorContainerView)] ? self.authorContainerView : nil;
    if (!container) {
        return;
    }
    if (fabs(verticalOffset) >= 0.01) {
        container.transform = CGAffineTransformMakeTranslation(0, verticalOffset);
    } else if (!CGAffineTransformIsIdentity(container.transform)) {
        container.transform = CGAffineTransformIdentity;
    }
}

- (void)updateAuthorLabel {
    %orig;
    NSString *verticalOffsetValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYNicknameVerticalOffset"];
    CGFloat verticalOffset = verticalOffsetValue.length > 0 ? [verticalOffsetValue floatValue] : 0;
    UIView *container = [self respondsToSelector:@selector(authorContainerView)] ? self.authorContainerView : nil;
    if (container && fabs(verticalOffset) >= 0.01) {
        container.transform = CGAffineTransformMakeTranslation(0, verticalOffset);
    }
}

- (void)viewController_willDisplay {
    %orig;
    NSString *verticalOffsetValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYNicknameVerticalOffset"];
    CGFloat verticalOffset = verticalOffsetValue.length > 0 ? [verticalOffsetValue floatValue] : 0;
    UIView *container = [self respondsToSelector:@selector(authorContainerView)] ? self.authorContainerView : nil;
    if (container && fabs(verticalOffset) >= 0.01) {
        container.transform = CGAffineTransformMakeTranslation(0, verticalOffset);
    }
}

%end

%hook AWEFeedVideoButton

- (void)setImage:(id)arg1 {
    UIImage *imageToApply = arg1;
    NSString *nameString = nil;

    if ([self respondsToSelector:@selector(imageNameString)]) {
        IMP imp = [self methodForSelector:@selector(imageNameString)];
        if (imp) {
            NSString *(*func)(id, SEL) = (NSString * (*)(id, SEL)) imp;
            if (func) {
                nameString = func(self, @selector(imageNameString));
            }
        }
    }

    NSString *customFileName = DYYYCustomIconFileNameForButtonName(nameString);
    if (customFileName.length > 0) {
        UIImage *customImage = DYYYLoadCustomImage(customFileName, CGSizeMake(44.0, 44.0));
        if (customImage) {
            imageToApply = customImage;
        }
    }

    %orig(imageToApply);
}

%end

static UIImage *DYYYCustomPlusIconForTargetSize(CGSize targetSize) {
    CGSize resolvedSize = (targetSize.width > 1.0 && targetSize.height > 1.0) ? targetSize : CGSizeMake(42.0, 32.0);
    UIImage *img = DYYYLoadCustomImage(@"tab_plus.png", resolvedSize);
    return img ? [img imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal] : nil;
}

%hook AWENormalModeTabBarPlusButton
- (UIImage *)dynamicDarkPlusIcon {
    UIImage *orig = %orig;
    UIImage *custom = DYYYCustomPlusIconForTargetSize(orig ? orig.size : CGSizeMake(42.0, 32.0));
    return custom ?: orig;
}

- (UIImage *)dynamicLightPlusIcon {
    UIImage *orig = %orig;
    UIImage *custom = DYYYCustomPlusIconForTargetSize(orig ? orig.size : CGSizeMake(42.0, 32.0));
    return custom ?: orig;
}

- (void)refreshIconWithImage:(UIImage *)image {
    UIImage *custom = DYYYCustomPlusIconForTargetSize(image ? image.size : CGSizeMake(42.0, 32.0));
    %orig(custom ?: image);
}
%end

%hook AWENormalModeTabBarGeneralPlusButton
- (void)setImage:(UIImage *)image forState:(UIControlState)state {
    UIImage *custom = DYYYCustomPlusIconForTargetSize(image ? image.size : CGSizeMake(42.0, 32.0));
    %orig(custom ?: image, state);
}

- (UIImage *)dynamicDarkPlusIcon {
    UIImage *orig = %orig;
    UIImage *custom = DYYYCustomPlusIconForTargetSize(orig ? orig.size : CGSizeMake(42.0, 32.0));
    return custom ?: orig;
}

- (UIImage *)dynamicLightPlusIcon {
    UIImage *orig = %orig;
    UIImage *custom = DYYYCustomPlusIconForTargetSize(orig ? orig.size : CGSizeMake(42.0, 32.0));
    return custom ?: orig;
}
%end

%hook AWENormalModeTabBarGeneralPlusInnerButton
- (void)setImage:(UIImage *)image forState:(UIControlState)state {
    UIImage *custom = DYYYCustomPlusIconForTargetSize(image ? image.size : CGSizeMake(42.0, 32.0));
    %orig(custom ?: image, state);
}

- (void)layoutSubviews {
    %orig;
    UIImage *custom = DYYYCustomPlusIconForTargetSize(CGSizeMake(42.0, 32.0));
    if (custom) {
        if ([self isKindOfClass:[UIButton class]]) {
            UIImage *cur = [(UIButton *)self imageForState:UIControlStateNormal];
            if (cur != custom) {
                [(UIButton *)self setImage:custom forState:UIControlStateNormal];
            }
        }
        for (UIView *sub in self.subviews) {
            if ([sub isKindOfClass:[UIImageView class]]) {
                UIImageView *iv = (UIImageView *)sub;
                if (iv.image != custom) {
                    iv.image = custom;
                    iv.contentMode = UIViewContentModeScaleAspectFit;
                }
            }
        }
    }
}
%end

// 获取资源的地址
%hook AWEURLModel
%new - (NSURL *)getDYYYSrcURLDownload {
    NSURL *bestURL;
    for (NSString *url in self.originURLList) {
        if ([url containsString:@"video_mp4"] || [url containsString:@".jpeg"] || [url containsString:@".mp3"]) {
            bestURL = [NSURL URLWithString:url];
        }
    }

    if (bestURL == nil) {
        bestURL = [NSURL URLWithString:[self.originURLList firstObject]];
    }

    return bestURL;
}
%end

// 屏蔽版本更新
%hook AWEVersionUpdateManager

- (void)startVersionUpdateWorkflow:(id)arg1 completion:(id)arg2 {
    if (DYYYGetBool(@"DYYYNoUpdates")) {
        if (arg2) {
            void (^completionBlock)(void) = arg2;
            completionBlock();
        }
    } else {
        %orig;
    }
}

- (id)workflow {
    return DYYYGetBool(@"DYYYNoUpdates") ? nil : %orig;
}

- (id)badgeModule {
    return DYYYGetBool(@"DYYYNoUpdates") ? nil : %orig;
}

%end

// 应用内推送毛玻璃效果
%hook AWEInnerNotificationWindow

- (void)layoutSubviews {
    %orig;
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYEnableNotificationTransparency"]) {
        [self setupBlurEffectForNotificationView];
    }
}

- (void)didMoveToWindow {
    %orig;
    if (self.window && DYYYGetBool(@"DYYYEnableNotificationTransparency")) {
        [self setupBlurEffectForNotificationView];
    }
}

%new
- (void)setupBlurEffectForNotificationView {
    for (UIView *subview in self.subviews) {
        if ([NSStringFromClass([subview class]) containsString:@"AWEInnerNotificationContainerView"]) {
            [self applyBlurEffectToView:subview];
            break;
        }
    }
}

%new
- (void)applyBlurEffectToView:(UIView *)containerView {
    dispatch_async(dispatch_get_main_queue(), ^{
      if (!containerView) {
          return;
      }

      containerView.backgroundColor = [UIColor clearColor];

      float userRadius = [[[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYNotificationCornerRadius"] floatValue];
      if (!userRadius || userRadius < 0 || userRadius > 50) {
          userRadius = 12;
      }

      containerView.layer.cornerRadius = userRadius;
      containerView.layer.masksToBounds = YES;

      for (UIView *subview in containerView.subviews) {
          if ([subview isKindOfClass:[UIVisualEffectView class]] && subview.tag == 999) {
              [subview removeFromSuperview];
          }
      }

      BOOL isDarkMode = [DYYYUtils isDarkMode];
      UIBlurEffectStyle blurStyle = isDarkMode ? UIBlurEffectStyleDark : UIBlurEffectStyleLight;
      UIBlurEffect *blurEffect = [UIBlurEffect effectWithStyle:blurStyle];
      UIVisualEffectView *blurView = [[UIVisualEffectView alloc] initWithEffect:blurEffect];

      blurView.frame = containerView.bounds;
      blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
      blurView.tag = 999;
      blurView.layer.cornerRadius = userRadius;
      blurView.layer.masksToBounds = YES;

      float userTransparency = [[[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYCommentBlurTransparent"] floatValue];
      if (userTransparency <= 0 || userTransparency > 1) {
          userTransparency = 0.5;
      }

      blurView.alpha = userTransparency;

      [containerView insertSubview:blurView atIndex:0];

      [self clearBackgroundRecursivelyInView:containerView];

      [self setLabelsColorWhiteInView:containerView];
    });
}

%new
- (void)setLabelsColorWhiteInView:(UIView *)view {
    for (UIView *subview in view.subviews) {
        if ([subview isKindOfClass:[UILabel class]]) {
            UILabel *label = (UILabel *)subview;
            NSString *text = label.text;

            if (![text isEqualToString:@"回复"] && ![text isEqualToString:@"查看"] && ![text isEqualToString:@"续火花"]) {
                label.textColor = [UIColor whiteColor];
            }
        }
        [self setLabelsColorWhiteInView:subview];
    }
}

%new
- (void)clearBackgroundRecursivelyInView:(UIView *)view {
    for (UIView *subview in view.subviews) {
        if ([subview isKindOfClass:[UIVisualEffectView class]] && subview.tag == 999 && [subview isKindOfClass:[UIButton class]]) {
            continue;
        }
        subview.backgroundColor = [UIColor clearColor];
        [self clearBackgroundRecursivelyInView:subview];
    }
}

%end

// 为 AWEUserActionSheetView 添加毛玻璃效果
%hook AWEUserActionSheetView

- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYEnableSheetBlur")) {
        [self applyBlurEffectAndWhiteText];
    }
}

%new
- (void)applyBlurEffectAndWhiteText {
    // 应用毛玻璃效果到容器视图
    if (self.containerView) {
        self.containerView.backgroundColor = [UIColor clearColor];

        // 动态获取用户设置的透明度
        float userTransparency = [[[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYSheetBlurTransparent"] floatValue];
        if (userTransparency <= 0 || userTransparency > 1) {
            userTransparency = 0.9; // 默认值0.9
        }

        [DYYYUtils applyBlurEffectToView:self.containerView transparency:userTransparency blurViewTag:9999];
        [DYYYUtils clearBackgroundRecursivelyInView:self.containerView];
        // 调用新的通用方法设置文本颜色，这里没有排除需求，所以传入 nil Block
        [DYYYUtils applyTextColorRecursively:[UIColor whiteColor] inView:self.containerView shouldExcludeViewBlock:nil];
    }
}

%end

%group DYYYCommentCopyElementGroup
%hook AWECommentLongPressPanelSwiftImpl_CommentLongPressPanelCopyElement

- (BOOL)elementShouldShow {
    if (DYYYGetBool(@"DYYYCommentCopyText")) {
        return YES;
    }
    return %orig;
}

- (void)elementTapped {
    if (!DYYYGetBool(@"DYYYCommentCopyText")) {
        %orig;
        return;
    }

    NSString *descText = nil;
    @try {
        id commentPageContext = [self respondsToSelector:@selector(commentPageContext)] ? [self performSelector:@selector(commentPageContext)] : nil;
        id selectdComment = nil;
        if (commentPageContext) {
            if ([commentPageContext respondsToSelector:@selector(selectdComment)]) {
                selectdComment = [commentPageContext performSelector:@selector(selectdComment)];
            }
            if (!selectdComment && [commentPageContext respondsToSelector:@selector(params)]) {
                id params = [commentPageContext performSelector:@selector(params)];
                if (params && [params respondsToSelector:@selector(selectdComment)]) {
                    selectdComment = [params performSelector:@selector(selectdComment)];
                }
                if (!selectdComment && params && [params respondsToSelector:@selector(mainComment)]) {
                    selectdComment = [params performSelector:@selector(mainComment)];
                }
            }
        }
        if (selectdComment && [selectdComment respondsToSelector:@selector(content)]) {
            id raw = [selectdComment performSelector:@selector(content)];
            if ([raw isKindOfClass:[NSString class]]) {
                descText = (NSString *)raw;
            }
        }
    } @catch (__unused NSException *exception) {
    }

    %orig;

    if (descText.length > 0) {
        [[UIPasteboard generalPasteboard] setString:descText];
        [DYYYToast showSuccessToastWithMessage:@"评论已复制"];
    }
}

%end
%end

// 启用自动勾选原图
%hook AWEIMPhotoPickerFunctionModel

- (void)setUseShadowIcon:(BOOL)arg1 {
    BOOL enabled = DYYYGetBool(@"DYYYAutoSelectOriginalPhoto");
    if (enabled) {
        %orig(YES);
    } else {
        %orig(arg1);
    }
}

- (BOOL)isSelected {
    BOOL enabled = DYYYGetBool(@"DYYYAutoSelectOriginalPhoto");
    if (enabled) {
        return YES;
    }
    return %orig;
}

%end

// 屏蔽直播PCDN
%hook HTSLiveStreamPcdnManager

+ (void)start {
    BOOL disablePCDN = DYYYGetBool(@"DYYYDisableLivePCDN");
    if (!disablePCDN) {
        %orig;
    } else {
        NSLog(@"[DYYY] HTSLiveStreamPcdnManager start blocked");
    }
}

+ (void)configAndStartLiveIO {
    BOOL disablePCDN = DYYYGetBool(@"DYYYDisableLivePCDN");
    if (!disablePCDN) {
        %orig;
    } else {
        NSLog(@"[DYYY] HTSLiveStreamPcdnManager configAndStartLiveIO blocked");
    }
}

%end

// PCDN启动任务hook
%hook IESLiveLaunchTaskPcdn

- (void)excute {
    BOOL disablePCDN = DYYYGetBool(@"DYYYDisableLivePCDN");
    if (disablePCDN) {
        NSLog(@"[DYYY] IESLiveLaunchTaskPcdn excute blocked");
        return;
    }
    %orig;
}

%end

// 投屏忽略 VPN 检测
%hook BDByteCastUtils

+ (BOOL)netVPNStatus {
    if (DYYYGetBool(@"DYYYDisableCastVPNCheck")) {
        return NO;
    }
    return %orig;
}

%end

%hook BDByteCastNetUtilities

- (BOOL)getVPNStatus {
    if (DYYYGetBool(@"DYYYDisableCastVPNCheck")) {
        return NO;
    }
    return %orig;
}

%end

%hook BDByteCastMonitorManager

- (BOOL)netVPNStatus {
    if (DYYYGetBool(@"DYYYDisableCastVPNCheck")) {
        return NO;
    }
    return %orig;
}

- (void)setNetVPNStatus:(BOOL)netVPNStatus {
    if (DYYYGetBool(@"DYYYDisableCastVPNCheck")) {
        %orig(NO);
        return;
    }
    %orig(netVPNStatus);
}

%end

%hook BDByteCastEnvInfo

- (BOOL)isVPNActive {
    if (DYYYGetBool(@"DYYYDisableCastVPNCheck")) {
        return NO;
    }
    return %orig;
}

- (void)setIsVPNActive:(BOOL)isVPNActive {
    if (DYYYGetBool(@"DYYYDisableCastVPNCheck")) {
        %orig(NO);
        return;
    }
    %orig(isVPNActive);
}

%end

%hook BDByteScreenCastContext

- (BOOL)isVPNActive {
    if (DYYYGetBool(@"DYYYDisableCastVPNCheck")) {
        return NO;
    }
    return %orig;
}

- (void)setIsVPNActive:(BOOL)isVPNActive {
    if (DYYYGetBool(@"DYYYDisableCastVPNCheck")) {
        %orig(NO);
        return;
    }
    %orig(isVPNActive);
}

%end

// 调整直播默认清晰度功能
static NSArray<NSString *> *dyyy_qualityRank = nil;

%hook HTSLiveStreamQualityFragment

- (void)setupStreamQuality:(id)arg1 {
    %orig;

    NSString *preferredQuality = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYLiveQuality"];
    if (!preferredQuality || [preferredQuality isEqualToString:@"自动"]) {
        NSLog(@"[DYYY] Live quality auto - skipping hook");
        return;
    }

    BOOL preferLower = YES;
    NSLog(@"[DYYY] preferredQuality=%@ preferLower=%@", preferredQuality, @(preferLower));

    NSArray *qualities = self.streamQualityArray;
    if (!qualities || qualities.count == 0) {
        qualities = [self getQualities];
    }
    if (!qualities || qualities.count == 0) {
        return;
    }

    if (!dyyy_qualityRank) {
        dyyy_qualityRank = @[ @"蓝光帧彩", @"蓝光", @"超清", @"高清", @"标清" ];
    }
    NSArray *orderedNames = dyyy_qualityRank;

    // Map available names to their indices in the provided order
    NSMutableDictionary<NSString *, NSNumber *> *nameToIndex = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *availableNames = [NSMutableArray array];
    NSMutableArray<NSNumber *> *rankArray = [NSMutableArray array];
    for (NSInteger i = 0; i < qualities.count; i++) {
        id q = qualities[i];
        NSString *name = nil;
        if ([q respondsToSelector:@selector(name)]) {
            name = [q name];
        } else {
            name = [q valueForKey:@"name"];
        }
        if (name) {
            [availableNames addObject:name];
            nameToIndex[name] = @(i);
            NSInteger rank = [orderedNames indexOfObject:name];
            if (rank != NSNotFound) {
                [rankArray addObject:@(rank)];
            }
        }
    }
    NSLog(@"[DYYY] available qualities: %@", availableNames);

    BOOL qualityDesc = YES; // ranks ascending -> high to low
    BOOL qualityAsc = YES;  // ranks descending -> low to high
    for (NSInteger i = 1; i < rankArray.count; i++) {
        NSInteger prev = rankArray[i - 1].integerValue;
        NSInteger curr = rankArray[i].integerValue;
        if (curr < prev) {
            qualityDesc = NO;
        }
        if (curr > prev) {
            qualityAsc = NO;
        }
    }

    NSInteger count = availableNames.count;
    NSInteger (^convertIndex)(NSInteger) = ^NSInteger(NSInteger idx) {
      if (qualityAsc && !qualityDesc) {
          return count - 1 - idx;
      }
      return idx;
    };

    NSArray *searchOrder = orderedNames;

    NSNumber *indexToUse = nameToIndex[preferredQuality];
    if (indexToUse) {
        NSInteger finalIdx = convertIndex(indexToUse.integerValue);
        NSLog(@"[DYYY] exact quality %@ found at index %ld", preferredQuality, (long)finalIdx);
        [self setResolutionWithIndex:finalIdx isManual:YES beginChange:nil completion:nil];
        return;
    }

    NSInteger targetPos = [orderedNames indexOfObject:preferredQuality];
    if (targetPos == NSNotFound) {
        NSLog(@"[DYYY] preferred quality %@ not in list", preferredQuality);
        return;
    }

    NSInteger step = preferLower ? 1 : -1;
    BOOL applied = NO;
    for (NSInteger pos = targetPos + step; pos >= 0 && pos < searchOrder.count; pos += step) {
        NSString *candidate = searchOrder[pos];
        NSNumber *idx = nameToIndex[candidate];
        if (idx) {
            NSInteger finalIdx = convertIndex(idx.integerValue);
            NSLog(@"[DYYY] fallback quality %@ at index %ld", candidate, (long)finalIdx);
            [self setResolutionWithIndex:finalIdx isManual:YES beginChange:nil completion:nil];
            applied = YES;
            break;
        }
    }
    if (!applied) {
        NSLog(@"[DYYY] no suitable fallback quality found");
    }
}

%end

// 强制启用新版抖音长按 UI（现代风）
%hook AWELongPressPanelDataManager
+ (BOOL)enableModernLongPressPanelConfigWithSceneIdentifier:(id)arg1 {
    return DYYYGetBool(@"DYYYEnableModernPanel");
}
%end

%hook AWELongPressPanelABSettings
+ (NSUInteger)modernLongPressPanelStyleMode {
    if (!DYYYGetBool(@"DYYYEnableModernPanel")) {
        return %orig;
    }

    BOOL forceBlur = DYYYGetBool(@"DYYYLongPressPanelBlur");
    BOOL forceDark = DYYYGetBool(@"DYYYLongPressPanelDark");

    if (forceBlur && forceDark) {
        return 1;
    } else if (!forceBlur && !forceDark) {
        BOOL isDarkMode = [DYYYUtils isDarkMode];
        return isDarkMode ? 1 : 2;
    }
}
%end

%hook AWEModernLongPressPanelUIConfig
+ (NSUInteger)modernLongPressPanelStyleMode {
    if (!DYYYGetBool(@"DYYYEnableModernPanel")) {
        return %orig;
    }

    BOOL forceBlur = DYYYGetBool(@"DYYYLongPressPanelBlur");
    BOOL forceDark = DYYYGetBool(@"DYYYLongPressPanelDark");

    if (forceBlur && forceDark) {
        return 1;
    } else if (!forceBlur && !forceDark) {
        BOOL isDarkMode = [DYYYUtils isDarkMode];
        return isDarkMode ? 1 : 2;
    }
}
%end

// 禁用个人资料自动进入橱窗
%hook AWEUserTabListModel

- (NSInteger)profileLandingTab {
    if (DYYYGetBool(@"DYYYDefaultEnterWorks")) {
        return 0;
    } else {
        return %orig;
    }
}

%end

%group AutoPlay

%hook AWEAwemeDetailTableViewController

- (BOOL)hasIphoneAutoPlaySwitch {
    if (DYYYGetBool(@"DYYYEnableAutoPlay")) {
        return YES;
    }
    return %orig;
}

%end

%hook AWEAwemeDetailContainerPlayControlConfig

- (BOOL)enableUserProfilePostAutoPlay {
    if (DYYYGetBool(@"DYYYEnableAutoPlay")) {
        return YES;
    }
    return %orig;
}

%end

%hook AWEFeedIPhoneAutoPlayManager

- (BOOL)isAutoPlayOpen {
    if (DYYYGetBool(@"DYYYEnableAutoPlay")) {
        return YES;
    }
    if (DYYYGetBool(@"DYYYEnableFloatAutoPlayButton")) {
        return NO;
    }
    return %orig;
}

- (BOOL)getFeedIphoneAutoPlayState {
    if (DYYYGetBool(@"DYYYEnableAutoPlay")) {
        return YES;
    }
    if (DYYYGetBool(@"DYYYEnableFloatAutoPlayButton")) {
        return NO;
    }
    return %orig;
}

%end

%hook AWEFeedModuleService

- (BOOL)getFeedIphoneAutoPlayState {
    if (DYYYGetBool(@"DYYYEnableAutoPlay")) {
        return YES;
    }
    if (DYYYGetBool(@"DYYYEnableFloatAutoPlayButton")) {
        return NO;
    }
    return %orig;
}
%end

%end

%hook AWEPlayInteractionSpeedController

static BOOL hasChangedSpeed = NO;
static CGFloat currentLongPressSpeed = 0;
static CGFloat initialTouchX = 0;
static BOOL isGestureActive = NO;

- (CGFloat)longPressFastSpeedValue {
    float longPressSpeed = DYYYGetFloat(@"DYYYLongPressSpeed");
    if (longPressSpeed == 0) {
        longPressSpeed = 2.0;
    }
    return longPressSpeed;
}

- (void)changeSpeed:(double)speed {
    float longPressSpeed = DYYYGetFloat(@"DYYYLongPressSpeed");

    if (isGestureActive && currentLongPressSpeed > 0) {
        %orig(currentLongPressSpeed);
        return;
    }

    if (speed == 2.0) {
        if (!hasChangedSpeed) {
            if (longPressSpeed != 0 && longPressSpeed != 2.0) {
                hasChangedSpeed = YES;
                %orig(longPressSpeed);
                return;
            }
        } else {
            hasChangedSpeed = NO;
            %orig(1.0);
            return;
        }
    }

    if (longPressSpeed == 0 || longPressSpeed == 2) {
        %orig(speed);
        return;
    }

    %orig(speed);
}

// 41.7.0 适配：开启上下滑动控速时，禁用原生下滑锁倍速与上滑进清屏，避免手势冲突
- (BOOL)shouldShowLockedDoubleSpeed {
    if (DYYYGetBool(@"DYYYEnableLongPressSpeedGesture")) {
        return NO;
    }
    return %orig;
}

- (BOOL)enableSlideUpToEnterPureMode {
    if (DYYYGetBool(@"DYYYEnableLongPressSpeedGesture")) {
        return NO;
    }
    return %orig;
}

- (void)handleLongPressLockedDoubleSpeedChanged:(CGPoint)changed gesture:(id)gesture {
    if (DYYYGetBool(@"DYYYEnableLongPressSpeedGesture")) {
        return;
    }
    %orig;
}

- (void)handleLongPressSlideUpToEnterPureMode:(id)mode {
    if (DYYYGetBool(@"DYYYEnableLongPressSpeedGesture")) {
        return;
    }
    %orig;
}

%new
- (void)dyyy_updateFastSpeedViewDisplay:(CGFloat)speed {
    NSString *speedString = [NSString stringWithFormat:@"%.2f", speed];
    if ([speedString hasSuffix:@".00"]) {
        speedString = [speedString substringToIndex:speedString.length - 3];
    } else if ([speedString hasSuffix:@"0"] && [speedString containsString:@"."]) {
        speedString = [speedString substringToIndex:speedString.length - 1];
    }
    NSString *displayText = [NSString stringWithFormat:@"%@x 倍速播放中", speedString];

    @try {
        UIView *fastSpeedView = [self respondsToSelector:@selector(longPressFastSpeedView)] ? [self valueForKey:@"longPressFastSpeedView"] : nil;
        if (fastSpeedView) {
            if ([fastSpeedView respondsToSelector:@selector(updateSpeedImageViewWithSpeed:)]) {
                ((void (*)(id, SEL, double))objc_msgSend)(fastSpeedView, @selector(updateSpeedImageViewWithSpeed:), (double)speed);
            }
            UILabel *speedLabel = [fastSpeedView respondsToSelector:@selector(bottomSpeedTextView)] ? [fastSpeedView valueForKey:@"bottomSpeedTextView"] : nil;
            if ([speedLabel isKindOfClass:[UILabel class]]) {
                speedLabel.text = [NSString stringWithFormat:@"%@x", speedString];
            }
            UILabel *bottomLabel = [fastSpeedView respondsToSelector:@selector(bottomTextView)] ? [fastSpeedView valueForKey:@"bottomTextView"] : nil;
            if ([bottomLabel isKindOfClass:[UILabel class]]) {
                bottomLabel.text = displayText;
            }
        }
    } @catch (__unused NSException *exception) {
    }
}

%new
- (void)dyyy_processVerticalSpeedGesture:(UILongPressGestureRecognizer *)gesture {
    if (!DYYYGetBool(@"DYYYEnableLongPressSpeedGesture") || ![gesture isKindOfClass:[UIGestureRecognizer class]]) {
        return;
    }

    UIView *refView = gesture.view.window ?: gesture.view;
    if (!refView) {
        return;
    }
    CGPoint location = [gesture locationInView:refView];

    static CGFloat initialTouchY = 0;
    static UIGestureRecognizerState lastProcessedState = UIGestureRecognizerStatePossible;
    static CGFloat lastProcessedY = -99999.0;

    // 防止 handleLongPressFastSpeed: 与 handleFastSpeed: 对同一帧事件重复处理
    if (gesture.state == lastProcessedState && fabs(location.y - lastProcessedY) < 0.01) {
        return;
    }
    lastProcessedState = gesture.state;
    lastProcessedY = location.y;

    if (gesture.state == UIGestureRecognizerStateBegan) {
        initialTouchY = location.y;
        isGestureActive = YES;

        float longPressSpeed = DYYYGetFloat(@"DYYYLongPressSpeed");
        if (longPressSpeed == 0) {
            longPressSpeed = 2.0;
        }
        currentLongPressSpeed = longPressSpeed;
        [self dyyy_updateFastSpeedViewDisplay:currentLongPressSpeed];
    } else if (gesture.state == UIGestureRecognizerStateChanged) {
        if (!isGestureActive) {
            initialTouchY = location.y;
            isGestureActive = YES;
            float longPressSpeed = DYYYGetFloat(@"DYYYLongPressSpeed");
            currentLongPressSpeed = (longPressSpeed > 0) ? longPressSpeed : 2.0;
        }
        CGFloat deltaY = location.y - initialTouchY;
        CGFloat threshold = 18.0;

        if (fabs(deltaY) >= threshold) {
            // 上滑加速，下滑减速（每滑动 18pt 调整 0.25x，范围 0.5x ~ 3.0x）
            CGFloat speedChange = (deltaY < 0) ? 0.25 : -0.25;
            CGFloat newSpeed = MAX(0.5, MIN(3.0, currentLongPressSpeed + speedChange));

            if (fabs(newSpeed - currentLongPressSpeed) >= 0.01) {
                currentLongPressSpeed = newSpeed;
                initialTouchY = location.y;
                [self changeSpeed:currentLongPressSpeed];
                [self dyyy_updateFastSpeedViewDisplay:currentLongPressSpeed];
                UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
                [feedback impactOccurred];
            }
        }
    } else if (gesture.state == UIGestureRecognizerStateEnded ||
               gesture.state == UIGestureRecognizerStateCancelled ||
               gesture.state == UIGestureRecognizerStateFailed) {
        isGestureActive = NO;
        currentLongPressSpeed = 0;
        initialTouchY = 0;
        lastProcessedState = UIGestureRecognizerStatePossible;
        lastProcessedY = -99999.0;
    }
}

- (void)handleLongPressFastSpeed:(UILongPressGestureRecognizer *)gesture {
    %orig;
    [self dyyy_processVerticalSpeedGesture:gesture];
}

- (void)handleFastSpeed:(UILongPressGestureRecognizer *)gesture {
    %orig;
    [self dyyy_processVerticalSpeedGesture:gesture];
}
%end

%hook UILabel

- (void)setBackgroundColor:(UIColor *)backgroundColor {
    if (DYYYGetBool(@"DYYYEnableCommentBlur") &&
        backgroundColor &&
        backgroundColor != [UIColor clearColor] &&
        self.layer.cornerRadius < 2.0 &&
        DYYYIsViewInsideCommentPanel(self) &&
        [DYYYUtils isFlatCommentBackgroundColor:backgroundColor forView:self]) {
        %orig([UIColor clearColor]);
        self.opaque = NO;
        self.layer.opaque = NO;
        return;
    }
    %orig(backgroundColor);
}

- (void)setText:(NSString *)text {
    BOOL inFastSpeedView = NO;
    Class fastSpeedClass = %c(AFDFastSpeedView);
    if (fastSpeedClass && text) {
        UIView *cur = self.superview;
        for (int depth = 0; cur && depth < 4; depth++) {
            if ([cur isKindOfClass:fastSpeedClass]) {
                inFastSpeedView = YES;
                break;
            }
            cur = cur.superview;
        }
    }

    if (inFastSpeedView && text) {
        CGFloat displaySpeed = isGestureActive && currentLongPressSpeed > 0 ? currentLongPressSpeed : DYYYGetFloat(@"DYYYLongPressSpeed");
        if (displaySpeed == 0) {
            displaySpeed = 2.0;
        }

        NSString *speedString = [NSString stringWithFormat:@"%.2f", displaySpeed];
        if ([speedString hasSuffix:@".00"]) {
            speedString = [speedString substringToIndex:speedString.length - 3];
        } else if ([speedString hasSuffix:@"0"] && [speedString containsString:@"."]) {
            speedString = [speedString substringToIndex:speedString.length - 1];
        }

        if ([text containsString:@"2"]) {
            text = [text stringByReplacingOccurrencesOfString:@"2" withString:speedString];
        }
    }

    %orig(text);
}
%end

// 强制启用保存他人头像
%hook AFDProfileAvatarFunctionManager
- (BOOL)shouldShowSaveAvatarItem {
    BOOL shouldEnable = DYYYGetBool(@"DYYYEnableSaveAvatar");
    if (shouldEnable) {
        return YES;
    }
    return %orig;
}
%end

// 41.7.0 适配：AFDProfileAvatarFunctionManager 更名为 AWEProfileAvatarFunctionManager
%hook AWEProfileAvatarFunctionManager
- (BOOL)shouldShowSaveAvatarItem {
    BOOL shouldEnable = DYYYGetBool(@"DYYYEnableSaveAvatar");
    if (shouldEnable) {
        return YES;
    }
    return %orig;
}
%end

// 41.7.0 适配：主页点击他人头像进入大图预览后，长按大图弹出保存头像菜单
static char kDYYYSaveAvatarLongPressKey;

%hook AWEProfileAvatarViewController

%new
- (void)dyyy_attachSaveAvatarLongPressIfNeeded {
    if (!DYYYGetBool(@"DYYYEnableSaveAvatar")) {
        return;
    }
    UIView *targetView = nil;
    if ([self respondsToSelector:@selector(avatarGestureView)] && self.avatarGestureView) {
        targetView = self.avatarGestureView;
    } else if ([self respondsToSelector:@selector(avatarImageView)] && self.avatarImageView) {
        targetView = self.avatarImageView;
    } else {
        targetView = self.view;
    }
    if (!targetView) {
        return;
    }
    targetView.userInteractionEnabled = YES;
    if (objc_getAssociatedObject(targetView, &kDYYYSaveAvatarLongPressKey)) {
        return;
    }
    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(dyyy_handleSaveAvatarLongPress:)];
    longPress.minimumPressDuration = 0.45;
    [targetView addGestureRecognizer:longPress];
    objc_setAssociatedObject(targetView, &kDYYYSaveAvatarLongPressKey, longPress, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%new
- (void)dyyy_handleSaveAvatarLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan || !DYYYGetBool(@"DYYYEnableSaveAvatar")) {
        return;
    }

    __weak typeof(self) weakSelf = self;
    AWEUserActionSheetView *actionSheet = [[NSClassFromString(@"AWEUserActionSheetView") alloc] init];
    AWEUserSheetAction *saveAction = [NSClassFromString(@"AWEUserSheetAction")
        actionWithTitle:@"保存头像"
                imgName:nil
                handler:^{
                  __strong typeof(weakSelf) strongSelf = weakSelf;
                  if (!strongSelf) {
                      return;
                  }
                  NSURL *avatarURL = nil;
                  @try {
                      AWEURLModel *urlModel = [strongSelf respondsToSelector:@selector(avatarImageURL)] ? strongSelf.avatarImageURL : nil;
                      if (urlModel && urlModel.originURLList.count > 0) {
                          NSString *urlStr = urlModel.originURLList.firstObject;
                          if ([urlStr isKindOfClass:[NSString class]] && urlStr.length > 0) {
                              avatarURL = [NSURL URLWithString:urlStr];
                          }
                      }
                  } @catch (__unused NSException *exception) {
                  }

                  if (avatarURL) {
                      [DYYYManager downloadMedia:avatarURL mediaType:MediaTypeImage audio:nil completion:nil];
                      return;
                  }

                  if ([strongSelf respondsToSelector:@selector(functionManager)] && strongSelf.functionManager &&
                      [strongSelf.functionManager respondsToSelector:@selector(didClickedSaveAvatar)]) {
                      [strongSelf.functionManager didClickedSaveAvatar];
                      return;
                  }

                  UIImage *img = ([strongSelf respondsToSelector:@selector(avatarImageView)] && strongSelf.avatarImageView) ? strongSelf.avatarImageView.image : nil;
                  if (img) {
                      UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil);
                      [DYYYToast showSuccessToastWithMessage:@"头像已保存到相册"];
                  } else {
                      [DYYYUtils showToast:@"未能获取到头像图片"];
                  }
                }];

    if (actionSheet && saveAction) {
        [actionSheet setActions:[NSMutableArray arrayWithObject:saveAction]];
        [actionSheet show];
    }
}

- (void)viewDidLoad {
    %orig;
    [self dyyy_attachSaveAvatarLongPressIfNeeded];
}

- (void)p_setupViews {
    %orig;
    [self dyyy_attachSaveAvatarLongPressIfNeeded];
}

%end

%hook AWECommentMediaDownloadConfigLivePhoto

BOOL commentLivePhotoNotWaterMark = DYYYGetBool(@"DYYYCommentLivePhotoNotWaterMark");

- (BOOL)needClientWaterMark {
    return commentLivePhotoNotWaterMark ? 0 : %orig;
}

- (BOOL)needClientEndWaterMark {
    return commentLivePhotoNotWaterMark ? 0 : %orig;
}

- (id)watermarkConfig {
    return commentLivePhotoNotWaterMark ? nil : %orig;
}

%end

%hook AWECommentImageModel
- (id)downloadUrl {
    if (DYYYGetBool(@"DYYYCommentNotWaterMark")) {
        return self.originUrl;
    }
    return %orig;
}
%end

%group EnableStickerSaveMenu
static __weak YYAnimatedImageView *targetStickerView = nil;
static BOOL dyyyShouldUseLastStickerURL = NO;

%hook _TtCV28AWECommentPanelListSwiftImpl6NEWAPI27CommentCellStickerComponent

- (void)handleLongPressWithGes:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        if ([gesture.view isKindOfClass:%c(YYAnimatedImageView)]) {
            targetStickerView = (YYAnimatedImageView *)gesture.view;
            NSLog(@"DYYY 长按表情：%@", targetStickerView);
        } else {
            targetStickerView = nil;
        }
    }

    %orig;
}

%end

%hook _TtC33AWECommentLongPressPanelSwiftImpl37CommentLongPressPanelSaveImageElement

- (BOOL)elementShouldShow {
    BOOL shouldShow = %orig;
    if (!DYYYGetBool(@"DYYYForceDownloadEmotion") && !DYYYGetBool(@"DYYYForceDownloadCommentAudio")) {
        return shouldShow;
    }
    AWECommentLongPressPanelContext *context = [self commentPageContext];
    AWECommentModel *selected = [context selectdComment] ?: [[context params] selectdComment];
    AWEIMStickerModel *sticker = [selected sticker];
    NSArray *originURLList = sticker.staticURLModel.originURLList;
    if (originURLList.count > 0) {
        return YES;
    }
    AWECommentAudioModel *audio = [selected audioModel];
    if (audio && audio.content) {
        return YES;
    }
    return shouldShow;
}

- (void)elementTapped {
    AWECommentLongPressPanelContext *context = [self commentPageContext];
    AWECommentLongPressPanelParam *params = [context params];
    AWECommentModel *comment = [context selectdComment] ?: [params selectdComment];
    
    // 判断保存类型(表情包/音频/图片)
    AWEIMStickerModel *sticker = [comment sticker];
    NSArray *stickerURLList = sticker.staticURLModel.originURLList;
    BOOL hasSticker = (stickerURLList.count > 0);

    AWECommentAudioModel *audio = [comment audioModel];
    BOOL hasAudio = (audio && audio.content);
    
    NSArray *imageList = nil;
    if ([comment respondsToSelector:@selector(imageList)]) {
        imageList = [comment imageList];
    }
    BOOL hasImages = (imageList && imageList.count > 0);
    
    // 表情包保存逻辑
    if (hasSticker && DYYYGetBool(@"DYYYForceDownloadEmotion")) {
        NSString *urlString = dyyyShouldUseLastStickerURL ? stickerURLList.lastObject : stickerURLList.firstObject;
        dyyyShouldUseLastStickerURL = NO;
        NSURL *stickerURL = [NSURL URLWithString:urlString];
        
        if (stickerURL) {
            [DYYYManager downloadMedia:stickerURL
                             mediaType:MediaTypeHeic
                                 audio:nil
                            completion:^(BOOL success) {
                              if (!success && stickerURLList.count > 1) {
                                  dyyyShouldUseLastStickerURL = YES;
                              }
                            }];
            return;
        }
    }

    // 音频保存逻辑
    if (hasAudio && DYYYGetBool(@"DYYYForceDownloadCommentAudio")) {
        NSString *audioContent = audio.content;
        
        NSString *userName = @"未知用户";
        if (comment.author && [comment.author respondsToSelector:@selector(nickname)]) {
            NSString *nickname = [comment.author performSelector:@selector(nickname)];
            if (nickname && nickname.length > 0) {
                userName = nickname;
            }
        }
        
        [DYYYManager downloadAndShareCommentAudio:audioContent
                                         userName:userName
                                       createTime:comment.createTime];
        return;
    }

    // 图片保存逻辑
    if (hasImages && DYYYGetBool(@"DYYYForceDownloadCommentImage")) {
        // 检查 is_pic_inflow 判断是保存全部还是单张
        // is_pic_inflow = 1: 点开具体图片后长按 -> 只保存当前图片
        // is_pic_inflow = 0: 直接在评论区长按 -> 保存全部图片
        NSDictionary *extraParams = [params extraParams];
        BOOL isPicInflow = NO;
        if (extraParams && [extraParams isKindOfClass:[NSDictionary class]]) {
            id isPicInflowValue = extraParams[@"is_pic_inflow"];
            if (isPicInflowValue) {
                isPicInflow = [isPicInflowValue integerValue] == 1;
            }
        }
        
        NSInteger currentIndex = -1; // -1 表示保存全部
        
        if (isPicInflow) {
            // 使用 DYYYUtils 封装的方法查找目标控制器
            UIViewController *topVC = [DYYYUtils topView];
            
            // 获取 Ivar 定义的类和目标控制器类（41.7.0 已合并回基类 CommentMediaFeedCellViewController）
            Class ivarClass = NSClassFromString(@"AWECommentMediaFeedSwfitImpl.CommentMediaFeedCellViewController");
            Class targetClass = NSClassFromString(@"AWECommentMediaFeedSwfitImpl.CommentMediaFeedCommonImageCellViewController") ?: ivarClass;
            
            if (ivarClass && targetClass && topVC) {
                Ivar multiIndexIvar = class_getInstanceVariable(ivarClass, "currentIndexInMultiImageList");
                if (multiIndexIvar) {
                    UIViewController *cellVC = [DYYYUtils findViewControllerOfClass:targetClass inViewController:topVC];
                    if (cellVC) {
                        ptrdiff_t offset = ivar_getOffset(multiIndexIvar);
                        NSInteger *ptr = (NSInteger *)((char *)(__bridge void *)cellVC + offset);
                        currentIndex = *ptr;
                    }
                }
            }
        }
        
        NSString *hint = (currentIndex >= 0) ? @"正在保存当前图片..." : 
            [NSString stringWithFormat:@"正在保存 %lu 张图片...", (unsigned long)imageList.count];
        [DYYYUtils showToast:hint];
        
        [DYYYManager saveCommentImages:imageList
                            currentIndex:currentIndex
                            completion:^(NSInteger successCount, NSInteger livePhotoCount, NSInteger failedCount) {
            NSMutableString *message = [NSMutableString stringWithFormat:@"成功保存 %ld 张", (long)successCount];
            if (livePhotoCount > 0) {
                [message appendFormat:@"\n(含 %ld 张实况照片)", (long)livePhotoCount];
            }
            if (failedCount > 0) {
                [message appendFormat:@"\n失败 %ld 张", (long)failedCount];
            }
            [DYYYUtils showToast:message];
        }];
        return;
    }
    
    // 默认行为
    %orig;
}

%end

%hook UIMenu

+ (instancetype)menuWithTitle:(NSString *)title image:(UIImage *)image identifier:(UIMenuIdentifier)identifier options:(UIMenuOptions)options children:(NSArray<UIMenuElement *> *)children {
    BOOL hasAddStickerOption = NO;
    BOOL hasSaveLocalOption = NO;

    for (UIMenuElement *element in children) {
        NSString *elementTitle = nil;

        if ([element isKindOfClass:%c(UIAction)]) {
            elementTitle = [(UIAction *)element title];
        } else if ([element isKindOfClass:%c(UICommand)]) {
            elementTitle = [(UICommand *)element title];
        }

        if ([elementTitle isEqualToString:@"添加到表情"]) {
            hasAddStickerOption = YES;
        } else if ([elementTitle isEqualToString:@"保存到相册"]) {
            hasSaveLocalOption = YES;
        }
    }

    if (hasAddStickerOption && !hasSaveLocalOption) {
        NSMutableArray *newChildren = [children mutableCopy];

        UIAction *saveAction = [%c(UIAction) actionWithTitle:@"保存到相册"
                                                                 image:nil
                                                            identifier:nil
                                                               handler:^(__kindof UIAction *_Nonnull action) {
                                                                 // 使用全局变量 targetStickerView 保存当前长按的表情
                                                                 if (targetStickerView) {
                                                                     [DYYYManager saveAnimatedSticker:targetStickerView];
                                                                 } else {
                                                                     [DYYYUtils showToast:@"无法获取表情视图"];
                                                                 }
                                                               }];

        [newChildren addObject:saveAction];
        return %orig(title, image, identifier, options, newChildren);
    }

    return %orig;
}

%end
%end

%hook AWEIMEmoticonPreviewV2

// 添加保存按钮
- (void)layoutSubviews {
    %orig;
    static char kHasSaveButtonKey;
    BOOL DYYYForceDownloadPreviewEmotion = DYYYGetBool(@"DYYYForceDownloadPreviewEmotion");
    if (DYYYForceDownloadPreviewEmotion) {
        if (!objc_getAssociatedObject(self, &kHasSaveButtonKey)) {
            UIButton *saveButton = [UIButton buttonWithType:UIButtonTypeSystem];
            UIImage *downloadIcon = [UIImage systemImageNamed:@"arrow.down.circle"];
            [saveButton setImage:downloadIcon forState:UIControlStateNormal];
            [saveButton setTintColor:[UIColor whiteColor]];
            saveButton.backgroundColor = [UIColor colorWithRed:0.0 green:0.5 blue:0.9 alpha:0.5];

            saveButton.layer.shadowColor = [UIColor blackColor].CGColor;
            saveButton.layer.shadowOffset = CGSizeMake(0, 2);
            saveButton.layer.shadowOpacity = 0.3;
            saveButton.layer.shadowRadius = 3;

            saveButton.translatesAutoresizingMaskIntoConstraints = NO;
            [self addSubview:saveButton];
            CGFloat buttonSize = 24.0;
            saveButton.layer.cornerRadius = buttonSize / 2;

            [NSLayoutConstraint activateConstraints:@[
                [saveButton.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-15], [saveButton.rightAnchor constraintEqualToAnchor:self.rightAnchor constant:-10],
                [saveButton.widthAnchor constraintEqualToConstant:buttonSize], [saveButton.heightAnchor constraintEqualToConstant:buttonSize]
            ]];

            saveButton.userInteractionEnabled = YES;
            [saveButton addTarget:self action:@selector(dyyy_saveButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
            objc_setAssociatedObject(self, &kHasSaveButtonKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

%new
- (void)dyyy_saveButtonTapped:(UIButton *)sender {
    // 获取表情包URL
    AWEIMEmoticonModel *emoticonModel = self.model;
    if (!emoticonModel) {
        [DYYYUtils showToast:@"无法获取表情包信息"];
        return;
    }

    NSString *urlString = nil;
    MediaType mediaType = MediaTypeImage;

    // 尝试动态URL
    if ([emoticonModel valueForKey:@"animate_url"]) {
        urlString = [emoticonModel valueForKey:@"animate_url"];
    }
    // 如果没有动态URL，则使用静态URL
    else if ([emoticonModel valueForKey:@"static_url"]) {
        urlString = [emoticonModel valueForKey:@"static_url"];
    }
    // 使用animateURLModel获取URL
    else if ([emoticonModel valueForKey:@"animateURLModel"]) {
        AWEURLModel *urlModel = [emoticonModel valueForKey:@"animateURLModel"];
        if (urlModel.originURLList.count > 0) {
            urlString = urlModel.originURLList[0];
        }
    }

    if (!urlString) {
        [DYYYUtils showToast:@"无法获取表情包链接"];
        return;
    }

    NSURL *url = [NSURL URLWithString:urlString];
    [DYYYManager downloadMedia:url
                     mediaType:MediaTypeHeic
                         audio:nil
                    completion:^(BOOL success){
                    }];
}

%end

static NSString *DYYYIMMessageStringValue(id object, NSString *selectorName) {
    if (!object || selectorName.length == 0) {
        return nil;
    }
    SEL selector = NSSelectorFromString(selectorName);
    if (!selector || ![object respondsToSelector:selector]) {
        return nil;
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    id value = [object performSelector:selector];
#pragma clang diagnostic pop
    if ([value isKindOfClass:[NSString class]] && [value length] > 0) {
        return value;
    }
    return nil;
}

static NSURL *DYYYIMEmotionDownloadURLFromMessage(AWEIMGiphyMessage *giphyMessage) {
    if (!giphyMessage) {
        return nil;
    }
    NSString *urlString = nil;
    if (giphyMessage.giphyURL.originURLList.count > 0) {
        urlString = giphyMessage.giphyURL.originURLList.firstObject;
    }
    if (urlString.length == 0) {
        NSString *animateURL = DYYYIMMessageStringValue(giphyMessage, @"animateURL");
        if (animateURL.length > 0) {
            urlString = animateURL;
        }
    }
    if (urlString.length == 0) {
        NSString *displayIconURL = DYYYIMMessageStringValue(giphyMessage, @"displayIconURL");
        if (displayIconURL.length > 0) {
            urlString = displayIconURL;
        }
    }
    if (urlString.length == 0) {
        return nil;
    }
    return [NSURL URLWithString:urlString];
}

static AWEIMCustomMenuModel *DYYYIMCreateDownloadMenuItem(AWEIMReusableCommonCell *cell) {
    if (!cell) {
        return nil;
    }
    __weak AWEIMReusableCommonCell *weakCell = cell;
    AWEIMCustomMenuModel *menuItem = [%c(AWEIMCustomMenuModel) new];
    menuItem.title = @"保存表情";
    menuItem.imageName = @"im_emoticon_interactive_tab_new";
    menuItem.trackerName = @"保存表情";
    menuItem.willPerformMenuActionSelectorBlock = ^(id arg1) {
      AWEIMReusableCommonCell *strongCell = weakCell;
      if (!strongCell) {
          [DYYYUtils showToast:@"无法获取表情包信息"];
          return;
      }
      AWEIMMessageComponentContext *context = (AWEIMMessageComponentContext *)strongCell.currentContext;
      if (!context || ![context.message isKindOfClass:%c(AWEIMGiphyMessage)]) {
          [DYYYUtils showToast:@"无法获取表情包信息"];
          return;
      }
      NSURL *downloadURL = DYYYIMEmotionDownloadURLFromMessage((AWEIMGiphyMessage *)context.message);
      if (!downloadURL) {
          [DYYYUtils showToast:@"无法获取表情包链接"];
          return;
      }
      [DYYYManager downloadMedia:downloadURL
                       mediaType:MediaTypeHeic
                           audio:nil
                      completion:^(BOOL success){
                      }];
    };
    return menuItem;
}

static NSArray *DYYYIMMenuItemsByAddingDownloadAction(NSArray *menuItems, id cell) {
    if (!DYYYGetBool(@"DYYYForceDownloadIMEmotion")) {
        return menuItems;
    }
    if (!menuItems || !cell) {
        return menuItems;
    }
    AWEIMReusableCommonCell *commonCell = [cell isKindOfClass:%c(AWEIMReusableCommonCell)] ? (AWEIMReusableCommonCell *)cell : nil;
    if (!commonCell) {
        return menuItems;
    }
    AWEIMMessageComponentContext *context = (AWEIMMessageComponentContext *)commonCell.currentContext;
    if (!context || ![context.message isKindOfClass:%c(AWEIMGiphyMessage)]) {
        return menuItems;
    }
    for (AWEIMCustomMenuModel *item in menuItems) {
        if ([item isKindOfClass:%c(AWEIMCustomMenuModel)] && [item.title isEqualToString:@"保存表情"]) {
            return menuItems;
        }
    }
    NSMutableArray *newMenuItems = [menuItems mutableCopy];
    AWEIMCustomMenuModel *downloadItem = DYYYIMCreateDownloadMenuItem(commonCell);
    if (downloadItem) {
        [newMenuItems addObject:downloadItem];
    }
    return newMenuItems ?: menuItems;
}

%group DYYYIMMenuLegacyGroup
%hook AWEIMCustomMenuComponent
- (void)msg_showMenuForBubbleFrameInScreen:(CGRect)bubbleFrame tapLocationInScreen:(CGPoint)tapLocation menuItemList:(NSArray *)menuItems moreEmoticon:(BOOL)moreEmoticon onCell:(id)cell extra:(id)extra {
    NSArray *updatedMenuItems = DYYYIMMenuItemsByAddingDownloadAction(menuItems, cell);
    %orig(bubbleFrame, tapLocation, updatedMenuItems, moreEmoticon, cell, extra);
}
%end
%end

%group DYYYIMMenuTapLocationGroup
%hook AWEIMCustomMenuComponent
- (void)msg_showMenuForBubbleFrameInScreen:(CGRect)bubbleFrame tapLocationInScreen:(CGPoint)tapLocation menuItemList:(NSArray *)menuItems menuPanelOptions:(unsigned long long)menuPanelOptions moreEmoticon:(BOOL)moreEmoticon onCell:(id)cell extra:(id)extra {
    NSArray *updatedMenuItems = DYYYIMMenuItemsByAddingDownloadAction(menuItems, cell);
    %orig(bubbleFrame, tapLocation, updatedMenuItems, menuPanelOptions, moreEmoticon, cell, extra);
}
%end
%end

%group DYYYIMMenuHighLowGroup
%hook AWEIMCustomMenuComponent
- (void)msg_showMenuForBubbleFrameInScreen:(CGRect)bubbleFrame highLocationInScreen:(CGPoint)highLocation lowLocationInScreen:(CGPoint)lowLocation tryHighLocationFirst:(BOOL)tryHighLocationFirst menuItemList:(NSArray *)menuItems menuPanelOptions:(unsigned long long)menuPanelOptions onCell:(id)cell extra:(id)extra {
    NSArray *updatedMenuItems = DYYYIMMenuItemsByAddingDownloadAction(menuItems, cell);
    %orig(bubbleFrame, highLocation, lowLocation, tryHighLocationFirst, updatedMenuItems, menuPanelOptions, cell, extra);
}
%end
%end

%hook AWEFeedTabJumpGuideView

- (void)layoutSubviews {
    %orig;
    [self removeFromSuperview];
}

%end

// 隐藏头像加号和透明
%hook LOTAnimationView
- (void)layoutSubviews {
    %orig;
    // 确保只有头像的LOTAnimationView才执行该逻辑, 防止误杀
    if ([self.superview isKindOfClass:%c(AWEPlayInteractionFollowPromptView)]) {
        if (DYYYGetBool(@"DYYYHideFollowPromptView")) {
            DYYYApplyInvisibleMask(self, NO);
            DYYYSetFollowPromptRemoved(self, YES);
            return;
        }
        DYYYSetFollowPromptRemoved(self, NO);
        if (DYYYGetBool(@"DYYYHideLOTAnimationView")) {
            // 仅通过空遮罩实现视觉隐藏，不改动 hidden/alpha，避免破坏点击命中与关注二次确认
            DYYYApplyInvisibleMask(self, YES);
            return;
        }
        DYYYApplyInvisibleMask(self, NO);
        // 应用透明度设置
        NSString *transparencyValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYAvatarViewTransparency"];
        if (transparencyValue && transparencyValue.length > 0) {
            CGFloat alphaValue = [transparencyValue floatValue];
            self.alpha = alphaValue;
        }
    }
}
%end

// 首页头像隐藏和透明
%hook AWEAdAvatarView
- (void)layoutSubviews {
    %orig;

    // 仅隐藏头像按钮本体图片与边框，不隐藏容器避免误伤装饰/光圈/加号
    BOOL hideAvatar = DYYYGetBool(@"DYYYHideAvatarButton");
    if ([self respondsToSelector:@selector(avatarButton)] && self.avatarButton) {
        DYYYSetAvatarOnlyHidden(self.avatarButton, hideAvatar);
    }
    if (hideAvatar) {
        return;
    }

    // 应用透明度设置
    NSString *transparencyValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYAvatarViewTransparency"];
    if (transparencyValue && transparencyValue.length > 0) {
        CGFloat alphaValue = [transparencyValue floatValue];
        if (alphaValue >= 0.0 && alphaValue <= 1.0) {
            self.alpha = alphaValue;
        }
    }
}
%end

// 移除同城吃喝玩乐提示框
%hook AWENearbySkyLightCapsuleView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideNearbyCapsuleView")) {
        [self removeFromSuperview];
        return;
    }
    %orig;
}
%end


// 隐藏右下音乐和取消静音按钮
%hook AFDCancelMuteAwemeView
- (void)layoutSubviews {
    %orig;

    UIView *superview = self.superview;

    if ([superview isKindOfClass:NSClassFromString(@"AWEBaseElementView")]) {
        if (DYYYGetBool(@"DYYYHideCancelMute")) {
            self.hidden = YES;
            return;
        }
    }
}
%end

// 隐藏弹幕按钮
%hook AWEPlayDanmakuInputContainView

- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideDanmuButton")) {
        self.hidden = YES;
        return;
    }
}

%end

// 隐藏评论区免费去看短剧
%hook AWEShowPlayletCommentHeaderView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideCommentViews")) {
        self.hidden = YES;
        return;
    }
}

%end

// 隐藏评论区定位
%hook AWEPOIEntryAnchorView

- (void)p_addViews {
    if (DYYYGetBool(@"DYYYHideCommentViews")) {
        return;
    }
    %orig;
}

%end

// 隐藏评论音乐
%hook AWECommentGuideLunaAnchorView
- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideCommentViews")) {
        [self setHidden:YES];
    }

    if (DYYYGetBool(@"DYYYMusicCopyText")) {
        UILabel *label = nil;
        if ([self respondsToSelector:@selector(preTitleLabel)]) {
            label = [self valueForKey:@"preTitleLabel"];
        }
        if (label && [label isKindOfClass:[UILabel class]]) {
            label.text = @"";
        }
    }
}

- (void)p_didClickSong {
    if (DYYYGetBool(@"DYYYMusicCopyText")) {
        // 通过 KVC 拿到内部的 songButton
        UIButton *btn = nil;
        if ([self respondsToSelector:@selector(songButton)]) {
            btn = (UIButton *)[self valueForKey:@"songButton"];
        }

        // 获取歌曲名并复制到剪贴板
        if (btn && [btn isKindOfClass:[UIButton class]]) {
            NSString *song = btn.currentTitle;
            if (song.length) {
                [UIPasteboard generalPasteboard].string = song;
                [DYYYToast showSuccessToastWithMessage:@"歌曲名已复制"];
            }
        }
    } else {
        %orig;
    }
}

%end

// Swift 类组
%group CommentHeaderGeneralGroup
%hook AWECommentPanelHeaderSwiftImpl_CommentHeaderGeneralView
- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideCommentViews")) {
        [self setHidden:YES];
    }
}
%end
%end
%group CommentHeaderGoodsGroup
%hook AWECommentPanelHeaderSwiftImpl_CommentHeaderGoodsView
- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideCommentViews")) {
        [self setHidden:YES];
    }
}
%end
%end
%group CommentHeaderTemplateGroup
%hook AWECommentPanelHeaderSwiftImpl_CommentHeaderTemplateAnchorView
- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideCommentViews")) {
        [self setHidden:YES];
    }
}
%end
%end
%group CommentBottomTipsVCGroup
%hook AWECommentPanelListSwiftImpl_CommentBottomTipsContainerViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig(animated);
    if (DYYYGetBool(@"DYYYHideCommentTips")) {
        ((UIViewController *)self).view.hidden = YES;
    }
}
%end
%end

// 去除隐藏大家都在搜后的留白（同时支持「隐藏评论区大家都在搜」DYYYHideInteractionSearch 与「隐藏评论区视图」DYYYHideCommentViews）
%hook AWESearchAnchorListModel

- (BOOL)hideWords {
    if (DYYYGetBool(@"DYYYHideCommentViews") || DYYYGetBool(@"DYYYHideInteractionSearch")) {
        return YES;
    }
    return %orig;
}

- (NSArray *)words {
    if (DYYYGetBool(@"DYYYHideInteractionSearch")) {
        return @[];
    }
    return %orig;
}

%end

// 41.7.0 适配：移除评论区顶部「大家都在搜」组件（无留白）
%hook _TtC25AWECommentSearchSwiftImpl40CommentPanelHeaderCellBizSearchComponent
- (id)buildVirtualView:(id)view {
    if (DYYYGetBool(@"DYYYHideInteractionSearch")) {
        return nil;
    }
    return %orig(view);
}
%end

%hook _TtC25AWECommentSearchSwiftImpl44CommentPanelHeaderCellBizPushSearchComponent
- (id)buildVirtualView:(id)view {
    if (DYYYGetBool(@"DYYYHideInteractionSearch")) {
        return nil;
    }
    return %orig(view);
}
%end

%hook AWECommentSearchAnchorView
- (void)updateWithModel:(id)model {
    if (DYYYGetBool(@"DYYYHideInteractionSearch")) {
        self.hidden = YES;
        self.alpha = 0.0;
        return;
    }
    %orig(model);
}

- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideInteractionSearch")) {
        self.hidden = YES;
        self.alpha = 0.0;
    }
}
%end

// 隐藏观看历史搜索
%hook AWEDiscoverFeedEntranceView
- (id)init {
    if (DYYYGetBool(@"DYYYHideInteractionSearch")) {
        return nil;
    }
    return %orig;
}
%end

// 隐藏校园提示
%hook AWETemplateTagsCommonView

- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideTemplateTags")) {
        UIView *parentView = self.superview;
        if (parentView) {
            parentView.hidden = YES;
        } else {
            self.hidden = YES;
        }
    }
}

%end



// 隐藏消息页顶栏头像气泡
%hook AFDSkylightCellBubble
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideAvatarBubble")) {
        [self removeFromSuperview];
    }
    %orig;
}
%end

// 隐藏消息页开启通知提示
%hook AWEIMMessageTabOptPushBannerView

- (instancetype)initWithFrame:(CGRect)frame {
    if (DYYYGetBool(@"DYYYHidePushBanner")) {
        return %orig(CGRectMake(frame.origin.x, frame.origin.y, 0, 0));
    }
    return %orig;
}

%end

// 隐藏消息页顶栏红包
%hook AWEIMMessageTabSideBarView
- (void)layoutSubviews {
    %orig;

    if (!DYYYGetBool(@"DYYYHideMessageTabRedPacket")) {
        return;
    }

    UIView *parentView = self.superview;
    if (!parentView) {
        return;
    }

    NSArray<UIView *> *siblings = [parentView.subviews copy];
    if (siblings.count <= 1) {
        return;
    }

    for (UIView *subview in siblings) {
        if (subview != self) {
            [subview removeFromSuperview];
        }
    }
}
%end

// 隐藏我的添加朋友
%hook AWEProfileNavigationButton
- (void)setupUI {

    if (DYYYGetBool(@"DYYYHideButton")) {
        return;
    }
    %orig;
}
%end

// 隐藏朋友"关注/不关注"按钮
%hook AWEFeedUnfollowFamiliarFollowAndDislikeView
- (void)showUnfollowFamiliarView {
    if (DYYYGetBool(@"DYYYHideFamiliar")) {
        self.hidden = YES;
        return;
    }
    %orig;
}

// 41.7.0 适配：showUnfollowFamiliarView 已移除，补充 layoutSubviews 兜底隐藏
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideFamiliar")) {
        self.hidden = YES;
    }
}
%end

// 隐藏朋友日常按钮
%hook AWEFamiliarNavView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideFamiliar")) {
        self.hidden = YES;
    }
    %orig;
}
%end

// 隐藏分享给朋友提示
%hook AWEPlayInteractionStrongifyShareContentView

- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideShareContentView")) {
        UIView *parentView = self.superview;
        if (parentView) {
            parentView.hidden = YES;
        } else {
            self.hidden = YES;
        }
    }
}

%end


static char kDYYYHomeLeftSideBarEntranceKey;

// 41.7.0 适配：标记首页顶栏左侧边栏入口实例，与「我的」页右上角侧边栏入口精确区分
%hook AWEHPTopBarLeftSideBarEntranceItem

- (id)entranceView {
    id view = %orig;
    if ([view isKindOfClass:[UIView class]]) {
        objc_setAssociatedObject(view, &kDYYYHomeLeftSideBarEntranceKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return view;
}

- (void)loadEntranceView {
    %orig;
    if ([self respondsToSelector:@selector(entranceView)]) {
        id view = [self entranceView];
        if ([view isKindOfClass:[UIView class]]) {
            objc_setAssociatedObject(view, &kDYYYHomeLeftSideBarEntranceKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

%end

static char kDYYYLeftSideBarVisualMaskKey;

static BOOL DYYYIsHomeLeftSideBarEntrance(UIView *view) {
    if (!view) {
        return NO;
    }
    if ([objc_getAssociatedObject(view, &kDYYYHomeLeftSideBarEntranceKey) boolValue]) {
        return YES;
    }

    // 遍历响应者链：若是「我的」/ 个人主页的侧边栏入口，绝对不处理
    BOOL isHomeVC = NO;
    UIResponder *responder = view.nextResponder;
    while (responder) {
        if ([responder isKindOfClass:[UIViewController class]]) {
            NSString *vcName = NSStringFromClass([responder class]);
            if ([vcName rangeOfString:@"Profile" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [vcName rangeOfString:@"UserHome" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [vcName rangeOfString:@"UserDetail" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [vcName rangeOfString:@"Mine" options:NSCaseInsensitiveSearch].location != NSNotFound) {
                return NO;
            }
            if ([vcName rangeOfString:@"Feed" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [vcName rangeOfString:@"HomePage" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [vcName rangeOfString:@"HPTopTab" options:NSCaseInsensitiveSearch].location != NSNotFound) {
                isHomeVC = YES;
            }
        }
        responder = responder.nextResponder;
    }

    // 结合窗口坐标判断：首页入口位于屏幕左半区，我的页入口位于屏幕右半区
    if (view.window && view.bounds.size.width > 0) {
        CGRect rectInWindow = [view convertRect:view.bounds toView:view.window];
        CGFloat screenWidth = view.window.bounds.size.width > 0 ? view.window.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
        if (CGRectGetMidX(rectInWindow) >= screenWidth * 0.5) {
            return NO;
        }
        return YES;
    }

    return isHomeVC;
}

static BOOL DYYYShouldRemoveLeftSideBarEntrance(UIView *view) {
    return DYYYGetBool(@"DYYYHideLeftSideBar") && DYYYIsHomeLeftSideBarEntrance(view);
}

static BOOL DYYYShouldVisualHideLeftSideBarEntrance(UIView *view) {
    return !DYYYGetBool(@"DYYYHideLeftSideBar") && DYYYGetBool(@"DYYYHideLeftSideBarVisual") && DYYYIsHomeLeftSideBarEntrance(view);
}

static void DYYYApplyLeftSideBarVisualMask(UIView *view, BOOL hideVisual) {
    if (!view) {
        return;
    }
    if (hideVisual) {
        CALayer *mask = objc_getAssociatedObject(view, &kDYYYLeftSideBarVisualMaskKey);
        if (!mask) {
            mask = [CALayer layer];
            mask.backgroundColor = [UIColor blackColor].CGColor;
            mask.frame = CGRectZero;
            objc_setAssociatedObject(view, &kDYYYLeftSideBarVisualMaskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        mask.frame = CGRectZero;
        if (view.layer.mask != mask) {
            view.layer.mask = mask;
        }
        view.userInteractionEnabled = YES;
    } else {
        CALayer *mask = objc_getAssociatedObject(view, &kDYYYLeftSideBarVisualMaskKey);
        if (mask && view.layer.mask == mask) {
            view.layer.mask = nil;
        }
    }
}

%hook AWELeftSideBarEntranceView

- (void)setRedDot:(id)redDot {
    %orig(nil);
}

- (void)setNumericalRedDot:(id)numericalRedDot {
    %orig(nil);
}

- (void)setHidden:(BOOL)hidden {
    if (DYYYShouldRemoveLeftSideBarEntrance(self)) {
        %orig(YES);
        return;
    }
    %orig(hidden);
}

- (void)setAlpha:(CGFloat)alpha {
    if (DYYYShouldRemoveLeftSideBarEntrance(self)) {
        %orig(0.0);
        return;
    }
    %orig(alpha);
}

- (void)addLeftSideBarEntranceView {
    %orig;
    if (DYYYShouldRemoveLeftSideBarEntrance(self)) {
        DYYYApplyLeftSideBarVisualMask(self, NO);
        self.hidden = YES;
        self.alpha = 0.0;
        self.userInteractionEnabled = NO;
    } else if (DYYYShouldVisualHideLeftSideBarEntrance(self)) {
        DYYYApplyLeftSideBarVisualMask(self, YES);
    } else {
        DYYYApplyLeftSideBarVisualMask(self, NO);
    }
}

- (void)layoutSubviews {
    %orig;

    // 隐藏左侧边栏的 badge
    for (UIView *subview in self.subviews) {
        if ([subview isKindOfClass:%c(DUXBadge)]) {
            subview.hidden = YES;
            break;
        }
    }

    // 41.7.0 适配：区分「移除左侧边栏（不可点击）」与「隐藏左侧边栏（仅视觉隐藏，原始位置可点击）」，且均保留我的页右上角入口
    if (DYYYShouldRemoveLeftSideBarEntrance(self)) {
        DYYYApplyLeftSideBarVisualMask(self, NO);
        self.hidden = YES;
        self.alpha = 0.0;
        self.userInteractionEnabled = NO;
        for (UIView *subview in self.subviews) {
            subview.hidden = YES;
        }
    } else if (DYYYShouldVisualHideLeftSideBarEntrance(self)) {
        DYYYApplyLeftSideBarVisualMask(self, YES);
    } else {
        DYYYApplyLeftSideBarVisualMask(self, NO);
    }
}

%end

%hook AWEFeedVideoButton

- (void)layoutSubviews {
    %orig;

    NSString *accessibilityLabel = self.accessibilityLabel;

    BOOL hideBtn = NO;
    BOOL hideLabel = NO;

    if ([accessibilityLabel isEqualToString:@"点赞"]) {
        hideBtn = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideLikeButton"];
        hideLabel = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideLikeLabel"];
    } else if ([accessibilityLabel isEqualToString:@"评论"]) {
        hideBtn = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideCommentButton"];
        hideLabel = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideCommentLabel"];
    } else if ([accessibilityLabel isEqualToString:@"分享"]) {
        hideBtn = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideShareButton"];
        hideLabel = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideShareLabel"];
    } else if ([accessibilityLabel isEqualToString:@"收藏"]) {
        hideBtn = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideCollectButton"];
        hideLabel = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideCollectLabel"];
    }

    if (!hideBtn && !hideLabel) {
        return; // 设置未启用，无需额外处理
    }

    if (hideBtn) {
        [self removeFromSuperview];
        return;
    }

    static char kDYLabelCacheKey;
    NSArray *cachedLabels = objc_getAssociatedObject(self, &kDYLabelCacheKey);
    if (!cachedLabels) {
        NSMutableArray *labels = [NSMutableArray array];
        for (UIView *subview in self.subviews) {
            if ([subview isKindOfClass:[UILabel class]]) {
                [labels addObject:subview];
            }
        }
        cachedLabels = [labels copy];
        objc_setAssociatedObject(self, &kDYLabelCacheKey, cachedLabels, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    for (UILabel *label in cachedLabels) {
        label.hidden = hideLabel;
    }
}

%end

%hook UIButton

- (void)layoutSubviews {
    %orig;

    NSString *accessibilityLabel = self.accessibilityLabel;

    if ([accessibilityLabel isEqualToString:@"拍照搜同款"] || [accessibilityLabel isEqualToString:@"扫一扫"]) {
        if (DYYYGetBool(@"DYYYHideScancode")) {
            [self removeFromSuperview];
        }
    }

    if ([accessibilityLabel isEqualToString:@"返回"]) {
        if (DYYYGetBool(@"DYYYHideBack")) {
            UIView *parent = self.superview;
            // 父视图是AWEBaseElementView(排除用户主页返回按钮) 按钮类不是AWENoxusHighlightButton(排除横屏返回按钮)
            if ([parent isKindOfClass:%c(AWEBaseElementView)] && ![self isKindOfClass:%c(AWENoxusHighlightButton)]) {
                [self removeFromSuperview];
            }
            return;
        }
    }
}

%end

%hook AWEHPSearchBubbleEntranceView
- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideSearchBubble")) {
        [self removeFromSuperview];
        return;
    }
}

%end

%hook AWEFeedLiveTabTopSelectionView
- (void)setHideTimer:(id)timer {
    if (DYYYGetBool(@"DYYYDisableAutoHideLive")) {
        timer = nil;
    }
    %orig(timer);
}
%end

%hook AWEMusicCoverButton

- (void)layoutSubviews {
    %orig;
    NSString *accessibilityLabel = self.accessibilityLabel;
    if ([accessibilityLabel isEqualToString:@"音乐详情"]) {
        if (DYYYGetBool(@"DYYYHideMusicButton")) {
            UIView *parent = self.superview;
            if (parent) {
                [parent removeFromSuperview];
            }
            return;
        }
    }
}

%end

%hook AWEPlayInteractionListenFeedView
- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideMusicButton")) {
        [self removeFromSuperview];
        return;
    }
}
%end

%hook AWEPlayInteractionFollowPromptView

- (void)layoutSubviews {
    %orig;

    NSString *accessibilityLabel = self.accessibilityLabel;

    if (DYYYGetBool(@"DYYYHideFollowPromptView")) {
        DYYYApplyInvisibleMask(self, NO);
        if ([accessibilityLabel isEqualToString:@"关注"] || accessibilityLabel.length == 0) {
            DYYYSetFollowPromptRemoved(self, YES);
        }
        return;
    }

    DYYYSetFollowPromptRemoved(self, NO);

    if (DYYYGetBool(@"DYYYHideLOTAnimationView")) {
        // 仅视觉隐藏，不改变 hidden/alpha/userInteractionEnabled，保留点击及二次确认
        DYYYApplyInvisibleMask(self, YES);
        return;
    }

    DYYYApplyInvisibleMask(self, NO);
}

%end

%hook AWEPlayInteractionElementMaskView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideGradient")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

%hook AWEGradientView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideGradient")) {
        UIView *parent = self.superview;
        if ([parent.accessibilityLabel isEqualToString:@"暂停，按钮"] || [parent.accessibilityLabel isEqualToString:@"播放，按钮"] || [parent.accessibilityLabel isEqualToString:@"“切换视角，按钮"] ||
            [parent isKindOfClass:%c(AWEStoryProgressContainerView)]) {
            self.hidden = YES;
        }
        return;
    }
    %orig;
}
%end

%hook AWEHotSpotBlurView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideGradient")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

%hook AWEHotSearchInnerBottomView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideHotSearch")) {
        [self removeFromSuperview];
        return;
    }
    %orig;
}
%end

// 隐藏双指缩放虾线
%hook AWELoadingAndVolumeView

- (void)layoutSubviews {
    %orig;
    self.hidden = YES;
    return;
}

%end

// 隐藏状态栏
%hook AWEFeedRootViewController
- (BOOL)prefersStatusBarHidden {
    if (DYYYGetBool(@"DYYYHideStatusbar")) {
        return YES;
    } else {
        if (class_getInstanceMethod([self class], @selector(prefersStatusBarHidden)) != class_getInstanceMethod([%c(AWEFeedRootViewController) class], @selector(prefersStatusBarHidden))) {
            return %orig;
        }
        return NO;
    }
}
%end

// 直播状态栏
%hook IESLiveAudienceViewController
- (BOOL)prefersStatusBarHidden {
    if (DYYYGetBool(@"DYYYHideStatusbar")) {
        return YES;
    } else {
        if (class_getInstanceMethod([self class], @selector(prefersStatusBarHidden)) !=
            class_getInstanceMethod([%c(IESLiveAudienceViewController) class], @selector(prefersStatusBarHidden))) {
            return %orig;
        }
        return NO;
    }
}
%end

// 主页状态栏
%hook AWEAwemeDetailTableViewController
- (BOOL)prefersStatusBarHidden {
    if (DYYYGetBool(@"DYYYHideStatusbar")) {
        return YES;
    } else {
        if (class_getInstanceMethod([self class], @selector(prefersStatusBarHidden)) !=
            class_getInstanceMethod([%c(AWEAwemeDetailTableViewController) class], @selector(prefersStatusBarHidden))) {
            return %orig;
        }
        return NO;
    }
}
%end

// 热点状态栏
%hook AWEAwemeHotSpotTableViewController
- (BOOL)prefersStatusBarHidden {
    if (DYYYGetBool(@"DYYYHideStatusbar")) {
        return YES;
    } else {
        if (class_getInstanceMethod([self class], @selector(prefersStatusBarHidden)) !=
            class_getInstanceMethod([%c(AWEAwemeHotSpotTableViewController) class], @selector(prefersStatusBarHidden))) {
            return %orig;
        }
        return NO;
    }
}
%end

// 图文状态栏
%hook AWEFullPageFeedNewContainerViewController
- (BOOL)prefersStatusBarHidden {
    if (DYYYGetBool(@"DYYYHideStatusbar")) {
        return YES;
    } else {
        if (class_getInstanceMethod([self class], @selector(prefersStatusBarHidden)) !=
            class_getInstanceMethod([%c(AWEFullPageFeedNewContainerViewController) class], @selector(prefersStatusBarHidden))) {
            return %orig;
        }
        return NO;
    }
}
%end

// 41.7.0 适配：AWEFullPageFeedNewContainerViewController 更名为 AWEFullPageFeedContainerViewController
%hook AWEFullPageFeedContainerViewController
- (BOOL)prefersStatusBarHidden {
    if (DYYYGetBool(@"DYYYHideStatusbar")) {
        return YES;
    } else {
        if (class_getInstanceMethod([self class], @selector(prefersStatusBarHidden)) !=
            class_getInstanceMethod([%c(AWEFullPageFeedContainerViewController) class], @selector(prefersStatusBarHidden))) {
            return %orig;
        }
        return NO;
    }
}
%end

// 纯净模式状态栏
%hook AFDPureModePageContainerViewController
- (BOOL)prefersStatusBarHidden {
    if (DYYYGetBool(@"DYYYHideStatusbar")) {
        return YES;
    } else {
        if (class_getInstanceMethod([self class], @selector(prefersStatusBarHidden)) !=
            class_getInstanceMethod([%c(AFDPureModePageContainerViewController) class], @selector(prefersStatusBarHidden))) {
            return %orig;
        }
        return NO;
    }
}
%end


%hook AWEPlayInteractionSearchAnchorView

- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideInteractionSearch")) {
        [self removeFromSuperview];
        return;
    }
    %orig;
}

%end


// 隐藏暂停关键词
%hook AWEFeedPauseRelatedWordComponent

- (id)updateViewWithModel:(id)arg0 {
    if (DYYYGetBool(@"DYYYHidePauseVideoRelatedWord")) {
        return nil;
    }
    return %orig;
}

- (id)pauseContentWithModel:(id)arg0 {
    if (DYYYGetBool(@"DYYYHidePauseVideoRelatedWord")) {
        return nil;
    }
    return %orig;
}

- (id)recommendsWords {
    if (DYYYGetBool(@"DYYYHidePauseVideoRelatedWord")) {
        return nil;
    }
    return %orig;
}

- (void)showRelatedRecommendPanelControllerWithSelectedText:(id)arg0 {
    if (DYYYGetBool(@"DYYYHidePauseVideoRelatedWord")) {
        return;
    }
    %orig;
}

- (void)setupUI {
    %orig;
    if (DYYYGetBool(@"DYYYHidePauseVideoRelatedWord")) {
        if (self.relatedView) {
            self.relatedView.hidden = YES;
        }
    }
}

%end

// 隐藏视频顶部搜索框、隐藏搜索框背景、应用全局透明
%hook AWESearchEntranceView

- (void)layoutSubviews {

    if (DYYYGetBool(@"DYYYHideSearchEntrance")) {
        self.hidden = YES;
        return;
    }
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideSearchEntranceIndicator"]) {
        static char kDYSearchIndicatorKey;
        NSArray *indicatorViews = objc_getAssociatedObject(self, &kDYSearchIndicatorKey);
        if (!indicatorViews) {
            NSMutableArray *tmp = [NSMutableArray array];
            for (UIView *subviews in self.subviews) {
                if ([subviews isKindOfClass:%c(UIImageView)] && [NSStringFromClass([((UIImageView *)subviews).image class]) isEqualToString:@"_UIResizableImage"]) {
                    [tmp addObject:subviews];
                }
            }
            indicatorViews = [tmp copy];
            objc_setAssociatedObject(self, &kDYSearchIndicatorKey, indicatorViews, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }

        for (UIImageView *imgView in indicatorViews) {
            imgView.hidden = YES;
        }
    }

    %orig;
}

%end

// 隐藏视频滑条 + 全局透明度同步
%hook AWEStoryProgressSlideView

- (void)setAlpha:(CGFloat)alpha {
    BOOL isApplyingGlobal = (dyyyGlobalTransparencyMutationDepth > 0);
    if (!isApplyingGlobal) {
        objc_setAssociatedObject(self, &kDYYYGlobalTransparencyBaseAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CGFloat finalAlpha = alpha;
    if (!isApplyingGlobal && self.tag != DYYY_IGNORE_GLOBAL_ALPHA_TAG && gGlobalTransparency != kInvalidAlpha && !DYYYHasGlobalTransparencyAncestor(self)) {
        CGFloat clampedAlpha = MIN(MAX(alpha, 0.0), 1.0);
        finalAlpha = clampedAlpha * gGlobalTransparency;
    }

    if (fabs(self.alpha - finalAlpha) >= 0.01) {
        %orig(finalAlpha);
    }
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) {
        if (!DYYYHasGlobalTransparencyAncestor(self)) {
            [self dyyy_applyGlobalTransparency];
        }
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dyyy_applyGlobalTransparency) name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    } else {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    %orig;
}

- (void)layoutSubviews {
    %orig;

    BOOL shouldHide = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideStoryProgressSlide"];
    if (!shouldHide)
        return;

    static char kDYStoryProgressCacheKey;
    UIView *targetView = objc_getAssociatedObject(self, &kDYStoryProgressCacheKey);
    if (!targetView) {
        for (UIView *obj in self.subviews) {
            if ([obj isKindOfClass:NSClassFromString(@"UISlider")] || obj.frame.size.height < 5) {
                targetView = obj.superview;
                break;
            }
        }
        if (targetView) {
            objc_setAssociatedObject(self, &kDYStoryProgressCacheKey, targetView, OBJC_ASSOCIATION_ASSIGN);
        }
    }

    if (targetView) {
        targetView.hidden = YES;
    }
}

%end

// 隐藏好友分享私信 + 修复日常快捷回复与文案重叠
%hook AFDNewFastReplyView

- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHidePrivateMessages")) {
        UIView *parentView = self.superview;
        if (parentView) {
            parentView.hidden = YES;
        } else {
            self.hidden = YES;
        }
        return;
    }

    DYYYTriggerLeftStackRelayoutForFastReply((UIView *)self);
}

- (void)updateUI {
    %orig;
    if (!DYYYGetBool(@"DYYYHidePrivateMessages")) {
        DYYYTriggerLeftStackRelayoutForFastReply((UIView *)self);
    }
}

- (void)updateWithConfig:(id)config {
    %orig(config);
    if (!DYYYGetBool(@"DYYYHidePrivateMessages")) {
        DYYYTriggerLeftStackRelayoutForFastReply((UIView *)self);
    }
}

- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window && !DYYYGetBool(@"DYYYHidePrivateMessages")) {
        DYYYTriggerLeftStackRelayoutForFastReply((UIView *)self);
    }
}

- (void)setHidden:(BOOL)hidden {
    %orig(hidden);
    if (!hidden && !DYYYGetBool(@"DYYYHidePrivateMessages")) {
        DYYYTriggerLeftStackRelayoutForFastReply((UIView *)self);
    }
}

%end

%hook AWEPlayInteractionBottomButtonFastReplyComponent

- (void)showFastReplyView:(id)view {
    %orig(view);
    if (!DYYYGetBool(@"DYYYHidePrivateMessages")) {
        UIView *target = [view isKindOfClass:[UIView class]] ? (UIView *)view : ([self respondsToSelector:@selector(buttonView)] ? self.buttonView : nil);
        DYYYTriggerLeftStackRelayoutForFastReply(target);
    }
}

- (void)updateFastReplyView {
    %orig;
    if (!DYYYGetBool(@"DYYYHidePrivateMessages") && [self respondsToSelector:@selector(buttonView)]) {
        DYYYTriggerLeftStackRelayoutForFastReply(self.buttonView);
    }
}

%end

%hook AFDFastReplyView

- (void)layoutSubviews {
    %orig;
    DYYYTriggerLeftStackRelayoutForFastReply((UIView *)self);
}

%end

%hook AWECommentInputFastEmojiBar

- (void)layoutSubviews {
    %orig;
    DYYYTriggerLeftStackRelayoutForFastReply((UIView *)self);
}

%end

// 隐藏文案下方推荐应用下载/引流横幅（41.7.0 核验：DiversionBar / 抖音精选 UG 底栏 / 汽水音乐 MeetMusic）
static void DYYYRemoveRecommendAppDownloadView(id viewObject) {
    if (![viewObject isKindOfClass:[UIView class]]) {
        return;
    }
    UIView *view = (UIView *)viewObject;
    view.hidden = YES;
    view.alpha = 0.0;
    [view removeFromSuperview];
}

%hook AWEPlayInteractionDiversionBar

- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        DYYYRemoveRecommendAppDownloadView(self);
        return;
    }
    %orig;
}

- (void)didMoveToWindow {
    %orig;
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        DYYYRemoveRecommendAppDownloadView(self);
    }
}

- (void)applyContent:(id)content {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        DYYYRemoveRecommendAppDownloadView(self);
        return;
    }
    %orig(content);
}

%end

%hook AWEPlayInteractionNewDiversionBarBottomElement

- (id)activateInfoWithData:(id)data {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        return nil;
    }
    return %orig(data);
}

- (void)setDiversionBarView:(AWEPlayInteractionDiversionBar *)view {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        DYYYRemoveRecommendAppDownloadView(view);
        %orig(nil);
        return;
    }
    %orig(view);
}

- (void)layoutElementView {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        if ([self respondsToSelector:@selector(diversionBarView)]) {
            DYYYRemoveRecommendAppDownloadView(self.diversionBarView);
        }
        return;
    }
    %orig;
}

- (void)applyViewModelToView {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        if ([self respondsToSelector:@selector(diversionBarView)]) {
            DYYYRemoveRecommendAppDownloadView(self.diversionBarView);
        }
        return;
    }
    %orig;
}

- (void)applyViewModelToViewAnimated:(BOOL)animated duration:(double)duration {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        if ([self respondsToSelector:@selector(diversionBarView)]) {
            DYYYRemoveRecommendAppDownloadView(self.diversionBarView);
        }
        return;
    }
    %orig(animated, duration);
}

%end

%hook AWEDouYinSelectUGBottomBarController

- (BOOL)canShowBottomBarForAweme:(id)aweme {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        return NO;
    }
    return %orig(aweme);
}

- (void)updateBottomBarWithAweme:(id)aweme updateTiming:(long long)timing {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        if ([self respondsToSelector:@selector(appGuideView)]) {
            DYYYRemoveRecommendAppDownloadView(self.appGuideView);
        }
        if ([self respondsToSelector:@selector(appGuideContainer)]) {
            DYYYRemoveRecommendAppDownloadView(self.appGuideContainer);
        }
        return;
    }
    %orig(aweme, timing);
}

- (void)bottomBarAddedToContainer:(id)container {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        if ([self respondsToSelector:@selector(appGuideView)]) {
            DYYYRemoveRecommendAppDownloadView(self.appGuideView);
        }
        if ([self respondsToSelector:@selector(appGuideContainer)]) {
            DYYYRemoveRecommendAppDownloadView(self.appGuideContainer);
        }
        return;
    }
    %orig(container);
}

- (void)setAppGuideView:(UIView *)view {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        DYYYRemoveRecommendAppDownloadView(view);
        %orig(nil);
        return;
    }
    %orig(view);
}

- (void)setAppGuideContainer:(UIView *)view {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        DYYYRemoveRecommendAppDownloadView(view);
        %orig(nil);
        return;
    }
    %orig(view);
}

%end

%hook AWEDouYinSelectUGBottomBarContainerView

- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        DYYYRemoveRecommendAppDownloadView(self);
        return;
    }
    %orig;
}

- (void)didMoveToWindow {
    %orig;
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        DYYYRemoveRecommendAppDownloadView(self);
    }
}

%end

%hook AWEFeedMeetMusicView

- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        DYYYRemoveRecommendAppDownloadView(self);
        return;
    }
    %orig;
}

- (void)didMoveToWindow {
    %orig;
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        DYYYRemoveRecommendAppDownloadView(self);
    }
}

- (void)updateAnchor:(id)anchor {
    if (DYYYGetBool(@"DYYYHideRecommendAppDownload")) {
        DYYYRemoveRecommendAppDownloadView(self);
        return;
    }
    %orig(anchor);
}

%end



// 隐藏直播发现
%hook AWEFeedLiveTabRevisitControlView

- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideLiveDiscovery")) {
        self.hidden = YES;
        return;
    }
}
%end

%hook IESLiveDynamicRankListEntranceView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideLiveDetail")) {
        self.hidden = YES;
        return;
    }
}
%end

%hook _TtC18IESLiveRevenueImpl34IESLiveDynamicRankListEntranceView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideLiveDetail")) {
        self.hidden = YES;
        return;
    }
}
%end

%hook IESLiveMatrixEntranceView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideLiveDetail")) {
        self.hidden = YES;
        return;
    }
}
%end

%hook IESLiveShortTouchActionView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideTouchView")) {
        self.hidden = YES;
        return;
    }
}
%end

%hook IESLiveLotteryAnimationViewNew
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideTouchView")) {
        self.hidden = YES;
        return;
    }
}
%end

%hook IESLiveConfigurableShortTouchEntranceView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideTouchView")) {
        self.hidden = YES;
        return;
    }
}
%end

%hook IESLiveRedEnvelopeAniLynxView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideTouchView")) {
        self.hidden = YES;
        return;
    }
}
%end

// 隐藏直播点歌
%hook IESLiveKTVSongIndicatorView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideKTVSongIndicator")) {
        self.hidden = YES;
        return;
    }
}
%end

// 隐藏昵称右侧
%hook UILabel

static NSHashTable *processedParentViews = nil;

+ (void)load {
    %orig;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
      processedParentViews = [NSHashTable weakObjectsHashTable];
    });
}

- (void)layoutSubviews {
    %orig;

    BOOL hideRightLabel = DYYYGetBool(@"DYYYHideRightLabel");
    if (!hideRightLabel)
        return;

    NSString *accessibilityLabel = self.accessibilityLabel;
    if (!accessibilityLabel || accessibilityLabel.length == 0)
        return;

    // 避免重复处理同一个父视图
    UIView *parentView = self.superview;
    if (!parentView)
        return;

    @synchronized(processedParentViews) {
        if ([processedParentViews containsObject:parentView]) {
            return;
        }
    }

    NSString *trimmedLabel = [accessibilityLabel stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    BOOL shouldRemove = NO;

    if ([trimmedLabel hasSuffix:@"人共创"] && trimmedLabel.length > 3) {
        NSString *prefix = [trimmedLabel substringToIndex:trimmedLabel.length - 3];
        NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
        shouldRemove = ([prefix rangeOfCharacterFromSet:nonDigits].location == NSNotFound);
    }

    if (!shouldRemove) {
        shouldRemove = [trimmedLabel isEqualToString:@"章节要点"] || [trimmedLabel isEqualToString:@"图集"] || [trimmedLabel isEqualToString:@"下一章"];
    }

    if (shouldRemove) {
        @synchronized(processedParentViews) {
            [processedParentViews addObject:parentView];
        }

        UIView *grandparentView = parentView.superview; // 爷爷视图

        if (grandparentView) {

            dispatch_async(dispatch_get_main_queue(), ^{
              if ([grandparentView isKindOfClass:[UIStackView class]]) {
                  UIStackView *stackView = (UIStackView *)grandparentView;
                  [stackView removeArrangedSubview:parentView];
              }

              [parentView removeFromSuperview];

              // 强制刷新爷爷视图布局
              [grandparentView setNeedsLayout];
              [grandparentView layoutIfNeeded];
            });
        }
    }
}

%end

// 隐藏顶栏关注下的提示线
%hook AWEFeedMultiTabSelectedContainerView

- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideTopBarLine")) {
        self.hidden = YES;
    }
}

%end

%hook AFDRecommendToFriendEntranceLabel
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideRecommendTips")) {
        if (self.accessibilityLabel) {
            [self removeFromSuperview];
        }
    }
}

%end

// 隐藏个人页空白/发布引导与营销分享卡片（不再误杀「私密作品」入口）
%hook AWEUserProfileUGCContributionGuideEmptyCollectionViewCell

- (void)didMoveToSuperview {
    %orig;
    if (DYYYGetBool(@"DYYYHidePostView")) {
        self.hidden = YES;
        self.alpha = 0.0;
    }
}

- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHidePostView")) {
        self.hidden = YES;
        self.alpha = 0.0;
    }
}

- (void)configWithUserModel:(id)model context:(id)context {
    %orig;
    if (DYYYGetBool(@"DYYYHidePostView")) {
        self.hidden = YES;
        self.alpha = 0.0;
    }
}

- (void)configEmptyCardWithUserModel:(id)model context:(id)context {
    %orig;
    if (DYYYGetBool(@"DYYYHidePostView")) {
        self.hidden = YES;
        self.alpha = 0.0;
    }
}

%end

%hook AWEUserProfileUGCContributionGuideSectionController

- (CGSize)sizeForItemAtIndex:(NSInteger)index model:(id)model collectionViewSize:(CGSize)size {
    if (DYYYGetBool(@"DYYYHidePostView")) {
        return CGSizeZero;
    }
    return %orig;
}

- (void)configCell:(id)cell index:(NSInteger)index model:(id)model {
    if (DYYYGetBool(@"DYYYHidePostView")) {
        if ([cell isKindOfClass:[UIView class]]) {
            ((UIView *)cell).hidden = YES;
        }
        return;
    }
    %orig;
}

%end

%hook AWEProfilePostEmptyPublishGuideCollectionViewCell

- (void)didMoveToSuperview {
    %orig;
    if (DYYYGetBool(@"DYYYHidePostView")) {
        if ([(UIView *)self superview]) {
            [(UIView *)self setHidden:YES];
        }
    }
}

%end

// 41.7.0 适配：个人页发布引导卡片更名为 AWEProfilePublishGuideCollectionViewCell
%hook AWEProfilePublishGuideCollectionViewCell

- (void)didMoveToSuperview {
    %orig;
    if (DYYYGetBool(@"DYYYHidePostView")) {
        if ([(UIView *)self superview]) {
            [(UIView *)self setHidden:YES];
        }
    }
}

%end

%hook AWEProfileTaskCardStyleListCollectionViewCell
- (BOOL)shouldShowPublishGuide {
    if (DYYYGetBool(@"DYYYHidePostView")) {
        return NO;
    }
    return %orig;
}
%end

%hook AWEProfileRichEmptyView

- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHidePostView")) {
        self.hidden = YES;
    }
}

- (void)setTitle:(id)title {
    if (DYYYGetBool(@"DYYYHidePostView")) {
        self.hidden = YES;
        return;
    }
    %orig(title);
}

- (void)setDetail:(id)detail {
    if (DYYYGetBool(@"DYYYHidePostView")) {
        self.hidden = YES;
        return;
    }
    %orig(detail);
}
%end

// 隐藏关注直播顶端的直播视图
%hook AWENewLiveSkylightViewController

- (void)showSkylight:(BOOL)arg0 animated:(BOOL)arg1 actionMethod:(unsigned long long)arg2 {
    if (DYYYGetBool(@"DYYYHideLiveView")) {
        return;
    }
    %orig(arg0, arg1, arg2);
}

- (void)updateIsSkylightShowing:(BOOL)arg0 {
    if (DYYYGetBool(@"DYYYHideLiveView")) {
        %orig(NO);
    } else {
        %orig(arg0);
    }
}

%end

// 隐藏关注直播
%hook AWELiveSkylightViewModel

- (id)dataSource {
	BOOL DYYYHideConcernCapsuleView = DYYYGetBool(@"DYYYHideConcernCapsuleView");
	if (DYYYHideConcernCapsuleView) {
		return nil;
	}
	return %orig;
}

- (void)setDataSource:(id)dataSource {
	BOOL DYYYHideConcernCapsuleView = DYYYGetBool(@"DYYYHideConcernCapsuleView");
	if (DYYYHideConcernCapsuleView) {
		%orig(nil);
		return;
	}
	%orig;
}

%end

%hook AWELiveAutoEnterStyleAView

- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideLiveView")) {
        self.hidden = YES;
        return;
    }
}

%end

// 隐藏同城顶端
%hook AWENearbyFullScreenViewModel

- (void)setShowSkyLight:(id)arg1 {
    if (DYYYGetBool(@"DYYYHideMenuView")) {
        arg1 = nil;
    }
    %orig(arg1);
}

- (void)setHaveSkyLight:(id)arg1 {
    if (DYYYGetBool(@"DYYYHideMenuView")) {
        arg1 = nil;
    }
    %orig(arg1);
}

%end

// 隐藏笔记
%hook AWECorrelationItemTag

- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideItemTag")) {
        self.hidden = YES;
        return;
    }
}

%end

// 屏蔽模板按钮组件（底部互动）- hook button 方法返回 nil
%hook AWEPlayInteractionTemplateButton
- (id)button {
	BOOL DYYYHideBottomInteraction = DYYYGetBool(@"DYYYHideBottomInteraction");
	if (DYYYHideBottomInteraction) {
		return nil;
	}
	return %orig;
}

- (void)setButton:(id)button {
	BOOL DYYYHideBottomInteraction = DYYYGetBool(@"DYYYHideBottomInteraction");
	if (DYYYHideBottomInteraction) {
		return;  // 不设置按钮
	}
	%orig;
}
%end

// 隐藏右上搜索，但可点击
%hook AWEHPDiscoverFeedEntranceView

- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideDiscover")) {
        UIView *firstSubview = self.subviews.firstObject;
        if ([firstSubview isKindOfClass:[UIImageView class]]) {
            ((UIImageView *)firstSubview).image = nil;
        }
    }
}

%end

// 隐藏点击进入直播间
%hook AWELiveFeedStatusLabel
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideEnterLive")) {
        UIView *parentView = self.superview;
        UIView *grandparentView = parentView.superview;

        if (grandparentView) {
            grandparentView.hidden = YES;
            return;
        } else if (parentView) {
            parentView.hidden = YES;
            return;
        } else {
            self.hidden = YES;
            return;
        }
    }
    %orig;
}
%end

// 去除消息群直播提示
%hook AWEIMCellLiveStatusContainerView

- (void)p_initUI {
    if (![[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYHideGroupLiveIndicator"])
        %orig;
}
%end

%hook AWELiveStatusIndicatorView

- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideGroupLiveIndicator")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

%hook AWELiveFeedLabelTagView
- (void)layoutSubviews {

    if (DYYYGetBool(@"DYYYHideLiveCapsuleView")) {
        UIView *parentView = self.superview;
        if (parentView) {
            parentView.hidden = YES;
            return;
        } else {
            self.hidden = YES;
            return;
        }
    }
    %orig;
}

%end

%hook AWEPlayInteractionLiveExtendGuideView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideLiveCapsuleView")) {
        [self removeFromSuperview];
        return;
    }
    %orig;
}
%end

// 隐藏首页直播胶囊
%hook AWEHPTopTabItemBadgeContentView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideConcernCapsuleView")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

// 隐藏群商店
%hook AWEIMFansGroupTopDynamicDomainTemplateView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideGroupShop")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

// 去除群聊天输入框上方快捷方式
%hook AWEIMInputActionBarInteractor

- (void)p_setupUI {
    if (DYYYGetBool(@"DYYYHideGroupInputActionBar")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

// 隐藏相机定位
%hook AWETemplateCommonView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideCameraLocation")) {
        [self removeFromSuperview];
    }
}
%end

// 隐藏侧栏红点
%hook AWEHPTopBarCTAItemView

- (void)showRedDot {
    if (![[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYHideSidebarDot"])
        %orig;
}

- (void)hideCountRedDot {
    if (![[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYHideSidebarDot"])
        %orig;
}

- (void)layoutSubviews {
    %orig;

    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideSidebarDot"]) {
        return;
    }

    static char kDYSidebarBadgeCacheKey;
    NSArray *cachedBadges = objc_getAssociatedObject(self, &kDYSidebarBadgeCacheKey);
    if (!cachedBadges) {
        NSMutableArray *badges = [NSMutableArray array];
        for (UIView *subview in self.subviews) {
            if ([subview isKindOfClass:%c(DUXBadge)]) {
                [badges addObject:subview];
            }
        }
        cachedBadges = [badges copy];
        objc_setAssociatedObject(self, &kDYSidebarBadgeCacheKey, cachedBadges, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    for (UIView *badge in cachedBadges) {
        badge.hidden = YES;
    }
}
%end

// 隐藏搜同款
%hook ACCStickerContainerView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideSearchSame")) {
        [self removeFromSuperview];
    }
}
%end

// 隐藏礼物展馆
%hook BDXWebView
- (void)layoutSubviews {
    %orig;

    BOOL enabled = DYYYGetBool(@"DYYYHideGiftPavilion");
    if (!enabled)
        return;

    NSString *title = [self valueForKey:@"title"];

    if ([title containsString:@"任务Banner"] || [title containsString:@"活动Banner"]) {
        self.hidden = YES;
    }
}
%end

%hook AWEVideoTypeTagView

- (void)setupUI {
    if (![[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYHideLiveGIF"])
        %orig;
}
%end

// 隐藏直播广场
%hook IESLiveFeedDrawerEntranceView
- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideLivePlayground")) {
        self.hidden = YES;
    }
}

%end

// 隐藏直播退出清屏、投屏按钮
%hook IESLiveButton

- (void)layoutSubviews {
    %orig;
    BOOL hideClear = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideLiveRoomClear"];
    BOOL hideMirror = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideLiveRoomMirroring"];
    BOOL hideFull = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideLiveRoomFullscreen"];
    BOOL hideClose = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideLiveRoomClose"];

    if (!(hideClear || hideMirror || hideFull)) {
        return;
    }

    NSString *label = self.accessibilityLabel;
    if (hideClear && [label isEqualToString:@"退出清屏"] && self.superview) {
        [self.superview removeFromSuperview];
        return;
    } else if (hideMirror && [label isEqualToString:@"投屏"] && self.superview) {
        self.superview.hidden = YES;
        return;
    } else if (hideFull && [label isEqualToString:@"横屏"] && self.superview) {
        static char kDYLiveButtonCacheKey;
        NSArray *cached = objc_getAssociatedObject(self, &kDYLiveButtonCacheKey);
        if (!cached) {
            cached = [self.subviews copy];
            objc_setAssociatedObject(self, &kDYLiveButtonCacheKey, cached, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        for (UIView *subview in cached) {
            subview.hidden = YES;
        }
        return;
    } else if (hideClose && [self.superview isKindOfClass:%c(HTSLive4LayerContainerView)]) {
        self.hidden = YES;
        return;
    }
}

%end

// 隐藏直播间右上方关闭直播按钮
%hook IESLiveLayoutPlaceholderView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideLiveRoomClose")) {
        [self removeFromSuperview];
        return;
    }
}
%end

// 隐藏直播间流量弹窗
%hook AWELiveFlowAlertView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideCellularAlert")) {
        self.hidden = YES;
        return;
    }
}
%end

// 隐藏直播间商品和推广
%hook IESECLivePluginLayoutView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideLiveGoodsMsg")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

%hook IESECLiveCardSizeComponent
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideLiveGoodsMsg")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

%hook IESECLiveGoodsCardView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideLiveGoodsMsg")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

%hook IESLiveBottomRightCardView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideLiveGoodsMsg")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

%hook IESLiveGameCPExplainCardContainerImpl
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideLiveGoodsMsg")) {
        self.hidden = YES;
        return;
    }
}
%end

%hook AWEPOILivePurchaseAtmosphereView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideLiveGoodsMsg") && self.superview) {
        self.superview.hidden = YES;
        return;
    }
    %orig;
}
%end

// 41.7.0 适配：POI 直播购买氛围视图迁移为 IESLLLivePurchaseAtmosphereView
%hook IESLLLivePurchaseAtmosphereView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideLiveGoodsMsg") && self.superview) {
        self.superview.hidden = YES;
        return;
    }
    %orig;
}
%end

%hook IESLiveActivityBannnerView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideLiveGoodsMsg")) {
        [self removeFromSuperview];
        return;
    }
    %orig;
}
%end

// 隐藏直播间点赞动画
%hook HTSLiveDiggView
- (void)setIconImageView:(UIImageView *)arg1 {
    if (DYYYGetBool(@"DYYYHideLiveLikeAnimation")) {
        %orig(nil);
    } else {
        %orig(arg1);
    }
}
%end

// 隐藏直播间文字贴纸
%hook IESLiveStickerView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideStickerView")) {
        [self removeFromSuperview];
        return;
    }
    %orig;
}
%end

// 隐藏直播间礼物挑战
%hook IESLiveGroupLiveComponentView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideGroupComponent")) {
        [self removeFromSuperview];
        return;
    }
    %orig;
}
%end

// 预约直播
%hook IESLivePreAnnouncementPanelViewNew
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideStickerView")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

// 隐藏会员进场特效
%hook IESLiveDynamicUserEnterView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideLivePopup")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

// 会员进场特效: 高版本启用swift类名
%hook _TtC18IESLiveRevenueImpl32IESLiveSwiftDynamicUserEnterView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideLivePopup")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

// 隐藏特殊进场特效
%hook PlatformCanvasView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideLivePopup")) {
        UIView *pview = self.superview;
        UIView *gpview = pview.superview;
        // 基于accessibilitylabel的判断
        BOOL isLynxView = [pview isKindOfClass:%c(UILynxView)] && [gpview isKindOfClass:%c(LynxView)] && [gpview.accessibilityLabel isEqualToString:@"lynxview"];
        // 基于最近的视图控制器IESLiveAudienceViewController的判断
        UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:self];
        BOOL isLiveAudienceVC = [vc isKindOfClass:%c(IESLiveAudienceViewController)];
        if (isLynxView && isLiveAudienceVC) {
            self.hidden = YES;
        }
    }
    return;
}
%end

// 特殊视频进场特效:高版本启用swift类名
%hook _TtC18IESLiveRevenueImpl35IESLiveSwiftVideoLayerUserEnterView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideLivePopup")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

%hook IESLiveDanmakuVariousView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideLiveDanmaku")) {
        self.hidden = YES;
        return;
    }
    %orig;
}

%end

%hook IESLiveDanmakuSupremeView
- (void)layoutSubviews {
    if (DYYYGetBool(@"DYYYHideLiveDanmaku")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

%hook IESLiveHotMessageView
- (void)layoutSubviews {

    if (DYYYGetBool(@"DYYYHideLiveHotMessage")) {
        self.hidden = YES;
        return;
    }
    %orig;
}
%end

%hook AWEHotListDataController

%new
- (NSNumber *)dyyy_numberValueForLowLikesFilter:(id)rawValue {
    if (!rawValue || rawValue == [NSNull null]) {
        return nil;
    }

    if ([rawValue isKindOfClass:[NSNumber class]]) {
        return (NSNumber *)rawValue;
    }

    if ([rawValue isKindOfClass:[NSString class]]) {
        NSString *trimmed = [(NSString *)rawValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (trimmed.length == 0) {
            return nil;
        }

        NSScanner *integerScanner = [NSScanner scannerWithString:trimmed];
        long long integerValue = 0;
        if ([integerScanner scanLongLong:&integerValue] && integerScanner.isAtEnd) {
            return @(integerValue);
        }

        NSScanner *doubleScanner = [NSScanner scannerWithString:trimmed];
        double doubleValue = 0.0;
        if ([doubleScanner scanDouble:&doubleValue] && doubleScanner.isAtEnd) {
            return @((long long)llround(doubleValue));
        }
    }

    return nil;
}

%new
- (NSNumber *)dyyy_resolvedDiggCountForAweme:(AWEAwemeModel *)aweme {
    if (!aweme) {
        return nil;
    }

    static NSArray<NSString *> *diggKeyPaths = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        diggKeyPaths = @[
            @"statistics.diggCount",
            @"statistics.digg_count",
            @"diggCount",
            @"digg_count",
            @"feedSequenceExtendFeature.digg_count",
            @"feedSequenceExtendFeature.diggCount",
            @"recommendFeedExtendFeature.digg_count",
            @"recommendFeedExtendFeature.diggCount"
        ];
    });

    for (NSString *keyPath in diggKeyPaths) {
        id rawValue = nil;
        @try {
            rawValue = [aweme valueForKeyPath:keyPath];
        } @catch (__unused NSException *exception) {
            rawValue = nil;
        }

        NSNumber *resolved = [self dyyy_numberValueForLowLikesFilter:rawValue];
        if (resolved) {
            return resolved;
        }
    }

    return nil;
}

- (id)transferAwemeListIfNeededWithArray:(id)arg1 isInitFetch:(BOOL)arg2 {
    NSArray *orig = %orig;
    if (![orig isKindOfClass:[NSArray class]] || orig.count == 0) {
        return orig;
    }

    // --- 配置读取 ---
    NSInteger daysThreshold = DYYYGetInteger(@"DYYYFilterTimeLimit");
    BOOL skipLive = DYYYGetBool(@"DYYYSkipLive"); // 读取直播过滤开关
    NSInteger minLikesThreshold = DYYYGetInteger(@"DYYYFilterLowLikes"); // 读取低赞过滤阈值 (例如: 1000)
    BOOL skipPhotoText = DYYYGetBool(@"DYYYSkipPhotoText"); // 图文过滤
    BOOL skipPhoto = DYYYGetBool(@"DYYYSkipPhoto"); // 图集过滤

    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSTimeInterval thresholdInSeconds = MAX(daysThreshold, 0) * 86400.0;

    // 第一阶段：先做稳定字段过滤（直播/时间/类型）
    NSMutableArray *baseFiltered = [NSMutableArray arrayWithCapacity:orig.count];

    for (id obj in orig) {
        if (![obj isKindOfClass:%c(AWEAwemeModel)]) {
            [baseFiltered addObject:obj];
            continue;
        }

        AWEAwemeModel *m = (AWEAwemeModel *)obj;

        // 1. 广告白名单
        if ([m respondsToSelector:@selector(isAds)] && m.isAds) {
            [baseFiltered addObject:obj];
            continue;
        }

        // 2. 直播过滤逻辑 (仅依赖 cellRoom)
        if (skipLive && [m respondsToSelector:@selector(cellRoom)] && m.cellRoom != nil) {
            continue; // 命中直播过滤，跳过
        }

        // 2.1 图文模式过滤逻辑（推荐页）
        if (skipPhotoText &&
            [m respondsToSelector:@selector(isNewTextMode)] &&
            m.isNewTextMode &&
            [m respondsToSelector:@selector(referString)] &&
            [m.referString isEqualToString:@"homepage_hot"]) {
            continue; // 图文模式且来自推荐页，跳过
        }

        // 2.2 图集过滤逻辑（推荐页）
        if (skipPhoto &&
            [m respondsToSelector:@selector(awemeType)] &&
            m.awemeType == 68 &&
            [m respondsToSelector:@selector(referString)] &&
            [m.referString isEqualToString:@"homepage_hot"]) {
            continue; // 图集且来自推荐页，跳过
        }

        // 3. 时间限制过滤
        if (daysThreshold > 0 && [m respondsToSelector:@selector(createTime)]) {
            NSTimeInterval vTs = [m.createTime doubleValue];
            if (vTs > 1e12) {
                vTs /= 1000.0; // 毫秒转秒
            }

            if (vTs > 0 && (now - vTs) > thresholdInSeconds) {
                continue; // 超过设定时限，跳过
            }
        }

        [baseFiltered addObject:obj];
    }

    if (minLikesThreshold <= 0 || baseFiltered.count == 0) {
        return [baseFiltered copy];
    }

    // 第二阶段：低赞过滤（字段缺失时放行，避免误杀）
    NSMutableArray *lowLikesFiltered = [NSMutableArray arrayWithCapacity:baseFiltered.count];
    NSInteger awemeCount = 0;
    NSInteger unresolvedLikesCount = 0;
    NSInteger filteredByLowLikesCount = 0;

    for (id obj in baseFiltered) {
        if (![obj isKindOfClass:%c(AWEAwemeModel)]) {
            [lowLikesFiltered addObject:obj];
            continue;
        }

        awemeCount++;
        AWEAwemeModel *m = (AWEAwemeModel *)obj;
        NSNumber *diggCountValue = [self dyyy_resolvedDiggCountForAweme:m];
        NSInteger diggCount = diggCountValue.integerValue;

        // 新版部分链路点赞字段会短暂缺失/回填为0，这里按未知放行，避免整批误过滤
        if (!diggCountValue || diggCount <= 0) {
            unresolvedLikesCount++;
            [lowLikesFiltered addObject:obj];
            continue;
        }

        if (diggCount < minLikesThreshold) {
            filteredByLowLikesCount++;
            continue;
        }

        [lowLikesFiltered addObject:obj];
    }

    CGFloat unresolvedRatio = awemeCount > 0 ? ((CGFloat)unresolvedLikesCount / (CGFloat)awemeCount) : 0.0f;
    BOOL shouldRollbackLowLikes = (awemeCount >= 3 && lowLikesFiltered.count <= 1 && unresolvedRatio >= 0.5f);
    BOOL shouldPreventEmptyBatch = (awemeCount >= 3 && lowLikesFiltered.count == 0 && filteredByLowLikesCount > 0);

    if (shouldRollbackLowLikes || shouldPreventEmptyBatch) {
        NSLog(@"[DYYY] 低赞过滤回退: total=%ld kept=%ld unresolved=%ld lowLikesFiltered=%ld threshold=%ld",
              (long)awemeCount,
              (long)lowLikesFiltered.count,
              (long)unresolvedLikesCount,
              (long)filteredByLowLikesCount,
              (long)minLikesThreshold);
        return [baseFiltered copy];
    }

    return [lowLikesFiltered copy];
}

%end

%hook AWEAwemeModel

- (id)initWithDictionary:(id)arg1 error:(id *)arg2 {
    id orig = %orig;
    if (orig && [self contentFilter])
        return nil;
    return orig;
}

%new
- (BOOL)contentFilter {
    BOOL noAds = DYYYGetBool(@"DYYYNoAds");
    BOOL skipAllLive = DYYYGetBool(@"DYYYSkipAllLive");
    BOOL skipHotSpot = DYYYGetBool(@"DYYYSkipHotSpot");
    BOOL skipPhoto = DYYYGetBool(@"DYYYSkipPhoto");
    BOOL skipPhotoText = DYYYGetBool(@"DYYYSkipPhotoText");
    BOOL skipMusic = DYYYGetBool(@"DYYYSkipMusic");
    BOOL skipAIInteraction = DYYYGetBool(@"DYYYSkipAIInteraction");
    BOOL filterHDR = DYYYGetBool(@"DYYYFilterFeedHDR");

    BOOL shouldFilterAds = noAds && (self.isAds);
    BOOL shouldFilterHotSpot = skipHotSpot && self.hotSpotLynxCardModel;
    BOOL shouldFilterAllLive = skipAllLive && [self.videoFeedTag isEqualToString:@"直播中"];
    BOOL isRecommendFeed = [self.referString isEqualToString:@"homepage_hot"];
    BOOL shouldskipPhoto = skipPhoto && (self.awemeType == 68) && isRecommendFeed;
    BOOL shouldskipPhotoText = skipPhotoText && self.isNewTextMode && isRecommendFeed;
    BOOL shouldFilterMusic = skipMusic && self.musicCard && isRecommendFeed; // or self.awemeType == 155
    BOOL shouldFilterAIInteraction = skipAIInteraction && (self.awemeType == 162) && isRecommendFeed;
    BOOL shouldFilterHDR = NO;
    BOOL shouldFilterLowLikes = NO;
    BOOL shouldFilterKeywords = NO;
    BOOL shouldFilterProp = NO;
    BOOL shouldFilterTime = NO;
    BOOL shouldFilterUser = NO;

    // 获取用户设置的需要过滤的关键词
    NSString *filterKeywords = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYFilterKeywords"];
    NSArray *keywordsList = nil;

    if (filterKeywords.length > 0) {
        keywordsList = [filterKeywords componentsSeparatedByString:@","];
    }

    // 过滤包含指定拍同款的视频
    NSString *filterProp = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYFilterProp"];
    NSArray *propKeywordsList = nil;

    if (filterProp.length > 0) {
        propKeywordsList = [filterProp componentsSeparatedByString:@","];
    }

    // 获取需要过滤的用户列表
    NSString *filterUsers = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYFilterUsers"];

    // 检查是否需要过滤特定用户
    if (isRecommendFeed && filterUsers.length > 0 && self.author) {
        NSArray *usersList = [filterUsers componentsSeparatedByString:@","];
        NSString *currentShortID = self.author.shortID;
        NSString *currentNickname = self.author.nickname;

        if (currentShortID.length > 0) {
            for (NSString *userInfo in usersList) {
                // 解析"昵称-id"格式
                NSArray *components = [userInfo componentsSeparatedByString:@"-"];
                if (components.count >= 2) {
                    NSString *userId = [components lastObject];
                    NSString *userNickname = [[components subarrayWithRange:NSMakeRange(0, components.count - 1)] componentsJoinedByString:@"-"];

                    if ([userId isEqualToString:currentShortID]) {
                        shouldFilterUser = YES;
                        break;
                    }
                }
            }
        }
    }

    // 仅在推荐页过滤关键词和道具
    if (isRecommendFeed) {
        // 过滤包含特定关键词的视频
        if (keywordsList.count > 0) {
            // 检查视频标题
            if (self.descriptionString.length > 0) {
                for (NSString *keyword in keywordsList) {
                    NSString *trimmedKeyword = [keyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                    if (trimmedKeyword.length > 0 && [self.descriptionString containsString:trimmedKeyword]) {
                        shouldFilterKeywords = YES;
                        break;
                    }
                }
            }
        }

        // 过滤包含特定道具的视频
        if (propKeywordsList.count > 0 && self.propGuideV2) {
            NSString *propName = self.propGuideV2.propName;
            if (propName.length > 0) {
                for (NSString *propKeyword in propKeywordsList) {
                    NSString *trimmedKeyword = [propKeyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                    if (trimmedKeyword.length > 0 && [propName containsString:trimmedKeyword]) {
                        shouldFilterProp = YES;
                        break;
                    }
                }
            }
        }
    }


    // 检查是否为HDR视频
    if (filterHDR && self.video && self.video.bitrateModels) {
        for (id bitrateModel in self.video.bitrateModels) {
            NSNumber *hdrType = [bitrateModel valueForKey:@"hdrType"];
            NSNumber *hdrBit = [bitrateModel valueForKey:@"hdrBit"];

            // 如果hdrType=1且hdrBit=10，则视为HDR视频
            if (hdrType && [hdrType integerValue] == 1 && hdrBit && [hdrBit integerValue] == 10) {
                shouldFilterHDR = YES;
                break;
            }
        }
    }
    return shouldFilterAds || shouldFilterAllLive || shouldFilterHotSpot || shouldFilterHDR || shouldFilterKeywords || shouldFilterProp ||
           shouldFilterTime || shouldFilterUser;
}

- (AWEECommerceLabel *)ecommerceBelowLabel {
    if (DYYYGetBool(@"DYYYHideHisShop")) {
        return nil;
    }
    return %orig;
}

- (void)setEcommerceBelowLabel:(id)label {
	if (DYYYGetBool(@"DYYYHideHisShop")) {
		%orig(nil);
		return;
	}
	%orig;
}

- (void)setDescriptionString:(NSString *)desc {
    NSString *labelStyle = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYLabelStyle"];
    BOOL hideLabel = [labelStyle isEqualToString:@"文案标签隐藏"];
    if (hideLabel) {
        // 过滤掉所有以 # 开头的标签
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"#\\S+" options:0 error:nil];
        NSString *filtered = [regex stringByReplacingMatchesInString:desc options:0 range:NSMakeRange(0, desc.length) withTemplate:@""];
        // 去除首尾空白字符
        filtered = [filtered stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        // 为空则赋nil，避免显示空行
        desc = filtered.length > 0 ? filtered : nil;
    }
    %orig(desc);
}

- (void)setTextExtras:(NSArray *)extras {
    NSString *labelStyle = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYLabelStyle"];
    BOOL disableLabelSearch = [labelStyle isEqualToString:@"文案标签禁止跳转搜索"] || [labelStyle isEqualToString:@"文案标签隐藏"];
    if (disableLabelSearch && [extras isKindOfClass:[NSArray class]]) {
        NSMutableArray *filtered = [NSMutableArray array];
        for (AWEAwemeTextExtraModel *model in extras) {
            if (model.userID.length > 0) {
                [filtered addObject:model];
            }
        }
        extras = [filtered copy];
    }
    %orig(extras);
}

// 固定设置为 1，启用自定义背景色
- (NSUInteger)awe_playerBackgroundViewShowType {
    if ([[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYVideoBGColor"]) {
        return 1;
    }
    return %orig;
}

- (UIColor *)awe_smartBackgroundColor {
    NSString *colorHex = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYVideoBGColor"];
    if (colorHex && colorHex.length > 0) {
        CGFloat screenWidth = [UIScreen mainScreen].bounds.size.width;
        UIColor *customColor = [DYYYUtils colorFromSchemeHexString:colorHex targetWidth:screenWidth];
        if (customColor)
            return customColor;
    }
    return %orig;
}

//屏蔽章节要点数据
- (NSArray *)chapterList {
	BOOL hideChapterList = DYYYGetBool(@"DYYYHideChapterProgress");
	if (hideChapterList) {
		return @[]; // 返回空数组
	}
	return %orig;
}

// 屏蔽共创数据
- (id)acceptedCoCreators {
	BOOL DYYYHideGongChuang = DYYYGetBool(@"DYYYHideGongChuang");
	if (DYYYHideGongChuang) {
		return @[]; // 永远为空
	}
	return %orig;
}

- (id)unAcceptedCoCreators {
	BOOL DYYYHideGongChuang = DYYYGetBool(@"DYYYHideGongChuang");
	if (DYYYHideGongChuang) {
		return @[];
	}
	return %orig;
}

- (NSInteger)acceptedCoCreatorsNums {
	BOOL DYYYHideGongChuang = DYYYGetBool(@"DYYYHideGongChuang");
	if (DYYYHideGongChuang) {
		return 0;
	}
	return %orig;
}

- (id)awe_coCreatorPoster {
	BOOL DYYYHideGongChuang = DYYYGetBool(@"DYYYHideGongChuang");
	if (DYYYHideGongChuang) {
		return nil;
	}
	return %orig;
}

- (id)awe_coCreatorFromAuthor {
	BOOL DYYYHideGongChuang = DYYYGetBool(@"DYYYHideGongChuang");
	if (DYYYHideGongChuang) {
		return nil;
	}
	return %orig;
}

- (id)awe_userModelWithCoCreator:(id)creator {
	BOOL DYYYHideGongChuang = DYYYGetBool(@"DYYYHideGongChuang");
	if (DYYYHideGongChuang) {
		return nil;
	}
	return %orig;
}


// 屏蔽相关视频推荐
- (id)relatedVideoExtra {
	BOOL DYYYHideBottomRelated = DYYYGetBool(@"DYYYHideBottomRelated");
	if (DYYYHideBottomRelated) {
		return nil;
	}
	return %orig;
}

- (id)relatedVideo {
	BOOL DYYYHideBottomRelated = DYYYGetBool(@"DYYYHideBottomRelated");
	if (DYYYHideBottomRelated) {
		return nil;
	}
	return %orig;
}

- (id)playletRelatedVideoInfoModel {
	BOOL DYYYHideBottomRelated = DYYYGetBool(@"DYYYHideBottomRelated");
	if (DYYYHideBottomRelated) {
		return nil;
	}
	return %orig;
}

// 屏蔽评论搜索锚点
- (id)commonSearchAnchor {
	BOOL DYYYHideCommentLongPressSearch = DYYYGetBool(@"DYYYHideCommentLongPressSearch");
	if (DYYYHideCommentLongPressSearch) {
		return nil;
	}
	return %orig;
}

- (void)setCommonSearchAnchor:(id)arg {
	BOOL DYYYHideCommentLongPressSearch = DYYYGetBool(@"DYYYHideCommentLongPressSearch");
	if (DYYYHideCommentLongPressSearch) {
		%orig(nil);
		return;
	}
	%orig;
}

// 屏蔽汽水音乐锚点
- (id)relatedMusicAnchor {
	BOOL DYYYHideQuqishuiting = DYYYGetBool(@"DYYYHideQuqishuiting");
	if (DYYYHideQuqishuiting) {
		return nil;
	}
	return %orig;
}

- (void)setRelatedMusicAnchor:(id)anchor {
	BOOL DYYYHideQuqishuiting = DYYYGetBool(@"DYYYHideQuqishuiting");
	if (DYYYHideQuqishuiting) {
		%orig(nil);
		return;
	}
	%orig;
}

// 屏蔽底栏热点
- (id)hotSpotRawData {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		return nil;
	}
	return %orig;
}

- (void)setHotSpotRawData:(id)data {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		%orig(nil);
		return;
	}
	%orig;
}

- (id)hotSpotListModel {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		return nil;
	}
	return %orig;
}

- (void)setHotSpotListModel:(id)model {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		%orig(nil);
		return;
	}
	%orig;
}

- (NSString *)templateBarsString {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		return @"";
	}
	return %orig;
}

- (void)setTemplateBarsString:(NSString *)string {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		%orig(@"");
		return;
	}
	%orig;
}

// 屏蔽底部合集（只对推荐页生效）
- (id)mixInfo {
	BOOL DYYYHideTemplateVideo = DYYYGetBool(@"DYYYHideTemplateVideo");
	if (DYYYHideTemplateVideo && [self.referString isEqualToString:@"homepage_hot"]) {
		return nil;
	}
	return %orig;
}

// 屏蔽短剧信息（复用屏蔽合集开关，只对推荐页生效）
- (id)playletInfoModel {
	BOOL DYYYHideTemplatePlaylet = DYYYGetBool(@"DYYYHideTemplatePlaylet");
	if (DYYYHideTemplatePlaylet && [self.referString isEqualToString:@"homepage_hot"]) {
		return nil;
	}
	return %orig;
}

// 屏蔽锚点信息
- (id)anchorInfo {
	BOOL DYYYHideFeedAnchorContainer = DYYYGetBool(@"DYYYHideFeedAnchorContainer");
	if (DYYYHideFeedAnchorContainer) {
		return nil;
	}
	return %orig;
}

- (void)setAnchorInfo:(id)info {
	BOOL DYYYHideFeedAnchorContainer = DYYYGetBool(@"DYYYHideFeedAnchorContainer");
	if (DYYYHideFeedAnchorContainer) {
		%orig(nil);
		return;
	}
	%orig;
}

- (id)localLifeAnchorInfo {
	BOOL DYYYHideFeedAnchorContainer = DYYYGetBool(@"DYYYHideFeedAnchorContainer");
	if (DYYYHideFeedAnchorContainer) {
		return nil;
	}
	return %orig;
}

- (void)setLocalLifeAnchorInfo:(id)info {
	BOOL DYYYHideFeedAnchorContainer = DYYYGetBool(@"DYYYHideFeedAnchorContainer");
	if (DYYYHideFeedAnchorContainer) {
		%orig(nil);
		return;
	}
	%orig;
}

- (id)nearbyFeedDualAnchorInfo {
	BOOL DYYYHideFeedAnchorContainer = DYYYGetBool(@"DYYYHideFeedAnchorContainer");
	if (DYYYHideFeedAnchorContainer) {
		return nil;
	}
	return %orig;
}

- (void)setNearbyFeedDualAnchorInfo:(id)info {
	BOOL DYYYHideFeedAnchorContainer = DYYYGetBool(@"DYYYHideFeedAnchorContainer");
	if (DYYYHideFeedAnchorContainer) {
		%orig(nil);
		return;
	}
	%orig;
}

- (id)minorAnchorInfo {
	BOOL DYYYHideFeedAnchorContainer = DYYYGetBool(@"DYYYHideFeedAnchorContainer");
	if (DYYYHideFeedAnchorContainer) {
		return nil;
	}
	return %orig;
}

- (void)setMinorAnchorInfo:(id)info {
	BOOL DYYYHideFeedAnchorContainer = DYYYGetBool(@"DYYYHideFeedAnchorContainer");
	if (DYYYHideFeedAnchorContainer) {
		%orig(nil);
		return;
	}
	%orig;
}

// 屏蔽通用锚点（合并到锚点信息）
- (id)commonAnchor {
	BOOL DYYYHideFeedAnchorContainer = DYYYGetBool(@"DYYYHideFeedAnchorContainer");
	if (DYYYHideFeedAnchorContainer) { 
		return nil;
	}
	return %orig;
}

- (void)setCommonAnchor:(id)anchor {
	BOOL DYYYHideFeedAnchorContainer = DYYYGetBool(@"DYYYHideFeedAnchorContainer");
	if (DYYYHideFeedAnchorContainer) {
		%orig(nil);
		return;
	}
	%orig;
}

// 屏蔽作者声明及风险提示
- (id)riskInfoModel {
	BOOL DYYYHideAntiAddictedNotice = DYYYGetBool(@"DYYYHideAntiAddictedNotice");
	if (DYYYHideAntiAddictedNotice) {
		return nil;
	}
	return %orig;
}

- (void)setRiskInfoModel:(id)model {
	BOOL DYYYHideAntiAddictedNotice = DYYYGetBool(@"DYYYHideAntiAddictedNotice");
	if (DYYYHideAntiAddictedNotice) {
		%orig(nil);
		return;
	}
	%orig;
}

%end



//以下部分为新增
// 屏蔽头像直播
%hook AWEUserModel

- (NSNumber *)roomID {
	BOOL DYYYHideAvatarLive = DYYYGetBool(@"DYYYHideAvatarLive");
	if (DYYYHideAvatarLive) {
		return @(0);
	}
	return %orig;
}

%end


// 屏蔽头像光圈
%hook AWEUserModel

- (id)storyRing {
	BOOL DYYYHideAvatarRing = DYYYGetBool(@"DYYYHideAvatarRing");
	if (DYYYHideAvatarRing) {
		return nil;
	}
	return %orig;
}

- (void)setStoryRing:(id)ring {
	BOOL DYYYHideAvatarRing = DYYYGetBool(@"DYYYHideAvatarRing");
	if (DYYYHideAvatarRing) {
		%orig(nil);
		return;
	}
	%orig;
}

%end

%hook AWECodeGenStoryRingInfoModel

- (NSArray *)storyRingsModelArray {
	BOOL DYYYHideAvatarRing = DYYYGetBool(@"DYYYHideAvatarRing");
	if (DYYYHideAvatarRing) {
		return @[];
	}
	return %orig;
}

- (void)setStoryRingsModelArray:(NSArray *)array {
	BOOL DYYYHideAvatarRing = DYYYGetBool(@"DYYYHideAvatarRing");
	if (DYYYHideAvatarRing) {
		%orig(@[]);
		return;
	}
	%orig;
}

%end

// 屏蔽挑战贴纸
%hook AWEInteractionHashtagStickerModel

- (id)hashtagInfo {
	BOOL DYYYHideChallengeStickers = DYYYGetBool(@"DYYYHideChallengeStickers");
	if (DYYYHideChallengeStickers) {
		return nil;
	}
	return %orig;
}

- (void)setHashtagInfo:(id)info {
	BOOL DYYYHideChallengeStickers = DYYYGetBool(@"DYYYHideChallengeStickers");
	if (DYYYHideChallengeStickers) {
		%orig(nil);
		return;
	}
	%orig;
}

- (id)hashtagId {
	BOOL DYYYHideChallengeStickers = DYYYGetBool(@"DYYYHideChallengeStickers");
	if (DYYYHideChallengeStickers) {
		return nil;
	}
	return %orig;
}

- (id)hashtagName {
	BOOL DYYYHideChallengeStickers = DYYYGetBool(@"DYYYHideChallengeStickers");
	if (DYYYHideChallengeStickers) {
		return nil;
	}
	return %orig;
}

%end

// 屏蔽互动贴纸
%hook AWEInteractionEditTagStickerModel

- (id)editTagInfo {
	if (DYYYGetBool(@"DYYYHideEditTag")) {
		return nil;
	}
	return %orig;
}

- (void)setEditTagInfo:(id)info {
	if (DYYYGetBool(@"DYYYHideEditTag")) {
		%orig(nil);
		return;
	}
	%orig;
}

%end


// 隐藏下面底部热点框
%hook AWEHotSpotListModel

- (BOOL)disableDisplay {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		return YES;
	}
	return %orig;
}

- (BOOL)disableDisplayInner {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		return YES;
	}
	return %orig;
}

- (NSString *)hotSpotTipTitleHeader {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		return @"";
	}
	return %orig;
}

- (NSString *)hotSpotTipTitle {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		return @"";
	}
	return %orig;
}

- (NSString *)hotSpotTipTitleFooter {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		return @"";
	}
	return %orig;
}

- (NSString *)hotInfoWord {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		return @"";
	}
	return %orig;
}

- (NSString *)i18NTipTitle {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		return @"";
	}
	return %orig;
}

- (NSString *)tipSchema {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		return nil;
	}
	return %orig;
}

- (NSDictionary *)extraDictionary {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		return @{};
	}
	return %orig;
}

- (NSDictionary *)relativityExtra {
	BOOL DYYYHideHotspot = DYYYGetBool(@"DYYYHideHotspot");
	if (DYYYHideHotspot) {
		return @{};
	}
	return %orig;
}

%end

// 屏蔽精选标签
%hook AWETemplateStaticLabelInfoModel

- (NSArray *)containers {
	if (DYYYGetBool(@"DYYYHideTemplateLabel")) {
		return @[];
	}
	return %orig;
}

- (void)setContainers:(NSArray *)containers {
	if (DYYYGetBool(@"DYYYHideTemplateLabel")) {
		%orig(@[]);
		return;
	}
	%orig;
}

%end

// 隐藏好友推荐
%hook AFDFriendRecommendTagView

- (void)layoutSubviews {
	if (DYYYGetBool(@"DYYYHideFriendRecommend")) {
		self.hidden = YES;
		return;
	}
	%orig;
}

%end

// 屏蔽汽水音乐锚点 - hook AWERelatedMusicAnchorModel
%hook AWERelatedMusicAnchorModel

- (instancetype)init {
	BOOL DYYYHideQuqishuiting = DYYYGetBool(@"DYYYHideQuqishuiting");
	if (DYYYHideQuqishuiting) {
		return nil;
	}
	return %orig;
}

- (instancetype)initWithDictionary:(id)dict error:(NSError **)error {
	BOOL DYYYHideQuqishuiting = DYYYGetBool(@"DYYYHideQuqishuiting");
	if (DYYYHideQuqishuiting) {
		return nil;
	}
	return %orig;
}

%end

// 屏蔽汽水音乐 - 清空 commentTopBarInfo
%hook AWEMusicExtraModel

- (id)commentTopBarInfo {
	BOOL DYYYHideQuqishuiting = DYYYGetBool(@"DYYYHideQuqishuiting");
	if (DYYYHideQuqishuiting) {
		return nil;
	}
	return %orig;
}

- (void)setCommentTopBarInfo:(id)info {
	BOOL DYYYHideQuqishuiting = DYYYGetBool(@"DYYYHideQuqishuiting");
	if (DYYYHideQuqishuiting) {
		%orig(nil);
		return;
	}
	%orig;
}

%end


// 拦截开屏广告 - hook TTAdSplashModel，直接返回 nil
%hook TTAdSplashModel

+ (id)alloc {
	if (DYYYGetBool(@"DYYYNoAds")) {
		return nil;  // 直接返回 nil，阻止对象创建
	}
	return %orig;
}

%end

%hook AWEOriginalAdModel
- (instancetype)init {
	BOOL noAds = DYYYGetBool(@"DYYYNoAds");
	if (noAds) {
		return nil;  // 阻止创建，直接返回 nil
	}
	return %orig;
}

- (instancetype)initWithDictionary:(id)dict error:(NSError **)error {
	BOOL noAds = DYYYGetBool(@"DYYYNoAds");
	if (noAds) {
		return nil;  // 阻止创建，直接返回 nil
	}
	return %orig;
}
%end

// 屏蔽 AWEGeneralSearchModel 中的广告卡（强判定）
%hook AWEGeneralSearchModel
- (instancetype)initWithDictionary:(id)dict error:(NSError **)error {
	id orig = %orig;
	
	BOOL noAds = DYYYGetBool(@"DYYYNoAds");
	if (!noAds || !orig) {
		return orig;
	}
	
	// 强判定：检查是否为广告卡（41.7.0 移除 is_ad 键，改为安全 KVC + AWEDynamicPatchModel 新字段检测）
	BOOL isAdCard = NO;
	@try {
		id patchModel = [orig valueForKey:@"commonDynamicPatchModel"];
		if (patchModel) {
			if ([patchModel respondsToSelector:@selector(adData)] && [patchModel adData]) {
				isAdCard = YES;
			} else if ([patchModel respondsToSelector:@selector(adStyleType)] && [patchModel adStyleType] > 0) {
				isAdCard = YES;
			} else if ([patchModel respondsToSelector:@selector(fullScreenAdEgg)] && [patchModel fullScreenAdEgg]) {
				isAdCard = YES;
			} else if ([patchModel respondsToSelector:NSSelectorFromString(@"is_ad")] && [[patchModel valueForKey:@"is_ad"] integerValue] == 1) {
				isAdCard = YES;
			}
		}
	} @catch (__unused NSException *exception) {
		isAdCard = NO;
	}
	if (isAdCard) {
		return nil;
	}
	
	return orig;
}
%end

// 去除启动视频广告
%hook AWEAwesomeSplashFeedCellOldAccessoryView

// 在方法入口处添加控制逻辑
- (id)ddExtraView {
	if (DYYYGetBool(@"DYYYNoAds")) {
		return NULL; // 返回空视图
	}

	// 正常模式调用原始方法
	return %orig;
}

%end

// 屏蔽青少年模式弹窗
%hook AWETeenModeAlertView
- (BOOL)show {
	if (DYYYGetBool(@"DYYYHideTeenMode")) {
		return NO;
	}
	return %orig;
}
%end

// 屏蔽青少年模式弹窗
%hook AWETeenModeSimpleAlertView
- (BOOL)show {
	if (DYYYGetBool(@"DYYYHideTeenMode")) {
		return NO;
	}
	return %orig;
}
%end













%hook AWEFeedCommentConfigModel
- (void)setCommentInputConfigText:(NSString *)text {
    NSString *customText = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYCommentContent"];
    if (customText && customText.length > 0) {
        text = customText;
    }
    %orig(text);
}
%end

%hook AWEAwemeStatusModel
- (void)setListenVideoStatus:(NSInteger)status {
    if (status == 1 && DYYYGetBool(@"DYYYEnableBackgroundListen")) {
        status = 2;
    }
    %orig(status);
}
%end

%hook MTKView

- (void)layoutSubviews {
    %orig;
    UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:self];
    Class playVCClass = NSClassFromString(@"AWEPlayVideoViewController");
    if (vc && playVCClass && [vc isKindOfClass:playVCClass]) {
        NSString *colorHex = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYVideoBGColor"];
        if (colorHex && colorHex.length > 0) {
            CGFloat screenWidth = [UIScreen mainScreen].bounds.size.width;
            UIColor *customColor = [DYYYUtils colorFromSchemeHexString:colorHex targetWidth:screenWidth];
            if (customColor)
                self.backgroundColor = customColor;
        }
    }
}

%end

%hook AWEPlayInteractionUserAvatarView
- (void)layoutSubviews {
    %orig;

    if ([self respondsToSelector:@selector(userAvatarView)] && self.userAvatarView) {
        UIView *avatarView = self.userAvatarView;
        if ([avatarView respondsToSelector:@selector(avatarButton)]) {
            UIView *btn = [avatarView performSelector:@selector(avatarButton)];
            if ([btn isKindOfClass:[UIView class]]) {
                DYYYSetAvatarOnlyHidden(btn, DYYYGetBool(@"DYYYHideAvatarButton"));
            }
        }
    }

    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideFollowPromptView"]) {
        return;
    }

    static char kDYAvatarCacheKey;
    NSArray *viewCache = objc_getAssociatedObject(self, &kDYAvatarCacheKey);
    if (!viewCache) {
        NSMutableArray *tmp = [NSMutableArray array];
        for (UIView *subview in self.subviews) {
            if ([subview isMemberOfClass:[UIView class]]) {
                [tmp addObject:subview];
            }
        }
        viewCache = [tmp copy];
        objc_setAssociatedObject(self, &kDYAvatarCacheKey, viewCache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    for (UIView *container in viewCache) {
        for (UIView *child in container.subviews) {
            child.alpha = 0.0;
        }
    }
}
%end

%hook AWEPlayInteractionViewController

- (void)onPlayer:(id)arg0 didDoubleClick:(id)arg1 {
    BOOL isPopupEnabled = DYYYGetBool(@"DYYYEnableDoubleTapMenu");
    BOOL isDirectCommentEnabled = DYYYGetBool(@"DYYYEnableDoubleOpenComment");

    // 直接打开评论区的情况
    if (isDirectCommentEnabled) {
        [self performCommentAction];
        return;
    }

    if (isPopupEnabled) {
        AWEAwemeModel *awemeModel = nil;

        awemeModel = [self performSelector:@selector(awemeModel)];
        [DYYYManager setAlbumDescriptionContextWithAwemeModel:awemeModel];

        AWEVideoModel *videoModel = awemeModel.video;
        AWEMusicModel *musicModel = awemeModel.music;
        NSURL *audioURL = nil;
        if (musicModel && musicModel.playURL && musicModel.playURL.originURLList.count > 0) {
            audioURL = [NSURL URLWithString:musicModel.playURL.originURLList.firstObject];
        }

        // 确定内容类型（视频或图片，兼容 41.7.0 含 albumImages 的图文作品）
        BOOL isImageContent = (awemeModel.awemeType == 68 || awemeModel.albumImages.count > 0);
        // 判断是否为新版实况照片
        BOOL isNewLivePhoto = (awemeModel.video && awemeModel.animatedImageVideoInfo != nil);
        NSString *downloadTitle;

        if (isImageContent) {
            AWEImageAlbumImageModel *currentImageModel = nil;
            if (awemeModel.currentImageIndex > 0 && awemeModel.currentImageIndex <= awemeModel.albumImages.count) {
                currentImageModel = awemeModel.albumImages[awemeModel.currentImageIndex - 1];
            } else {
                currentImageModel = awemeModel.albumImages.firstObject;
            }

            if (awemeModel.albumImages.count > 1) {
                downloadTitle = (currentImageModel.clipVideo != nil || awemeModel.isLivePhoto) ? @"保存当前实况" : @"保存当前图片";
            } else {
                downloadTitle = (currentImageModel.clipVideo != nil || awemeModel.isLivePhoto) ? @"保存实况" : @"保存图片";
            }
        } else if (isNewLivePhoto) {
            downloadTitle = @"保存实况";
        } else {
            downloadTitle = @"保存视频";
        }

        AWEUserActionSheetView *actionSheet = [[NSClassFromString(@"AWEUserActionSheetView") alloc] init];
        NSMutableArray *actions = [NSMutableArray array];

        // 添加下载选项
        if (DYYYGetBool(@"DYYYDoubleTapDownload") || ![[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYDoubleTapDownload"]) {

            AWEUserSheetAction *downloadAction = [NSClassFromString(@"AWEUserSheetAction")
                actionWithTitle:downloadTitle
                        imgName:nil
                        handler:^{
                          if (isImageContent) {
                              // 图片内容
                              AWEImageAlbumImageModel *currentImageModel = nil;
                              if (awemeModel.currentImageIndex > 0 && awemeModel.currentImageIndex <= awemeModel.albumImages.count) {
                                  currentImageModel = awemeModel.albumImages[awemeModel.currentImageIndex - 1];
                              } else {
                                  currentImageModel = awemeModel.albumImages.firstObject;
                              }

                              // 查找非.image后缀的URL
                              NSURL *downloadURL = nil;
                              for (NSString *urlString in currentImageModel.urlList) {
                                  NSURL *url = [NSURL URLWithString:urlString];
                                  NSString *pathExtension = [url.path.lowercaseString pathExtension];
                                  if (![pathExtension isEqualToString:@"image"]) {
                                      downloadURL = url;
                                      break;
                                  }
                              }

                              if (currentImageModel.clipVideo != nil) {
                                  NSURL *videoURL = [currentImageModel.clipVideo.playURL getDYYYSrcURLDownload];
                                  [DYYYManager downloadLivePhoto:downloadURL
                                                        videoURL:videoURL
                                                      completion:^{
                                                      }];
                              } else if (currentImageModel && currentImageModel.urlList.count > 0) {
                                  if (downloadURL) {
                                      [DYYYManager downloadMedia:downloadURL
                                                       mediaType:MediaTypeImage
                                                           audio:nil
                                                      completion:^(BOOL success) {
                                                        if (success) {
                                                        } else {
                                                            [DYYYUtils showToast:@"图片保存已取消"];
                                                        }
                                                      }];
                                  } else {
                                      [DYYYUtils showToast:@"没有找到合适格式的图片"];
                                  }
                              }
                          } else if (isNewLivePhoto) {
                              // 新版实况照片
                              // 使用封面URL作为图片URL
                              NSURL *imageURL = nil;
                              if (videoModel.coverURL && videoModel.coverURL.originURLList.count > 0) {
                                  imageURL = [NSURL URLWithString:videoModel.coverURL.originURLList.firstObject];
                              }

                              // 视频URL从视频模型获取
                              NSURL *videoURL = nil;
                              if (videoModel && videoModel.playURL && videoModel.playURL.originURLList.count > 0) {
                                  videoURL = [NSURL URLWithString:videoModel.playURL.originURLList.firstObject];
                              } else if (videoModel && videoModel.h264URL && videoModel.h264URL.originURLList.count > 0) {
                                  videoURL = [NSURL URLWithString:videoModel.h264URL.originURLList.firstObject];
                              }

                              // 下载实况照片
                              if (imageURL && videoURL) {
                                  [DYYYManager downloadLivePhoto:imageURL
                                                        videoURL:videoURL
                                                      completion:^{
                                                      }];
                              }
                          } else {
                              if (videoModel.h264URL && videoModel.h264URL.originURLList.count > 0) {
                                  NSURL *url = [NSURL URLWithString:videoModel.h264URL.originURLList.firstObject];
                                  [DYYYManager downloadMedia:url
                                                   mediaType:MediaTypeVideo
                                                       audio:audioURL
                                                  completion:^(BOOL success){
                                                  }];
                              }
                          }
                        }];
            [actions addObject:downloadAction];

            // 如果是图集，添加下载所有图片选项
            if (isImageContent && awemeModel.albumImages.count > 1) {
                // 检查是否有实况照片
                BOOL hasLivePhoto = NO;
                for (AWEImageAlbumImageModel *imageModel in awemeModel.albumImages) {
                    if (imageModel.clipVideo != nil) {
                        hasLivePhoto = YES;
                        break;
                    }
                }

                NSString *actionTitle = hasLivePhoto ? @"保存所有实况" : @"保存所有图片";

                AWEUserSheetAction *downloadAllAction = [NSClassFromString(@"AWEUserSheetAction")
                    actionWithTitle:actionTitle
                            imgName:nil
                            handler:^{
                              NSMutableArray *imageURLs = [NSMutableArray array];
                              NSMutableArray *livePhotos = [NSMutableArray array];

                              for (AWEImageAlbumImageModel *imageModel in awemeModel.albumImages) {
                                  if (imageModel.urlList.count > 0) {
                                      // 查找非.image后缀的URL
                                      NSURL *downloadURL = nil;
                                      for (NSString *urlString in imageModel.urlList) {
                                          NSURL *url = [NSURL URLWithString:urlString];
                                          NSString *pathExtension = [url.path.lowercaseString pathExtension];
                                          if (![pathExtension isEqualToString:@"image"]) {
                                              downloadURL = url;
                                              break;
                                          }
                                      }

                                      if (!downloadURL && imageModel.urlList.count > 0) {
                                          downloadURL = [NSURL URLWithString:imageModel.urlList.firstObject];
                                      }

                                      // 检查是否是实况照片
                                      if (imageModel.clipVideo != nil) {
                                          NSURL *videoURL = [imageModel.clipVideo.playURL getDYYYSrcURLDownload];
                                          [livePhotos addObject:@{@"imageURL" : downloadURL.absoluteString, @"videoURL" : videoURL.absoluteString}];
                                      } else {
                                          [imageURLs addObject:downloadURL.absoluteString];
                                      }
                                  }
                              }

                              // 分别处理普通图片和实况照片
                              if (livePhotos.count > 0) {
                                  [DYYYManager downloadAllLivePhotos:livePhotos];
                              }

                              if (imageURLs.count > 0) {
                                  [DYYYManager downloadAllImages:imageURLs];
                              }

                              if (livePhotos.count == 0 && imageURLs.count == 0) {
                                  [DYYYUtils showToast:@"没有找到合适格式的图片"];
                              }
                            }];
                [actions addObject:downloadAllAction];
            }
        }

        // 添加下载音频选项
        if (DYYYGetBool(@"DYYYDoubleTapDownloadAudio") || ![[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYDoubleTapDownloadAudio"]) {

            AWEUserSheetAction *downloadAudioAction = [NSClassFromString(@"AWEUserSheetAction") actionWithTitle:@"保存音频"
                                                                                                        imgName:nil
                                                                                                        handler:^{
                                                                                                          if (musicModel && musicModel.playURL && musicModel.playURL.originURLList.count > 0) {
                                                                                                              NSURL *url = [NSURL URLWithString:musicModel.playURL.originURLList.firstObject];
                                                                                                              [DYYYManager downloadMedia:url mediaType:MediaTypeAudio audio:nil completion:nil];
                                                                                                          }
                                                                                                        }];
            [actions addObject:downloadAudioAction];
        }

        // 添加接口保存选项
        if (DYYYGetBool(@"DYYYDoubleInterfaceDownload")) {
            NSString *apiKey = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYInterfaceDownload"];
            if (apiKey.length > 0) {
                AWEUserSheetAction *apiDownloadAction = [NSClassFromString(@"AWEUserSheetAction") actionWithTitle:@"接口保存"
                                                                                                          imgName:nil
                                                                                                          handler:^{
                                                                                                            NSString *shareLink = [awemeModel valueForKey:@"shareURL"];
                                                                                                            if (shareLink.length == 0) {
                                                                                                                [DYYYUtils showToast:@"无法获取分享链接"];
                                                                                                                return;
                                                                                                            }

                                                                                                            // 使用封装的方法进行解析下载
                                                                                                            [DYYYManager parseAndDownloadVideoWithShareLink:shareLink apiKey:apiKey];
                                                                                                          }];
                [actions addObject:apiDownloadAction];
            }
        }

        // 添加制作视频功能
        if (DYYYGetBool(@"DYYYDoubleCreateVideo") || ![[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYDoubleCreateVideo"]) {
            if (isImageContent) {
                AWEUserSheetAction *createVideoAction = [NSClassFromString(@"AWEUserSheetAction")
                    actionWithTitle:@"制作视频"
                            imgName:nil
                            handler:^{
                              // 收集普通图片URL
                              NSMutableArray *imageURLs = [NSMutableArray array];
                              // 收集实况照片信息（图片URL+视频URL）
                              NSMutableArray *livePhotos = [NSMutableArray array];

                              // 获取背景音乐URL
                              NSString *bgmURL = nil;
                              if (musicModel && musicModel.playURL && musicModel.playURL.originURLList.count > 0) {
                                  bgmURL = musicModel.playURL.originURLList.firstObject;
                              }

                              // 处理所有图片和实况
                              for (AWEImageAlbumImageModel *imageModel in awemeModel.albumImages) {
                                  if (imageModel.urlList.count > 0) {
                                      // 查找非.image后缀的URL
                                      NSString *bestURL = nil;
                                      for (NSString *urlString in imageModel.urlList) {
                                          NSURL *url = [NSURL URLWithString:urlString];
                                          NSString *pathExtension = [url.path.lowercaseString pathExtension];
                                          if (![pathExtension isEqualToString:@"image"]) {
                                              bestURL = urlString;
                                              break;
                                          }
                                      }

                                      if (!bestURL && imageModel.urlList.count > 0) {
                                          bestURL = imageModel.urlList.firstObject;
                                      }

                                      // 如果是实况照片，需要收集图片和视频URL
                                      if (imageModel.clipVideo != nil) {
                                          NSURL *videoURL = [imageModel.clipVideo.playURL getDYYYSrcURLDownload];
                                          if (videoURL) {
                                              [livePhotos addObject:@{@"imageURL" : bestURL, @"videoURL" : videoURL.absoluteString}];
                                          }
                                      } else {
                                          // 普通图片
                                          [imageURLs addObject:bestURL];
                                      }
                                  }
                              }

                              // 调用视频创建API
                              [DYYYManager createVideoFromMedia:imageURLs
                                  livePhotos:livePhotos
                                  bgmURL:bgmURL
                                  progress:^(NSInteger current, NSInteger total, NSString *status) {
                                  }
                                  completion:^(BOOL success, NSString *message) {
                                    if (success) {
                                    } else {
                                        [DYYYUtils showToast:[NSString stringWithFormat:@"视频制作失败: %@", message]];
                                    }
                                  }];
                            }];
                [actions addObject:createVideoAction];
            }
        }

        // 添加复制文案选项
        if (DYYYGetBool(@"DYYYDoubleTapCopyDesc") || ![[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYDoubleTapCopyDesc"]) {

            AWEUserSheetAction *copyTextAction = [NSClassFromString(@"AWEUserSheetAction") actionWithTitle:@"复制文案"
                                                                                                   imgName:nil
                                                                                                   handler:^{
                                                                                                     NSString *descText = [awemeModel valueForKey:@"descriptionString"];
                                                                                                     [[UIPasteboard generalPasteboard] setString:descText];
                                                                                                     [DYYYToast showSuccessToastWithMessage:@"文案已复制"];
                                                                                                   }];
            [actions addObject:copyTextAction];
        }

        // 添加打开评论区选项
        if (DYYYGetBool(@"DYYYDoubleTapComment") || ![[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYDoubleTapComment"]) {

            AWEUserSheetAction *openCommentAction = [NSClassFromString(@"AWEUserSheetAction") actionWithTitle:@"打开评论"
                                                                                                      imgName:nil
                                                                                                      handler:^{
                                                                                                        [self performCommentAction];
                                                                                                      }];
            [actions addObject:openCommentAction];
        }

        // 添加分享选项
        if (DYYYGetBool(@"DYYYDoubleTapshowSharePanel") || ![[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYDoubleTapshowSharePanel"]) {

            AWEUserSheetAction *showSharePanel = [NSClassFromString(@"AWEUserSheetAction") actionWithTitle:@"分享视频"
                                                                                                   imgName:nil
                                                                                                   handler:^{
                                                                                                     [self showSharePanel];
                                                                                                   }];
            [actions addObject:showSharePanel];
        }

        // 添加点赞视频选项
        if (DYYYGetBool(@"DYYYDoubleTapLike") || ![[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYDoubleTapLike"]) {

            AWEUserSheetAction *likeAction = [NSClassFromString(@"AWEUserSheetAction") actionWithTitle:@"点赞视频"
                                                                                               imgName:nil
                                                                                               handler:^{
                                                                                                 [self performLikeAction];
                                                                                               }];
            [actions addObject:likeAction];
        }

        // 显示操作表
        [actionSheet setActions:actions];
        [actionSheet show];

        return;
    }

    // 默认行为
    %orig;
}

%end

%hook AFDPrivacyHalfScreenViewController

%new
- (void)updateDarkModeAppearance {
    BOOL isDarkMode = [DYYYUtils isDarkMode];

    UIView *contentView = self.view.subviews.count > 1 ? self.view.subviews[1] : nil;
    if (contentView) {
        if (isDarkMode) {
            contentView.backgroundColor = [UIColor colorWithRed:0.13 green:0.13 blue:0.13 alpha:1.0];
        } else {
            contentView.backgroundColor = [UIColor whiteColor];
        }
    }

    // 修改标题文本颜色
    if (self.titleLabel) {
        if (isDarkMode) {
            self.titleLabel.textColor = [UIColor whiteColor];
        } else {
            self.titleLabel.textColor = [UIColor blackColor];
        }
    }

    // 修改内容文本颜色
    if (self.contentLabel) {
        if (isDarkMode) {
            self.contentLabel.textColor = [UIColor lightGrayColor];
        } else {
            self.contentLabel.textColor = [UIColor darkGrayColor];
        }
    }

    // 修改左侧按钮颜色和文字颜色
    if (self.leftCancelButton) {
        if (isDarkMode) {
            [self.leftCancelButton setBackgroundColor:[UIColor colorWithRed:0.25 green:0.25 blue:0.25 alpha:1.0]]; // 暗色模式按钮背景色
            [self.leftCancelButton setTitleColor:[UIColor lightGrayColor] forState:UIControlStateNormal];          // 暗色模式文字颜色
        } else {
            [self.leftCancelButton setBackgroundColor:[UIColor colorWithRed:0.9 green:0.9 blue:0.9 alpha:1.0]]; // 默认按钮背景色
            [self.leftCancelButton setTitleColor:[UIColor darkTextColor] forState:UIControlStateNormal];        // 默认文字颜色
        }
    }
}

- (void)viewDidLoad {
    %orig;
    [self updateDarkModeAppearance];
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [self updateDarkModeAppearance];
}

- (void)configWithImageView:(UIImageView *)imageView
                  lockImage:(UIImage *)lockImage
           defaultLockState:(BOOL)defaultLockState
             titleLabelText:(NSString *)titleText
           contentLabelText:(NSString *)contentText
       leftCancelButtonText:(NSString *)leftButtonText
     rightConfirmButtonText:(NSString *)rightButtonText
       rightBtnClickedBlock:(void (^)(void))rightBtnBlock
     leftButtonClickedBlock:(void (^)(void))leftBtnBlock {

    %orig;
    [self updateDarkModeAppearance];
}

%end

%hook UITextField

- (void)willMoveToWindow:(UIWindow *)newWindow {
    %orig;

    if (newWindow) {
        BOOL isDarkMode = [DYYYUtils isDarkMode];
        self.keyboardAppearance = isDarkMode ? UIKeyboardAppearanceDark : UIKeyboardAppearanceLight;
    }
}

- (BOOL)becomeFirstResponder {
    BOOL isDarkMode = [DYYYUtils isDarkMode];
    self.keyboardAppearance = isDarkMode ? UIKeyboardAppearanceDark : UIKeyboardAppearanceLight;
    return %orig;
}

%end

%hook UITextView

- (void)willMoveToWindow:(UIWindow *)newWindow {
    %orig;

    if (newWindow) {
        BOOL isDarkMode = [DYYYUtils isDarkMode];
        self.keyboardAppearance = isDarkMode ? UIKeyboardAppearanceDark : UIKeyboardAppearanceLight;
    }
}

- (BOOL)becomeFirstResponder {
    BOOL isDarkMode = [DYYYUtils isDarkMode];
    self.keyboardAppearance = isDarkMode ? UIKeyboardAppearanceDark : UIKeyboardAppearanceLight;
    return %orig;
}

%end

static BOOL gDYYYTabBarTargetIsVideoTab = YES;
static BOOL sInDYYYHideTabBarBg = NO;

static void DYYYForceHideAllTabBarBackgrounds(AWENormalModeTabBar *tabBar, BOOL shouldHide) {
    if (!tabBar || sInDYYYHideTabBarBg) {
        return;
    }
    sInDYYYHideTabBarBg = YES;
    BOOL enableFullScreen = DYYYGetBool(@"DYYYEnableFullScreen");
    BOOL hideBottomBg = DYYYGetBool(@"DYYYHideBottomBg");
    if (shouldHide && tabBar.backgroundColor && ![tabBar.backgroundColor isEqual:[UIColor clearColor]]) {
        tabBar.backgroundColor = [UIColor clearColor];
    }
    if (tabBar.skinContainerView) {
        tabBar.skinContainerView.hidden = (hideBottomBg || enableFullScreen) ? YES : NO;
    }
    if ([tabBar respondsToSelector:@selector(backgroundView)] && tabBar.backgroundView) {
        tabBar.backgroundView.hidden = shouldHide;
        if (shouldHide && tabBar.backgroundView.backgroundColor && ![tabBar.backgroundView.backgroundColor isEqual:[UIColor clearColor]]) {
            tabBar.backgroundView.backgroundColor = [UIColor clearColor];
        }
    }
    if ([tabBar respondsToSelector:@selector(awe_blurView)] && tabBar.awe_blurView) {
        tabBar.awe_blurView.hidden = shouldHide;
    }
    if ([tabBar respondsToSelector:@selector(darkBackgroundImageView)] && tabBar.darkBackgroundImageView) {
        tabBar.darkBackgroundImageView.hidden = shouldHide;
    }
    if ([tabBar respondsToSelector:@selector(lightBackgroundImageView)] && tabBar.lightBackgroundImageView) {
        tabBar.lightBackgroundImageView.hidden = shouldHide;
    }
    if ([tabBar respondsToSelector:@selector(compactModeBackgroundView)] && tabBar.compactModeBackgroundView) {
        tabBar.compactModeBackgroundView.hidden = shouldHide;
        if (shouldHide && tabBar.compactModeBackgroundView.backgroundColor && ![tabBar.compactModeBackgroundView.backgroundColor isEqual:[UIColor clearColor]]) {
            tabBar.compactModeBackgroundView.backgroundColor = [UIColor clearColor];
        }
    }
    if ([tabBar respondsToSelector:@selector(customCoverView)] && tabBar.customCoverView && shouldHide) {
        tabBar.customCoverView.hidden = YES;
    }
    if ([tabBar respondsToSelector:@selector(separatorLine)] && tabBar.separatorLine) {
        tabBar.separatorLine.hidden = enableFullScreen || hideBottomBg || shouldHide;
    }

    Class generalBtnCls = %c(AWENormalModeTabBarGeneralButton);
    Class plusBtnCls = %c(AWENormalModeTabBarGeneralPlusButton);
    Class blurViewCls = %c(AWENormalModeTabBarBlurView);
    Class gradientViewCls = %c(AWENormalModeTabBarGradientView);
    Class barBgCls = NSClassFromString(@"AWENormalModeTabBarBackgroundView");

    for (UIView *subview in tabBar.subviews) {
        if ((generalBtnCls && [subview isKindOfClass:generalBtnCls]) ||
            (plusBtnCls && [subview isKindOfClass:plusBtnCls])) {
            continue;
        }
        NSString *clsName = NSStringFromClass([subview class]);
        BOOL isBlurView = (blurViewCls && [subview isKindOfClass:blurViewCls]);
        BOOL isBgView = isBlurView ||
                        (barBgCls && [subview isKindOfClass:barBgCls]) ||
                        (gradientViewCls && [subview isKindOfClass:gradientViewCls]) ||
                        [clsName containsString:@"BarBackground"] ||
                        [clsName containsString:@"BackgroundView"] ||
                        [clsName containsString:@"TabBarBlurView"] ||
                        [clsName containsString:@"TabBarGradientView"] ||
                        ([subview isMemberOfClass:[UIView class]] && originalTabBarHeight > 0 && fabs(subview.frame.size.height - gCurrentTabBarHeight) < 4.0);
        if (isBgView) {
            subview.hidden = shouldHide;
            if (shouldHide && !isBlurView && subview.backgroundColor && ![subview.backgroundColor isEqual:[UIColor clearColor]]) {
                subview.backgroundColor = [UIColor clearColor];
            }
        }
        if (subview.frame.size.height > 0 && subview.frame.size.height < 1.5 && subview.frame.size.width > 300) {
            subview.hidden = enableFullScreen || hideBottomBg || shouldHide;
        }
    }
    sInDYYYHideTabBarBg = NO;
}

%hook AWENormalModeTabBarController

- (void)updateTabBarButtonStatusesWithSelectedButton:(id)button {
    if ([button isKindOfClass:[UIView class]]) {
        NSString *label = ((UIView *)button).accessibilityLabel ?: @"";
        BOOL hideFriends = DYYYGetBool(@"DYYYHideFriendsButton");
        gDYYYTabBarTargetIsVideoTab = ([label isEqualToString:@"首页"] || ([label containsString:@"朋友"] && !hideFriends));
        if (DYYYGetBool(@"DYYYHideBottomBg") || (DYYYGetBool(@"DYYYEnableFullScreen") && gDYYYTabBarTargetIsVideoTab)) {
            if ([self respondsToSelector:@selector(awe_tabBar)]) {
                AWENormalModeTabBar *tb = [self performSelector:@selector(awe_tabBar)];
                if ([tb isKindOfClass:%c(AWENormalModeTabBar)]) {
                    DYYYForceHideAllTabBarBackgrounds(tb, YES);
                }
            }
        }
    }
    %orig;
    DYYYScheduleFloatingButtonsVisibilityRefresh();
}

- (BOOL)selectedItemTypeShouldShouldTabBarBackgroundColorFill {
    if (DYYYGetBool(@"DYYYHideBottomBg") || (DYYYGetBool(@"DYYYEnableFullScreen") && gDYYYTabBarTargetIsVideoTab)) {
        return NO;
    }
    return %orig;
}

- (void)setTabBarBackgroundColorFill:(BOOL)fill animated:(BOOL)animated {
    if (fill && (DYYYGetBool(@"DYYYHideBottomBg") || (DYYYGetBool(@"DYYYEnableFullScreen") && gDYYYTabBarTargetIsVideoTab))) {
        %orig(NO, NO);
        return;
    }
    %orig;
}

- (void)setTabBarBackgroundColorFill:(BOOL)fill animated:(BOOL)animated fromStack:(BOOL)stack {
    if (fill && (DYYYGetBool(@"DYYYHideBottomBg") || (DYYYGetBool(@"DYYYEnableFullScreen") && gDYYYTabBarTargetIsVideoTab))) {
        %orig(NO, NO, stack);
        return;
    }
    %orig;
}

%end

%hook AWETabBarSkinContainerView

- (void)setHidden:(BOOL)hidden {
    if (!hidden && (DYYYGetBool(@"DYYYHideBottomBg") || DYYYGetBool(@"DYYYEnableFullScreen"))) {
        %orig(YES);
        return;
    }
    %orig;
}

- (void)p_updateSkinHiddenState {
    %orig;
    if (DYYYGetBool(@"DYYYHideBottomBg") || DYYYGetBool(@"DYYYEnableFullScreen")) {
        self.hidden = YES;
    }
}

- (void)updateWithLightProgress:(double)progress {
    %orig;
    if (DYYYGetBool(@"DYYYHideBottomBg") || DYYYGetBool(@"DYYYEnableFullScreen")) {
        self.hidden = YES;
    }
}

%end

// 底栏高度
%hook AWENormalModeTabBar

static Class barBackgroundClass = nil;
static Class generalButtonClass = nil;
static Class plusButtonClass = nil;
static Class tabBarButtonClass = nil;

+ (void)initialize {
    if (self == [%c(AWENormalModeTabBar) class]) {
        barBackgroundClass = NSClassFromString(@"_UIBarBackground");
        generalButtonClass = %c(AWENormalModeTabBarGeneralButton);
        plusButtonClass = %c(AWENormalModeTabBarGeneralPlusButton);
        tabBarButtonClass = %c(UITabBarButton);
    }
}

%new
- (void)initializeOriginalTabBarHeight {
    if (originalTabBarHeight != kInvalidHeight) {
        if (gCurrentTabBarHeight == kInvalidHeight) {
            gCurrentTabBarHeight = originalTabBarHeight;
        }
        NSLog(@"[DYYY] initializeOriginalTabBarHeight: Skipped! originalTabBarHeight already initialized as %.1f.", originalTabBarHeight);
        return;
    }

    UIWindow *targetWindow = self.window ?: [DYYYUtils getActiveWindow];
    if (self.frame.size.height >= 30) {
        originalTabBarHeight = self.frame.size.height;
        NSLog(@"[DYYY] initializeOriginalTabBarHeight: Success! originalTabBarHeight set to %.1f (from self.frame.size.height)", originalTabBarHeight);
    } else if (targetWindow) {
        CGFloat bottomInset = targetWindow.safeAreaInsets.bottom;
        originalTabBarHeight = 49 + bottomInset;
        NSLog(@"[DYYY] initializeOriginalTabBarHeight: Success! originalTabBarHeight set to %.1f (fallback calculation: 49.0 + %.1f)", originalTabBarHeight, bottomInset);
    } else {
        NSLog(@"[DYYY] initializeOriginalTabBarHeight: Failed! No window available.");
    }
    if (originalTabBarHeight != kInvalidHeight) {
        gCurrentTabBarHeight = originalTabBarHeight;
        NSLog(@"[DYYY] initializeOriginalTabBarHeight: gCurrentTabBarHeight synced to %.1f.", gCurrentTabBarHeight);
    }
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) {
        [self initializeOriginalTabBarHeight];
    }
}

- (void)layoutSubviews {
    %orig;

    if (originalTabBarHeight == kInvalidHeight) {
        NSLog(@"[DYYY] layoutSubviews: Fallback! originalTabBarHeight initialization triggered.");
        [self initializeOriginalTabBarHeight];
    }

    if (gCurrentTabBarHeight == kInvalidHeight) {
        gCurrentTabBarHeight = originalTabBarHeight;
        NSLog(@"[DYYY] layoutSubviews: gCurrentTabBarHeight fallback synced to %.1f.", gCurrentTabBarHeight);
    }

    BOOL hideShop = DYYYGetBool(@"DYYYHideShopButton");
    BOOL hideMsg = DYYYGetBool(@"DYYYHideMessageButton");
    BOOL hideFri = DYYYGetBool(@"DYYYHideFriendsButton");
    BOOL hideMe = DYYYGetBool(@"DYYYHideMyButton");
    BOOL hidePlus = DYYYGetBool(@"DYYYHidePlusButton");
    BOOL hasHiddenTab = hideShop || hideMsg || hideFri || hideMe || hidePlus;
    BOOL isPad = (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad);

    // 41.7.0 修复：未开启任何底栏按钮隐藏开关时，绝不覆盖抖音原生按钮 frame，防止「朋友/消息」向中间偏移错位
    if (hasHiddenTab) {
        NSMutableArray *visibleButtons = [NSMutableArray array];
        UIView *ipadContainerView = nil;

        for (UIView *subview in self.subviews) {
            if ([subview isKindOfClass:generalButtonClass] || [subview isKindOfClass:plusButtonClass]) {
                NSString *label = subview.accessibilityLabel ?: @"";
                BOOL isPlusBtn = [subview isKindOfClass:plusButtonClass];
                BOOL shouldHide = (isPlusBtn && hidePlus) ||
                                  ([label containsString:@"商城"] && hideShop) ||
                                  ([label containsString:@"消息"] && hideMsg) ||
                                  ([label containsString:@"朋友"] && hideFri) ||
                                  ([label isEqualToString:@"我"] && hideMe);

                subview.userInteractionEnabled = !shouldHide;
                subview.hidden = shouldHide;

                if (!shouldHide) {
                    [visibleButtons addObject:subview];
                }
            } else if ([subview isKindOfClass:tabBarButtonClass]) {
                subview.userInteractionEnabled = NO;
                subview.hidden = YES;
            } else if (isPad && !ipadContainerView && [subview isMemberOfClass:UIView.class] && fabs(subview.frame.size.width - self.bounds.size.width) > 0.1) {
                ipadContainerView = subview;
            }
        }

        [visibleButtons sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
          return [@(a.frame.origin.x) compare:@(b.frame.origin.x)];
        }];

        CGFloat offsetX, totalWidth;
        if (ipadContainerView) {
            offsetX = ipadContainerView.frame.origin.x;
            totalWidth = ipadContainerView.bounds.size.width;
        } else {
            offsetX = 0;
            totalWidth = self.bounds.size.width;
        }
        CGFloat slotWidth = (visibleButtons.count > 0) ? (totalWidth / visibleButtons.count) : 0;

        // 保留按钮原生宽度、按等分中心点重排，避免拉伸内部对齐
        for (NSInteger i = 0; i < visibleButtons.count; i++) {
            UIView *button = visibleButtons[i];
            button.center = CGPointMake(offsetX + (i + 0.5) * slotWidth, button.center.y);
        }
    }

    // 禁用首页刷新功能
    if (DYYYGetBool(@"DYYYDisableHomeRefresh")) {
        for (UIView *subview in self.subviews) {
            if ([subview isKindOfClass:generalButtonClass]) {
                AWENormalModeTabBarGeneralButton *button = (AWENormalModeTabBarGeneralButton *)subview;
                if ([button.accessibilityLabel isEqualToString:@"首页"]) {
                    // status == 2 表示选中状态
                    button.userInteractionEnabled = (button.status != 2);
                }
            }
        }
    }

    // 背景和分隔线处理（41.7.0 适配：完整覆盖 BlurView / GradientView / 背景图，防止切回首页瞬间闪黑条）
    BOOL hideBottomBg = DYYYGetBool(@"DYYYHideBottomBg");
    BOOL enableFullScreen = DYYYGetBool(@"DYYYEnableFullScreen");

    if (hideBottomBg || enableFullScreen) {
        if (self.skinContainerView) {
            self.skinContainerView.hidden = YES;
        }

        BOOL isHomeSelected = NO;
        BOOL isFriendsSelected = NO;

        if (enableFullScreen && !hideBottomBg) {
            for (UIView *subview in self.subviews) {
                if ([subview isKindOfClass:generalButtonClass]) {
                    AWENormalModeTabBarGeneralButton *button = (AWENormalModeTabBarGeneralButton *)subview;
                    if (button.status == 2) {
                        if ([button.accessibilityLabel isEqualToString:@"首页"])
                            isHomeSelected = YES;
                        else if ([button.accessibilityLabel containsString:@"朋友"])
                            isFriendsSelected = YES;
                    }
                }
            }
        }

        BOOL hideFriendsButton = DYYYGetBool(@"DYYYHideFriendsButton");
        BOOL shouldHideBackgrounds = hideBottomBg || (enableFullScreen && (isHomeSelected || (isFriendsSelected && !hideFriendsButton)));
        gDYYYTabBarTargetIsVideoTab = isHomeSelected || (isFriendsSelected && !hideFriendsButton);
        DYYYForceHideAllTabBarBackgrounds(self, shouldHideBackgrounds);
    } else {
        if (self.skinContainerView) {
            self.skinContainerView.hidden = NO;
        }

        for (UIView *subview in self.subviews) {
            if ((barBackgroundClass && [subview isKindOfClass:barBackgroundClass]) || [subview isMemberOfClass:[UIView class]]) {
                subview.hidden = NO;
            }
        }
    }

    DYYYScheduleFloatingButtonsVisibilityRefresh();
}

- (void)setupWithLightMode:(BOOL)lightMode businessID:(id)businessID {
    if (!lightMode) {
        gDYYYTabBarTargetIsVideoTab = YES;
    }
    %orig;
    BOOL hideBottomBg = DYYYGetBool(@"DYYYHideBottomBg");
    BOOL enableFullScreen = DYYYGetBool(@"DYYYEnableFullScreen");
    if (hideBottomBg || (enableFullScreen && !lightMode)) {
        DYYYForceHideAllTabBarBackgrounds(self, YES);
    }
    DYYYScheduleFloatingButtonsVisibilityRefresh();
}

- (void)switchToLightModeWithProgress:(double)progress businessID:(id)businessID {
    if (progress < 0.99) {
        gDYYYTabBarTargetIsVideoTab = YES;
    }
    %orig;
    BOOL hideBottomBg = DYYYGetBool(@"DYYYHideBottomBg");
    BOOL enableFullScreen = DYYYGetBool(@"DYYYEnableFullScreen");
    if (hideBottomBg || (enableFullScreen && progress < 0.99)) {
        DYYYForceHideAllTabBarBackgrounds(self, YES);
    }
    DYYYScheduleFloatingButtonsVisibilityRefresh();
}

- (void)setCompactBGColorFill:(BOOL)fill {
    if (fill && (DYYYGetBool(@"DYYYHideBottomBg") || (DYYYGetBool(@"DYYYEnableFullScreen") && gDYYYTabBarTargetIsVideoTab))) {
        %orig(NO);
        DYYYForceHideAllTabBarBackgrounds(self, YES);
        return;
    }
    %orig;
}

- (void)updateView:(id)view fromColor:(id)fromColor toColor:(id)toColor progress:(double)progress {
    if (DYYYGetBool(@"DYYYHideBottomBg") || (DYYYGetBool(@"DYYYEnableFullScreen") && gDYYYTabBarTargetIsVideoTab)) {
        if ([view isKindOfClass:[UIView class]]) {
            ((UIView *)view).backgroundColor = [UIColor clearColor];
            ((UIView *)view).hidden = YES;
        }
        return;
    }
    %orig;
}

- (void)showBackgroundImagesByHambWithProgress:(double)progress needReloadRenderer:(BOOL)renderer {
    if (DYYYGetBool(@"DYYYHideBottomBg") || (DYYYGetBool(@"DYYYEnableFullScreen") && gDYYYTabBarTargetIsVideoTab)) {
        DYYYForceHideAllTabBarBackgrounds(self, YES);
        return;
    }
    %orig;
}

- (void)updateBackgroundImagesByHambLightModeWithProgress:(double)progress {
    if (DYYYGetBool(@"DYYYHideBottomBg") || (DYYYGetBool(@"DYYYEnableFullScreen") && gDYYYTabBarTargetIsVideoTab)) {
        DYYYForceHideAllTabBarBackgrounds(self, YES);
        return;
    }
    %orig;
}

- (void)tabBarBlurView:(id)view didSetBackgroundColor:(id)color {
    %orig;
    if (DYYYGetBool(@"DYYYHideBottomBg") || (DYYYGetBool(@"DYYYEnableFullScreen") && gDYYYTabBarTargetIsVideoTab)) {
        if ([view isKindOfClass:[UIView class]]) {
            ((UIView *)view).hidden = YES;
        }
    }
}

- (void)setBackgroundImagesHidden:(BOOL)hidden {
    if (!hidden && (DYYYGetBool(@"DYYYHideBottomBg") || DYYYGetBool(@"DYYYEnableFullScreen"))) {
        BOOL shouldHide = DYYYGetBool(@"DYYYHideBottomBg");
        if (!shouldHide) {
            BOOL hideFriendsButton = DYYYGetBool(@"DYYYHideFriendsButton");
            for (UIView *subview in self.subviews) {
                if ([subview isKindOfClass:generalButtonClass]) {
                    AWENormalModeTabBarGeneralButton *button = (AWENormalModeTabBarGeneralButton *)subview;
                    if (button.status == 2 &&
                        ([button.accessibilityLabel isEqualToString:@"首页"] ||
                         ([button.accessibilityLabel containsString:@"朋友"] && !hideFriendsButton))) {
                        shouldHide = YES;
                        break;
                    }
                }
            }
        }
        if (shouldHide) {
            %orig(YES);
            return;
        }
    }
    %orig;
}

- (void)updateBottomTabSeparatorLineHidden:(BOOL)hidden {
    if (DYYYGetBool(@"DYYYEnableFullScreen") || DYYYGetBool(@"DYYYHideBottomBg")) {
        %orig(YES);
        return;
    }
    %orig;
}

- (void)updateBottomTabSeparatorLineAlpha:(double)alpha {
    if (DYYYGetBool(@"DYYYEnableFullScreen") || DYYYGetBool(@"DYYYHideBottomBg")) {
        %orig(0.0);
        return;
    }
    %orig;
}

- (void)setHidden:(BOOL)hidden {
    %orig(hidden);

    BOOL disableHomeRefresh = DYYYGetBool(@"DYYYDisableHomeRefresh");
    BOOL enableFullScreen = DYYYGetBool(@"DYYYEnableFullScreen");
    BOOL hideBottomBg = DYYYGetBool(@"DYYYHideBottomBg");
    BOOL hideFriendsButton = DYYYGetBool(@"DYYYHideFriendsButton");

    BOOL isHomeSelected = NO;
    BOOL isFriendsSelected = NO;

    for (UIView *subview in self.subviews) {
        if ([subview isKindOfClass:generalButtonClass]) {
            AWENormalModeTabBarGeneralButton *button = (AWENormalModeTabBarGeneralButton *)subview;

            // 禁用首页刷新功能
            if (disableHomeRefresh && [button.accessibilityLabel isEqualToString:@"首页"]) {
                button.userInteractionEnabled = (button.status != 2);
            }

            // 检查当前选中的页
            if (enableFullScreen && button.status == 2) {
                if ([button.accessibilityLabel isEqualToString:@"首页"]) {
                    isHomeSelected = YES;
                } else if ([button.accessibilityLabel containsString:@"朋友"]) {
                    isFriendsSelected = YES;
                }
            }
        }
    }

    if (hideBottomBg || enableFullScreen) {
        if (self.skinContainerView) {
            self.skinContainerView.hidden = YES;
        }

        BOOL shouldHideBackgrounds = NO;
        if (hideBottomBg) {
            shouldHideBackgrounds = YES;
        } else if (enableFullScreen) {
            shouldHideBackgrounds = isHomeSelected || (isFriendsSelected && !hideFriendsButton);
        }

        if ([self respondsToSelector:@selector(backgroundView)] && self.backgroundView) {
            self.backgroundView.hidden = shouldHideBackgrounds;
        }
        if ([self respondsToSelector:@selector(awe_blurView)] && self.awe_blurView) {
            self.awe_blurView.hidden = shouldHideBackgrounds;
            if (shouldHideBackgrounds) {
                self.awe_blurView.backgroundColor = [UIColor clearColor];
            }
        }
        if ([self respondsToSelector:@selector(darkBackgroundImageView)] && self.darkBackgroundImageView) {
            self.darkBackgroundImageView.hidden = shouldHideBackgrounds;
        }
        if ([self respondsToSelector:@selector(lightBackgroundImageView)] && self.lightBackgroundImageView) {
            self.lightBackgroundImageView.hidden = shouldHideBackgrounds;
        }
        if ([self respondsToSelector:@selector(compactModeBackgroundView)] && self.compactModeBackgroundView) {
            self.compactModeBackgroundView.hidden = shouldHideBackgrounds;
        }
        if ([self respondsToSelector:@selector(separatorLine)] && self.separatorLine) {
            self.separatorLine.hidden = enableFullScreen || shouldHideBackgrounds;
        }

        Class blurViewClass = %c(AWENormalModeTabBarBlurView);
        Class gradientViewClass = %c(AWENormalModeTabBarGradientView);

        // 处理所有背景和分割线
        for (UIView *subview in self.subviews) {
            CGFloat subviewHeight = subview.frame.size.height;
            // 跳过底栏按钮
            if ([subview isKindOfClass:generalButtonClass] || [subview isKindOfClass:plusButtonClass]) {
                continue;
            }
            // 隐藏底栏背景
            if ((barBackgroundClass && [subview isKindOfClass:barBackgroundClass]) ||
                (blurViewClass && [subview isKindOfClass:blurViewClass]) ||
                (gradientViewClass && [subview isKindOfClass:gradientViewClass]) ||
                ([subview isMemberOfClass:[UIView class]] && originalTabBarHeight > 0 && fabs(subviewHeight - gCurrentTabBarHeight) < 2.0)) {
                subview.hidden = shouldHideBackgrounds;
            }
            // 隐藏细分割线
            if (subviewHeight > 0 && subviewHeight < 1 && subview.frame.size.width > 300) {
                subview.hidden = enableFullScreen;
            }
        }
    } else {
        if (self.skinContainerView) {
            self.skinContainerView.hidden = NO;
        }
        for (UIView *subview in self.subviews) {
            if ((barBackgroundClass && [subview isKindOfClass:barBackgroundClass]) || [subview isMemberOfClass:[UIView class]]) {
                subview.hidden = NO;
            }
        }
    }

    DYYYScheduleFloatingButtonsVisibilityRefresh();
}

%end

// 41.7.0 修复：防止切回首页瞬间 TabBar 模糊/渐变背景闪现黑条
static BOOL DYYYTabBarIsOnVideoTab(UIView *view) {
    if (gDYYYTabBarTargetIsVideoTab) {
        return YES;
    }
    UIView *cur = view.superview;
    Class tabBarCls = %c(AWENormalModeTabBar);
    Class btnCls = %c(AWENormalModeTabBarGeneralButton);
    while (cur && tabBarCls && ![cur isKindOfClass:tabBarCls]) {
        cur = cur.superview;
    }
    if (!cur) {
        return NO;
    }
    BOOL hideFriends = DYYYGetBool(@"DYYYHideFriendsButton");
    for (UIView *sub in cur.subviews) {
        if (btnCls && [sub isKindOfClass:btnCls]) {
            AWENormalModeTabBarGeneralButton *btn = (AWENormalModeTabBarGeneralButton *)sub;
            if (btn.status == 2 &&
                ([btn.accessibilityLabel isEqualToString:@"首页"] ||
                 ([btn.accessibilityLabel containsString:@"朋友"] && !hideFriends))) {
                return YES;
            }
        }
    }
    return NO;
}

%hook AWENormalModeTabBarBlurView

- (void)setBackgroundColor:(UIColor *)backgroundColor {
    if (DYYYGetBool(@"DYYYHideBottomBg") || (DYYYGetBool(@"DYYYEnableFullScreen") && DYYYTabBarIsOnVideoTab(self))) {
        self.hidden = YES;
        %orig([UIColor clearColor]);
        return;
    }
    %orig;
}

- (void)setHidden:(BOOL)hidden {
    if (!hidden && (DYYYGetBool(@"DYYYHideBottomBg") || (DYYYGetBool(@"DYYYEnableFullScreen") && DYYYTabBarIsOnVideoTab(self)))) {
        %orig(YES);
        return;
    }
    %orig;
}

%end

%hook AWENormalModeTabBarGradientView

- (void)setHidden:(BOOL)hidden {
    if (!hidden && (DYYYGetBool(@"DYYYHideBottomBg") || (DYYYGetBool(@"DYYYEnableFullScreen") && DYYYTabBarIsOnVideoTab(self)))) {
        %orig(YES);
        return;
    }
    %orig;
}

%end

// 精简平板底栏
%hook AWETabBarElementContainerView

- (void)setHidden:(BOOL)hidden {
    if (DYYYGetBool(@"DYYYHidePadTabBarElements")) {
        %orig(YES);
        return;
    }

    %orig(hidden);
}

%end

%hook AWENormalModeTabBarBadgeContainerView

- (void)layoutSubviews {
    %orig;
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideBottomDot"]) {
        return;
    }

    static char kDYBadgeCacheKey;
    NSArray *badges = objc_getAssociatedObject(self, &kDYBadgeCacheKey);
    if (!badges) {
        NSMutableArray *tmp = [NSMutableArray array];
        for (UIView *subview in [self subviews]) {
            if ([subview isKindOfClass:NSClassFromString(@"DUXBadge")]) {
                [tmp addObject:subview];
            }
        }
        badges = [tmp copy];
        objc_setAssociatedObject(self, &kDYBadgeCacheKey, badges, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    for (UIView *badge in badges) {
        badge.hidden = YES;
    }
}

%end

// 禁用点击首页刷新
%hook AWENormalModeTabBarGeneralButton

- (BOOL)enableRefresh {
    if ([self.accessibilityLabel isEqualToString:@"首页"]) {
        if (DYYYGetBool(@"DYYYDisableHomeRefresh")) {
            return NO;
        }
    }
    return %orig;
}

%end

%hook AWENormalModeTabBarGeneralPlusButton
+ (id)button {
    BOOL isHidePlusButton = DYYYGetBool(@"DYYYHidePlusButton");
    if (isHidePlusButton) {
        return nil;
    }
    return %orig;
}
%end

%hook AWENormalModeTabBarGeneralPlusInnerButton
+ (id)buttonWithParams:(id)arg1 {
    if (DYYYGetBool(@"DYYYHidePlusButton")) {
        return nil;
    }
    return %orig;
}
%end

%hook AWENormalModeTabBarTextView

- (void)layoutSubviews {
    @try {
        %orig;

        if (![NSThread isMainThread]) {
            dispatch_async(dispatch_get_main_queue(), ^{
              [self layoutSubviews];
            });
            return;
        }

        if (!self || !self.superview) {
            return;
        }

        NSString *indexTitle = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYIndexTitle"];
        NSString *friendsTitle = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYFriendsTitle"];
        NSString *msgTitle = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYMsgTitle"];
        NSString *selfTitle = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYSelfTitle"];

        if (!(indexTitle.length || friendsTitle.length || msgTitle.length || selfTitle.length)) {
            return;
        }

        static char kDYTabTextLabelCacheKey;
        NSArray *labelCache = objc_getAssociatedObject(self, &kDYTabTextLabelCacheKey);
        if (!labelCache) {
            NSMutableArray *tmp = [NSMutableArray array];
            if (!tmp) {
                return;
            }

            NSArray *subviews = [self subviews];
            if (!subviews) {
                return;
            }

            for (UIView *subview in subviews) {
                if (subview && [subview isKindOfClass:[UILabel class]]) {
                    [tmp addObject:subview];
                }
            }

            labelCache = [tmp copy];
            if (labelCache) {
                objc_setAssociatedObject(self, &kDYTabTextLabelCacheKey, labelCache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }

        if (!labelCache) {
            return;
        }

        for (UILabel *label in labelCache) {
            if (!label || ![label isKindOfClass:[UILabel class]]) {
                continue;
            }

            NSString *labelText = label.text;
            if (!labelText) {
                continue;
            }

            if ([labelText isEqualToString:@"首页"] && indexTitle.length > 0) {
                label.text = indexTitle;
                dispatch_async(dispatch_get_main_queue(), ^{
                  [self setNeedsLayout];
                });
            } else if ([labelText isEqualToString:@"朋友"] && friendsTitle.length > 0) {
                label.text = friendsTitle;
                dispatch_async(dispatch_get_main_queue(), ^{
                  [self setNeedsLayout];
                });
            } else if ([labelText isEqualToString:@"消息"] && msgTitle.length > 0) {
                label.text = msgTitle;
                dispatch_async(dispatch_get_main_queue(), ^{
                  [self setNeedsLayout];
                });
            } else if ([labelText isEqualToString:@"我"] && selfTitle.length > 0) {
                label.text = selfTitle;
                dispatch_async(dispatch_get_main_queue(), ^{
                  [self setNeedsLayout];
                });
            }
        }

    } @catch (NSException *exception) {
        return;
    }
}
%end

%hook AWENormalModeTabBarFeedView

- (void)layoutSubviews {
    @try {
        %orig;
        if (![[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYHideDoubleColumnEntry"]) {
            return;
        }

        static char kDYDoubleColumnCacheKey;
        static char kDYDoubleColumnCountKey;
        NSArray *cachedViews = objc_getAssociatedObject(self, &kDYDoubleColumnCacheKey);
        NSNumber *cachedCount = objc_getAssociatedObject(self, &kDYDoubleColumnCountKey);
        if (!cachedViews || cachedCount.unsignedIntegerValue != self.subviews.count) {
            NSMutableArray *views = [NSMutableArray array];
            for (UIView *subview in self.subviews) {
                if (![subview isKindOfClass:[UILabel class]]) {
                    [views addObject:subview];
                }
            }
            cachedViews = [views copy];
            objc_setAssociatedObject(self, &kDYDoubleColumnCacheKey, cachedViews, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(self, &kDYDoubleColumnCountKey, @(self.subviews.count), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }

        for (UIView *v in cachedViews) {
            v.hidden = YES;
        }

        if (![NSThread isMainThread]) {
            dispatch_async(dispatch_get_main_queue(), ^{
              [self layoutSubviews];
            });
            return;
        }

        if (!self || !self.superview) {
            return;
        }

        NSString *indexTitle = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYIndexTitle"];

        if (!(indexTitle.length)) {
            return;
        }

        static char kDYTabFeedLabelCacheKey;
        NSArray *labelCache = objc_getAssociatedObject(self, &kDYTabFeedLabelCacheKey);
        if (!labelCache) {
            NSMutableArray *tmp = [NSMutableArray array];
            if (!tmp) {
                return;
            }

            NSArray *subviews = [self subviews];
            if (!subviews) {
                return;
            }

            for (UIView *subview in subviews) {
                if (subview && [subview isKindOfClass:[UILabel class]]) {
                    [tmp addObject:subview];
                }
            }

            labelCache = [tmp copy];
            if (labelCache) {
                objc_setAssociatedObject(self, &kDYTabFeedLabelCacheKey, labelCache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }

        if (!labelCache) {
            return;
        }

        for (UILabel *label in labelCache) {
            if (!label || ![label isKindOfClass:[UILabel class]]) {
                continue;
            }

            NSString *labelText = label.text;
            if (!labelText) {
                continue;
            }

            if ([labelText isEqualToString:@"首页"] && indexTitle.length > 0) {
                label.text = indexTitle;
                dispatch_async(dispatch_get_main_queue(), ^{
                  [self setNeedsLayout];
                });
            }
        }

    } @catch (NSException *exception) {
        return;
    }
}
%end

%hook AWEConcernCellLastView
- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYEnableFullScreen") && gCurrentTabBarHeight > 0) {
        for (UIView *subview in self.subviews) {
            CGRect frame = subview.frame;
            frame.origin.y -= gCurrentTabBarHeight;
            subview.frame = frame;
        }
    }
}
%end

%hook AWECommentInputBackgroundView
- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYHideComment")) {
        [self removeFromSuperview];
        return;
    }

    CGAffineTransform newTransform = CGAffineTransformMakeTranslation(0, originalTabBarHeight - gCurrentTabBarHeight);

    if (!CGAffineTransformEqualToTransform(self.transform, newTransform)) {
        self.transform = newTransform;
    }
}
%end

%hook AWECommentMediaFeedViewController

- (void)viewWillAppear:(BOOL)animated {
    gDYYYCommentMediaPreviewVisibleCount++;
    %orig(animated);
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig(animated);
    if (gDYYYCommentMediaPreviewVisibleCount > 0) {
        gDYYYCommentMediaPreviewVisibleCount--;
    }
}

%end

%hook AWECommentContainerViewController

- (void)dealloc {
    if (self == gDYYYActivePausedCommentVC) {
        gDYYYVideoLockedPausedByComment = NO;
        gDYYYPausedCommentStateDelegate = nil;
        gDYYYPausedPlayerObjForComment = nil;
        gDYYYCommentHostTopVC = nil;
        gDYYYActivePausedCommentVC = nil;
    }
    %orig;
}

- (void)dismiss {
    objc_setAssociatedObject(self, &kDYYYCommentReallyDismissingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
}

- (void)dismissWithAnimated:(BOOL)animated {
    objc_setAssociatedObject(self, &kDYYYCommentReallyDismissingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig(animated);
}

- (void)dismissWithAnimated:(BOOL)animated completion:(id)completion {
    objc_setAssociatedObject(self, &kDYYYCommentReallyDismissingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig(animated, completion);
}

- (void)dismissFromFullScreen {
    objc_setAssociatedObject(self, &kDYYYCommentReallyDismissingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
}

- (void)dismissWithCloseMethod:(id)method {
    objc_setAssociatedObject(self, &kDYYYCommentReallyDismissingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig(method);
}

- (void)dismissVCFromTap {
    objc_setAssociatedObject(self, &kDYYYCommentReallyDismissingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
}

- (void)dismissVCFrom:(long long)vcfrom {
    objc_setAssociatedObject(self, &kDYYYCommentReallyDismissingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig(vcfrom);
}

- (void)dismissVCWithUserInfo:(id)info {
    objc_setAssociatedObject(self, &kDYYYCommentReallyDismissingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig(info);
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    objc_setAssociatedObject(self, &kDYYYCommentReallyDismissingKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dyyyCommentViewVisible = YES;
    DYYYPauseVideoForCommentVC(self);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    objc_setAssociatedObject(self, &kDYYYCommentReallyDismissingKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dyyyCommentViewVisible = YES;
    updateSpeedButtonVisibility();
    updateClearButtonVisibility();
    updateAutoPlayButtonVisibility();
    DYYYPauseVideoForCommentVC(self);

    NSString *transparentValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYTopBarTransparent"];
    if (transparentValue && transparentValue.length > 0) {
        CGFloat alphaValue = [transparentValue floatValue];
        if (alphaValue >= 0.0 && alphaValue <= 1.0) {

            UIView *parentView = self.view.superview;
            if (parentView) {
                for (UIView *subview in parentView.subviews) {
                    if ([subview.accessibilityLabel isEqualToString:@"搜索"]) {
                        CGFloat finalAlpha = (alphaValue < 0.011) ? 0.011 : alphaValue;
                        subview.alpha = finalAlpha;
                    }
                }
            }
        }
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    BOOL reallyDismissing = [objc_getAssociatedObject(self, &kDYYYCommentReallyDismissingKey) boolValue] ||
                            self.isBeingDismissed ||
                            self.isMovingFromParentViewController ||
                            !self.parentViewController ||
                            !self.view.superview;
    if (reallyDismissing) {
        dyyyCommentViewVisible = NO;
        updateSpeedButtonVisibility();
        updateClearButtonVisibility();
        updateAutoPlayButtonVisibility();
    }

    // 延迟 80ms 校验顶层控制器与图片预览计数：覆盖自定义转场异步挂载 AWECommentMediaFeedViewController 或 push 用户主页
    __weak UIViewController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIViewController *strongSelf = weakSelf;
        if (strongSelf && !reallyDismissing) {
            BOOL detachedNow = (strongSelf.isBeingDismissed ||
                                strongSelf.isMovingFromParentViewController ||
                                !strongSelf.parentViewController ||
                                !strongSelf.view.superview);
            if (!detachedNow) {
                return;
            }
        }
        if (DYYYTopVCBlocksCommentVideoResume(strongSelf)) {
            return;
        }
        dyyyCommentViewVisible = NO;
        updateSpeedButtonVisibility();
        updateClearButtonVisibility();
        updateAutoPlayButtonVisibility();
        DYYYResumeVideoAfterCommentClosed();
    });
}

- (void)viewDidLayoutSubviews {
    %orig;

    Class innerVCClass = NSClassFromString(@"AWECommentPanelContainerSwiftImpl.CommentContainerInnerViewController");

    if (!DYYYGetBool(@"DYYYEnableCommentBlur")) {
        // 未开启毛玻璃时仍支持评论区上半圆角自定义
        for (UIViewController *child in self.childViewControllers) {
            if (innerVCClass && [child isKindOfClass:innerVCClass] && child.isViewLoaded && child.view) {
                DYYYApplyCommentTopCornerRadiusIfNeeded(child.view);
                if (child.view.superview && child.view.superview != self.view &&
                    fabs(child.view.superview.bounds.size.width - child.view.bounds.size.width) <= 4.0) {
                    DYYYApplyCommentTopCornerRadiusIfNeeded(child.view.superview);
                }
            }
        }
        return;
    }

    float userTransparency = [[[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYCommentBlurTransparent"] floatValue];
    if (userTransparency <= 0 || userTransparency > 1) {
        userTransparency = 0.85f;
    }

    // 41.7.0 适配：同步清理外层容器及子评论列表背景，并将毛玻璃应用到内层主面板
    self.view.backgroundColor = [UIColor clearColor];
    for (UIViewController *child in self.childViewControllers) {
        if (innerVCClass && [child isKindOfClass:innerVCClass] && child.view) {
            [DYYYUtils clearCommentPanelBackgroundsInView:child.view blurViewTag:999];
            [DYYYUtils applyBlurEffectToView:child.view transparency:userTransparency blurViewTag:999];
            DYYYApplyCommentTopCornerRadiusIfNeeded(child.view);
            if (child.view.superview && child.view.superview != self.view &&
                fabs(child.view.superview.bounds.size.width - child.view.bounds.size.width) <= 4.0) {
                DYYYApplyCommentTopCornerRadiusIfNeeded(child.view.superview);
            }
        } else if (child.view) {
            [DYYYUtils clearCommentPanelBackgroundsInView:child.view blurViewTag:999];
        }
    }

    Class containerViewClass = NSClassFromString(@"AWECommentInputViewSwiftImpl.CommentInputContainerView");
    NSArray<UIView *> *containerViews = [DYYYUtils findAllSubviewsOfClass:containerViewClass inContainer:self.view];
    for (UIView *containerView in containerViews) {
        [DYYYUtils styleCommentInputContainerForBlur:containerView];
    }

    Class middleContainerClass = NSClassFromString(@"AWECommentInputViewSwiftImpl.CommentInputViewMiddleContainer");
    NSArray<UIView *> *middleContainers = [DYYYUtils findAllSubviewsOfClass:middleContainerClass inContainer:self.view];
    for (UIView *middleContainer in middleContainers) {
        BOOL containsDanmu = NO;
        for (UIView *innerSubviewCheck in middleContainer.subviews) {
            if ([innerSubviewCheck isKindOfClass:[UILabel class]] && [((UILabel *)innerSubviewCheck).text containsString:@"弹幕"]) {
                containsDanmu = YES;
                break;
            }
        }

        if (containsDanmu) {
            UIView *parentView = middleContainer.superview;
            for (UIView *innerSubview in parentView.subviews) {
                if ([innerSubview isKindOfClass:[UIView class]]) {
                    if (innerSubview.subviews.count > 0) {
                        innerSubview.subviews[0].hidden = YES;
                    }

                    UIView *whiteBackgroundView = [[UIView alloc] initWithFrame:innerSubview.bounds];
                    whiteBackgroundView.backgroundColor = [UIColor whiteColor];
                    whiteBackgroundView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                    [innerSubview addSubview:whiteBackgroundView];
                    break;
                }
            }
        } else {
            [DYYYUtils styleCommentInputContainerForBlur:middleContainer];
        }
    }
}

%end

// 开启评论区毛玻璃后滚动区域填满底部并清除背景
%hook AWEListKitMagicCollectionView

- (void)layoutSubviews {
    %orig;

    if (!DYYYGetBool(@"DYYYEnableCommentBlur")) {
        return;
    }

    UICollectionView *collectionView = (UICollectionView *)self;
    UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:collectionView];
    NSString *vcName = vc ? NSStringFromClass([vc class]) : @"";
    if ([vcName containsString:@"Comment"]) {
        collectionView.backgroundColor = [UIColor clearColor];
        collectionView.opaque = NO;
    }

    UIView *superview = collectionView.superview;
    CGRect targetFrame = superview.bounds;
    if (superview == nil || CGSizeEqualToSize(targetFrame.size, CGSizeZero) || CGRectEqualToRect(collectionView.frame, targetFrame)) {
        return;
    }

    collectionView.frame = targetFrame;

    CGFloat commentOffset = 166.0;

    UIEdgeInsets inset = collectionView.contentInset;
    inset.bottom = commentOffset;
    collectionView.contentInset = inset;
    collectionView.scrollIndicatorInsets = inset;
}

%end

%hook UIView

- (id)initWithFrame:(CGRect)frame {
    UIView *view = %orig;
    if (hideButton && hideButton.isElementsHidden) {
        for (NSString *className in targetClassNames) {
            if ([view isKindOfClass:NSClassFromString(className)]) {
                if ([view isKindOfClass:NSClassFromString(@"AWELeftSideBarEntranceView")]) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                      UIViewController *controller = [hideButton findViewController:view];
                      if ([controller isKindOfClass:NSClassFromString(@"AWEFeedContainerViewController")]) {
                          view.alpha = 0.0;
                      }
                    });
                    break;
                }
                view.alpha = 0.0;
                break;
            }
        }
    }
    return view;
}

- (void)setBackgroundColor:(UIColor *)backgroundColor {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
          [self setBackgroundColor:backgroundColor];
        });
        return;
    }

    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:self];
        if (!DYYYIsInDetailVideoPage(vc) &&
            ([vc isKindOfClass:%c(AWEAwemeDetailTableViewController)] ||
             [vc isKindOfClass:%c(AWEAwemeDetailCellViewController)])) {
            %orig([UIColor clearColor]);
            return;
        }
    }

    %orig(backgroundColor);
}

- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        if (self.frame.size.height == originalTabBarHeight && originalTabBarHeight > 0) {
            UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:self];
            if (!DYYYIsInDetailVideoPage(vc) &&
                ([vc isKindOfClass:NSClassFromString(@"AWEMixVideoPanelDetailTableViewController")] || [vc isKindOfClass:NSClassFromString(@"AWECommentInputViewController")] ||
                 [vc isKindOfClass:NSClassFromString(@"AWEAwemeDetailTableViewController")])) {
                self.backgroundColor = [UIColor clearColor];
            }
        }
    }

    if (DYYYGetBool(@"DYYYEnableFullScreen") || DYYYGetBool(@"DYYYEnableCommentBlur")) {
        UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:self];
        if ([vc isKindOfClass:%c(AWEPlayInteractionViewController)] && (DYYYGetBool(@"DYYYEnableCommentBlur") || !DYYYIsInDetailVideoPage(vc))) {
            for (UIView *subview in self.subviews) {
                if ([subview isKindOfClass:[UIView class]] && subview.backgroundColor && CGColorEqualToColor(subview.backgroundColor.CGColor, [UIColor blackColor].CGColor)) {
                    subview.hidden = YES;
                }
            }
        }
    }
}

- (void)setFrame:(CGRect)frame {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
          [self setFrame:frame];
        });
        return;
    }

    BOOL enableBlur = DYYYGetBool(@"DYYYEnableCommentBlur");
    BOOL enableFS = DYYYGetBool(@"DYYYEnableFullScreen");

    UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:self];
    Class DetailVCClass = NSClassFromString(@"AWEMixVideoPanelDetailTableViewController");
    Class PlayVCClass1 = NSClassFromString(@"AWEAwemePlayVideoViewController");
    Class PlayVCClass2 = NSClassFromString(@"AWEDPlayerFeedPlayerViewController");
    Class PlayVCClass3 = NSClassFromString(@"AWEDPlayerViewController_Merge");

    BOOL isDetailVC = (DetailVCClass && [vc isKindOfClass:DetailVCClass]);
    BOOL isPlayVC = ((PlayVCClass1 && [vc isKindOfClass:PlayVCClass1]) ||
                     (PlayVCClass2 && [vc isKindOfClass:PlayVCClass2]) ||
                     (PlayVCClass3 && [vc isKindOfClass:PlayVCClass3]));

    if (isPlayVC && enableBlur) {
        if (frame.origin.x != 0) {
            return;
        }
    }

    if (isPlayVC && enableFS && !DYYYIsInDetailVideoPage(vc)) {
        if (frame.origin.x != 0 && frame.origin.y != 0) {
            %orig(frame);
            return;
        }
        CGRect superF = self.superview.frame;
        if (CGRectGetHeight(superF) > 0 && CGRectGetHeight(frame) > 0 && CGRectGetHeight(frame) < CGRectGetHeight(superF)) {
            CGFloat diff = CGRectGetHeight(superF) - CGRectGetHeight(frame);
            if (fabs(diff - gCurrentTabBarHeight) < 1.0) {
                frame.size.height = CGRectGetHeight(superF);
            }
        }

        %orig(frame);
        return;
    }
    %orig(frame);
}

%new
- (void)dyyy_applyGlobalTransparency {
    if ([NSThread isMainThread]) {
        if (self.window && self.tag != DYYY_IGNORE_GLOBAL_ALPHA_TAG) {
            NSNumber *stored = objc_getAssociatedObject(self, &kDYYYGlobalTransparencyBaseAlphaKey);
            CGFloat baseAlpha = stored ? stored.floatValue : self.alpha;
            if (!stored) {
                objc_setAssociatedObject(self, &kDYYYGlobalTransparencyBaseAlphaKey, @(baseAlpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            CGFloat finalAlpha = baseAlpha;
            if (gGlobalTransparency != kInvalidAlpha && !DYYYHasGlobalTransparencyAncestor(self)) {
                CGFloat clampedAlpha = MIN(MAX(baseAlpha, 0.0), 1.0);
                finalAlpha = clampedAlpha * gGlobalTransparency;
            }
            if (fabs(self.alpha - finalAlpha) >= 0.01) {
                [UIView animateWithDuration:0.2
                                 animations:^{
                                   dyyyGlobalTransparencyMutationDepth++;
                                   self.alpha = finalAlpha;
                                   if (dyyyGlobalTransparencyMutationDepth > 0) {
                                       dyyyGlobalTransparencyMutationDepth--;
                                   }
                                 }];
            }
        }
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
          [self dyyy_applyGlobalTransparency];
        });
    }
}

%end

%hook AWEIMSkylightListView
- (void)setFrame:(CGRect)frame {
    if (DYYYGetBool(@"DYYYHideAvatarList")) {
        CGFloat scale = [UIScreen mainScreen].scale ?: 2.0;
        CGFloat minH = MAX(1.0 / scale, 0.5);
        frame.size.height = minH;
    }
    %orig(frame);
}
%end

%hook AFDPureModePageTapController

- (void)onVideoPlayerViewDoubleClicked:(id)arg1 {
    BOOL isSwitchOn = DYYYGetBool(@"DYYYDisableDoubleTapLike");
    if (!isSwitchOn) {
        %orig;
    }
}

%end

// 41.7.0 适配：兼容检测视频播放交互页右侧栏（含新版 AWEPlayInteractionUserProfilePictureView / OptElement）
static BOOL DYYYHasPlayInteractionRightStack(UIView *rootView) {
    if (!rootView) {
        return NO;
    }
    Class stackClass = NSClassFromString(@"AWEElementStackView");
    Class oldAvatarClass = NSClassFromString(@"AWEPlayInteractionUserAvatarView");
    Class newAvatarPicClass = NSClassFromString(@"AWEPlayInteractionUserProfilePictureView");
    Class newAvatarContainerClass = NSClassFromString(@"AWEPlayInteractionUserProfileContainerView");
    Class feedVideoBtnClass = NSClassFromString(@"AWEFeedVideoButton");

    if ((oldAvatarClass && [DYYYUtils containsSubviewOfClass:oldAvatarClass inContainer:rootView]) ||
        (newAvatarPicClass && [DYYYUtils containsSubviewOfClass:newAvatarPicClass inContainer:rootView]) ||
        (newAvatarContainerClass && [DYYYUtils containsSubviewOfClass:newAvatarContainerClass inContainer:rootView]) ||
        (feedVideoBtnClass && [DYYYUtils containsSubviewOfClass:feedVideoBtnClass inContainer:rootView])) {
        return YES;
    }

    for (UIView *sub in rootView.subviews) {
        if (stackClass && [sub isKindOfClass:stackClass]) {
            if ([sub.accessibilityLabel isEqualToString:@"right"]) {
                return YES;
            }
            for (UIView *child in sub.subviews) {
                if ([child respondsToSelector:@selector(elementClassName)]) {
                    NSString *clsName = [child performSelector:@selector(elementClassName)];
                    if ([clsName isEqualToString:@"AWEPlayInteractionUserAvatarOptElementElement"]) {
                        return YES;
                    }
                }
            }
        }
    }
    return NO;
}

static void DYYYEnsureFloatClearButtonAttached(void) {
    BOOL clearEnabled = DYYYGetBool(@"DYYYEnableFloatClearButton");
    if (!clearEnabled) {
        if (hideButton) {
            if (hideButton.isElementsHidden) {
                [hideButton safeResetState];
            }
            [hideButton removeFromSuperview];
            hideButton = nil;
        }
        return;
    }

    CGFloat buttonSize = [[NSUserDefaults standardUserDefaults] floatForKey:@"DYYYEnableFloatClearButtonSize"] ?: 40.0;
    if (buttonSize <= 0) {
        buttonSize = 40.0;
    }
    if (!hideButton) {
        initTargetClassNames();
        hideButton = [[HideUIButton alloc] initWithFrame:CGRectMake(0, 0, buttonSize, buttonSize)];
        hideButton.alpha = 0.5;
        NSString *savedPositionString = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYHideUIButtonPosition"];
        if (savedPositionString) {
            hideButton.center = CGPointFromString(savedPositionString);
        } else {
            CGFloat screenWidth = [UIScreen mainScreen].bounds.size.width;
            CGFloat screenHeight = [UIScreen mainScreen].bounds.size.height;
            hideButton.center = CGPointMake(screenWidth - buttonSize / 2 - 5, screenHeight / 2);
        }
    } else if (fabs(hideButton.frame.size.width - buttonSize) > 0.5) {
        CGPoint center = hideButton.center;
        hideButton.frame = CGRectMake(0, 0, buttonSize, buttonSize);
        hideButton.center = center;
        hideButton.layer.cornerRadius = buttonSize / 2.0;
    }

    UIWindow *activeWin = [DYYYUtils getActiveWindow];
    if (activeWin) {
        if (![hideButton isDescendantOfView:activeWin]) {
            [activeWin addSubview:hideButton];
        }
        [activeWin bringSubviewToFront:hideButton];
    }
    updateClearButtonVisibility();
}

// 使用弱引用集合准确追踪当前活跃的视频播放交互控制器，并通过真实窗口可见性判断确保悬浮按钮仅在视频播放页显示
static NSHashTable *DYYYActivePlayInteractionVCs(void) {
    static NSHashTable *table = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        table = [NSHashTable weakObjectsHashTable];
    });
    return table;
}

static UIViewController *DYYYTopMostActiveVC(UIWindow *window) {
    UIViewController *vc = window.rootViewController;
    for (int depth = 0; vc && depth < 16; depth++) {
        if (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) {
            vc = vc.presentedViewController;
        } else if ([vc isKindOfClass:[UINavigationController class]]) {
            UIViewController *top = ((UINavigationController *)vc).topViewController;
            if (!top || top == vc) break;
            vc = top;
        } else if ([vc isKindOfClass:[UITabBarController class]]) {
            UIViewController *sel = ((UITabBarController *)vc).selectedViewController;
            if (!sel || sel == vc) break;
            vc = sel;
        } else if ([vc respondsToSelector:@selector(selectedViewController)]) {
            id selObj = [vc performSelector:@selector(selectedViewController)];
            if (![selObj isKindOfClass:[UIViewController class]] || selObj == vc) break;
            vc = (UIViewController *)selObj;
        } else {
            break;
        }
    }
    return vc;
}

static BOOL DYYYIsVCInSubtree(UIViewController *vc, UIViewController *ancestor) {
    if (!vc || !ancestor) {
        return NO;
    }
    UIViewController *cur = vc;
    for (int depth = 0; cur && depth < 20; depth++) {
        if (cur == ancestor) {
            return YES;
        }
        cur = cur.parentViewController;
    }
    return NO;
}

static BOOL DYYYIsPlayInteractionVCVisibleOnScreen(UIViewController *vc, UIWindow *window, UIViewController *topActiveVC) {
    if (!vc || !vc.isViewLoaded || !window) {
        return NO;
    }
    UIView *v = vc.view;
    if (!v || v.window != window || v.hidden || v.alpha <= 0.05) {
        return NO;
    }
    UIView *cur = v.superview;
    while (cur && cur != window) {
        if (cur.hidden || cur.alpha <= 0.05) {
            return NO;
        }
        cur = cur.superview;
    }
    CGRect rectInWindow = [v convertRect:v.bounds toView:window];
    CGRect inter = CGRectIntersection(rectInWindow, window.bounds);
    if (CGRectIsNull(inter) ||
        inter.size.width < window.bounds.size.width * 0.55 ||
        inter.size.height < window.bounds.size.height * 0.55) {
        return NO;
    }
    if (topActiveVC && !DYYYIsVCInSubtree(vc, topActiveVC)) {
        return NO;
    }
    if ([vc respondsToSelector:@selector(isCommentVCShowing)]) {
        if ([(AWEPlayInteractionViewController *)vc isCommentVCShowing]) {
            return NO;
        }
    }
    return YES;
}

static BOOL DYYYHasVisiblePlayInteractionOnScreen(void) {
    UIWindow *window = [DYYYUtils getActiveWindow];
    if (!window) {
        return NO;
    }
    UIViewController *topActiveVC = DYYYTopMostActiveVC(window);
    NSArray *vcs = [DYYYActivePlayInteractionVCs() allObjects];
    for (UIViewController *vc in vcs) {
        if (DYYYIsPlayInteractionVCVisibleOnScreen(vc, window, topActiveVC)) {
            return YES;
        }
    }
    return NO;
}

static void DYYYRefreshAllFloatingButtonsVisibility(void) {
    void (^work)(void) = ^{
        BOOL visible = DYYYHasVisiblePlayInteractionOnScreen();
        dyyyInteractionViewVisible = visible;
        isInPlayInteractionVC = visible;
        updateSpeedButtonVisibility();
        updateClearButtonVisibility();
        updateAutoPlayButtonVisibility();
    };
    if ([NSThread isMainThread]) {
        work();
    } else {
        dispatch_async(dispatch_get_main_queue(), work);
    }
}

static void DYYYScheduleFloatingButtonsVisibilityRefresh(void) {
    if (!speedButton && !hideButton && !autoPlayButton &&
        !isFloatSpeedButtonEnabled && !isFloatAutoPlayButtonEnabled) {
        return;
    }
    DYYYRefreshAllFloatingButtonsVisibility();
    static BOOL delayedPending = NO;
    if (!delayedPending) {
        delayedPending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            delayedPending = NO;
            DYYYRefreshAllFloatingButtonsVisibility();
        });
    }
}

static void DYYYEnsureFloatSpeedButtonAttached(AWEPlayInteractionViewController *interactionVC) {
    isFloatSpeedButtonEnabled = DYYYGetBool(@"DYYYEnableFloatSpeedButton");
    if (!isFloatSpeedButtonEnabled) {
        if (speedButton) {
            speedButton.hidden = YES;
        }
        return;
    }

    speedButtonSize = [[NSUserDefaults standardUserDefaults] floatForKey:@"DYYYSpeedButtonSize"] ?: 36.0;
    if (speedButtonSize <= 0) {
        speedButtonSize = 36.0;
    }
    showSpeedX = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYSpeedButtonShowX"];

    if (speedButton == nil) {
        CGRect screenBounds = [UIScreen mainScreen].bounds;
        CGRect initialFrame = CGRectMake(screenBounds.size.width - speedButtonSize - 12.0, screenBounds.size.height * 0.42 - speedButtonSize / 2.0, speedButtonSize, speedButtonSize);
        speedButton = [[FloatingSpeedButton alloc] initWithFrame:initialFrame];
        speedButton.interactionController = interactionVC;
        updateSpeedButtonUI();
    } else {
        if (speedButton.interactionController == nil || speedButton.interactionController != interactionVC) {
            speedButton.interactionController = interactionVC;
        }
        if (fabs(speedButton.frame.size.width - speedButtonSize) > 0.5) {
            CGPoint center = speedButton.center;
            speedButton.frame = CGRectMake(0, 0, speedButtonSize, speedButtonSize);
            speedButton.center = center;
            speedButton.layer.cornerRadius = speedButtonSize / 2;
        }
        [speedButton loadCustomIcon];
        updateSpeedButtonUI();
    }

    BOOL hideSpeedInClearMode = (hideButton && hideButton.isElementsHidden && DYYYGetBool(@"DYYYHideSpeed"));
    if (!hideSpeedInClearMode) {
        speedButtonForceHidden = NO;
    }

    UIWindow *keyWindow = [DYYYUtils getActiveWindow];
    if (keyWindow) {
        if (![speedButton isDescendantOfView:keyWindow]) {
            [keyWindow addSubview:speedButton];
            [speedButton loadSavedPosition];
            [speedButton resetFadeTimer];
        }
        [keyWindow bringSubviewToFront:speedButton];
    }
    updateSpeedButtonVisibility();
}

%hook AWEPlayInteractionViewController

- (void)onVideoPlayerViewDoubleClicked:(id)arg1 {
    BOOL isSwitchOn = DYYYGetBool(@"DYYYDisableDoubleTapLike");
    if (!isSwitchOn) {
        %orig;
    }
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [DYYYActivePlayInteractionVCs() addObject:self];
    if (![self respondsToSelector:@selector(isCommentVCShowing)] || !self.isCommentVCShowing) {
        dyyyCommentViewVisible = NO;
    }
    DYYYEnsureFloatSpeedButtonAttached(self);
    DYYYEnsureFloatClearButtonAttached();
    DYYYEnsureAutoPlayButtonAttached();
    DYYYScheduleFloatingButtonsVisibilityRefresh();
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [DYYYActivePlayInteractionVCs() addObject:self];
    if (![self respondsToSelector:@selector(isCommentVCShowing)] || !self.isCommentVCShowing) {
        dyyyCommentViewVisible = NO;
    }
    DYYYEnsureFloatSpeedButtonAttached(self);
    DYYYEnsureFloatClearButtonAttached();
    DYYYEnsureAutoPlayButtonAttached();
    DYYYScheduleFloatingButtonsVisibilityRefresh();
}

- (void)viewDidLayoutSubviews {
    %orig;

    if (self.view.window && !self.view.hidden && DYYYHasPlayInteractionRightStack(self.view)) {
        [DYYYActivePlayInteractionVCs() addObject:self];
        DYYYEnsureFloatSpeedButtonAttached(self);
        DYYYEnsureFloatClearButtonAttached();
        DYYYEnsureAutoPlayButtonAttached();
        DYYYRefreshAllFloatingButtonsVisibility();
    }

    UIWindow *keyWindow = [DYYYUtils getActiveWindow];
    if (keyWindow && keyWindow.safeAreaInsets.bottom == 0) {
        return;
    }

    if (!DYYYGetBool(@"DYYYEnableFullScreen")) {
        return;
    }

    // 41.7.0 修复：私聊分享视频、作者主页视频及详情页均无首页底栏，严禁减去底栏高度导致整体抬高或错位
    if (DYYYIsInDetailVideoPage(self)) {
        return;
    }

    UIViewController *directParentVC = self.parentViewController;
    UIViewController *parentVC = directParentVC;
    int maxIterations = 3;
    int count = 0;

    while (parentVC && count < maxIterations) {
        if ([parentVC isKindOfClass:%c(AFDPlayRemoteFeedTableViewController)]) {
            return;
        }
        parentVC = parentVC.parentViewController;
        count++;
    }

    if (!self.view.superview) {
        return;
    }

    // 41.7.0 适配：无首页底栏的模态视频页（如限时日常 Story25 全屏浏览页）及本身未撑满屏幕的父容器，严禁再扣减首页底栏高度导致文案大幅抬高
    CGFloat screenHeight = [UIScreen mainScreen].bounds.size.height;
    CGFloat superviewHeight = self.view.superview.frame.size.height;
    if (self.view.window && !self.tabBarController) {
        return;
    }
    if (screenHeight > 0.0 && superviewHeight < screenHeight - 20.0) {
        return;
    }

    CGRect frame = self.view.frame;
    CGFloat screenWidth = [UIScreen mainScreen].bounds.size.width;

    if (frame.size.width != screenWidth && frame.size.height < superviewHeight) {
        return;
    }

    NSString *currentReferString = self.referString;

    BOOL useFullHeight = [currentReferString isEqualToString:@"general_search"] || [currentReferString isEqualToString:@"search_result"] || [currentReferString isEqualToString:@"search_ecommerce"] ||
                         [currentReferString isEqualToString:@"close_friends_moment"] || [currentReferString isEqualToString:@"offline_mode"] || [currentReferString isEqualToString:@"challenge"] ||
                         [currentReferString isEqualToString:@"general_search_scan"] || currentReferString == nil;

    if (!useFullHeight && [currentReferString isEqualToString:@"co_play_watch"]) {
        Class richContentVCClass = NSClassFromString(@"AWEMultiContentImpl.RichContentNewListViewController")
                                       ?: NSClassFromString(@"AWEFriendsImpl.RichContentNewListViewController");
        if (richContentVCClass && [directParentVC isKindOfClass:richContentVCClass]) {
            useFullHeight = YES;
        }
    }

    if (useFullHeight) {
        frame.size.height = superviewHeight;
    } else {
        frame.size.height = superviewHeight - gCurrentTabBarHeight;
    }

    if (fabs(frame.size.height - self.view.frame.size.height) > 0.5) {
        self.view.frame = frame;
    }
    // 同步刷新横屏视频「全屏观看」按钮纵向补偿，避免首页全屏后按钮上移遮挡画面
    Class landscapeEntryCls = %c(AWELandscapeFeedEntryView);
    if (landscapeEntryCls) {
        UIView *entry = [DYYYUtils findSubviewOfClass:landscapeEntryCls inContainer:self.view];
        if (entry) {
            [entry setNeedsLayout];
        }
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    [DYYYActivePlayInteractionVCs() removeObject:self];
    DYYYScheduleFloatingButtonsVisibilityRefresh();
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    [DYYYActivePlayInteractionVCs() removeObject:self];
    if (!DYYYHasVisiblePlayInteractionOnScreen()) {
        dyyyCommentViewVisible = [self respondsToSelector:@selector(isCommentVCShowing)] ? self.isCommentVCShowing : NO;
    }
    DYYYScheduleFloatingButtonsVisibilityRefresh();
}

%new
- (void)speedButtonTapped:(UIButton *)sender {
    [(FloatingSpeedButton *)sender resetFadeTimer];
    NSArray *speeds = getSpeedOptions();
    if (speeds.count == 0)
        return;

    NSInteger currentIndex = getCurrentSpeedIndex();
    NSInteger newIndex = (currentIndex + 1) % speeds.count;

    setCurrentSpeedIndex(newIndex);

    float newSpeed = [speeds[newIndex] floatValue];

    NSString *formattedSpeed;
    if (fmodf(newSpeed, 1.0) == 0) {
        formattedSpeed = [NSString stringWithFormat:@"%.0f", newSpeed];
    } else if (fmodf(newSpeed * 10, 1.0) == 0) {
        formattedSpeed = [NSString stringWithFormat:@"%.1f", newSpeed];
    } else {
        formattedSpeed = [NSString stringWithFormat:@"%.2f", newSpeed];
    }

    if (showSpeedX) {
        formattedSpeed = [formattedSpeed stringByAppendingString:@"x"];
    }

    [sender setTitle:formattedSpeed forState:UIControlStateNormal];

    [UIView animateWithDuration:0.1
        delay:0
        options:UIViewAnimationOptionCurveEaseOut
        animations:^{
          sender.transform = CGAffineTransformMakeScale(1.1, 1.1);
        }
        completion:^(BOOL finished) {
          [UIView animateWithDuration:0.1
                                delay:0
                              options:UIViewAnimationOptionCurveEaseIn
                           animations:^{
                             sender.transform = CGAffineTransformIdentity;
                           }
                           completion:nil];
        }];

    BOOL speedApplied = NO;

    UIWindow *win = [DYYYUtils getActiveWindow];
    UIViewController *rootVC = win.rootViewController;
    while (rootVC && rootVC.presentedViewController) {
        rootVC = rootVC.presentedViewController;
    }

    NSArray *viewControllers = rootVC ? findViewControllersInHierarchy(rootVC) : @[];

    for (UIViewController *vc in viewControllers) {
        if ([vc isKindOfClass:%c(AWEAwemePlayVideoViewController)]) {
            [(AWEAwemePlayVideoViewController *)vc setVideoControllerPlaybackRate:newSpeed];
            speedApplied = YES;
        }
        if ([vc isKindOfClass:%c(AWEDPlayerFeedPlayerViewController)]) {
            [(AWEDPlayerFeedPlayerViewController *)vc setVideoControllerPlaybackRate:newSpeed];
            speedApplied = YES;
        }
        if ([vc isKindOfClass:objc_getClass("AWEDPlayerViewController_Merge")]) {
            [(AWEAwemePlayVideoViewController *)vc setVideoControllerPlaybackRate:newSpeed];
            speedApplied = YES;
        }
    }

    if (!speedApplied) {
        [DYYYUtils showToast:@"无法找到视频控制器"];
    }
}

%new
- (void)buttonTouchDown:(UIButton *)sender {
    [UIView animateWithDuration:0.1
                     animations:^{
                       sender.alpha = 0.7;
                       sender.transform = CGAffineTransformMakeScale(0.95, 0.95);
                     }];
}

%new
- (void)buttonTouchUp:(UIButton *)sender {
    [UIView animateWithDuration:0.1
                     animations:^{
                       sender.alpha = 1.0;
                       sender.transform = CGAffineTransformIdentity;
                     }];
}

%end

%hook AWEAwemePlayVideoViewController

- (BOOL)play {
    if (DYYYShouldBlockAutoPlayForLockedPlayer(self)) {
        return NO;
    }
    return %orig;
}

- (void)playOrResumeVideo:(long long)video {
    if (DYYYShouldBlockAutoPlayForLockedPlayer(self)) {
        return;
    }
    %orig(video);
}

- (void)playWithAnimation {
    if (DYYYShouldBlockAutoPlayForLockedPlayer(self)) {
        return;
    }
    %orig;
}

- (void)setIsAutoPlay:(BOOL)arg0 {
    %orig(arg0);
    if (!DYYYShouldHandleSpeedFeatures()) {
        return;
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      if ([[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYUserAgreementAccepted"]) {
          float defaultSpeed = [[NSUserDefaults standardUserDefaults] floatForKey:@"DYYYDefaultSpeed"];
          if (defaultSpeed > 0 && defaultSpeed != 1) {
              dispatch_async(dispatch_get_main_queue(), ^{
                [self setVideoControllerPlaybackRate:defaultSpeed];
              });
          }
      }
      float speed = getCurrentSpeed();
      if (speed != 1.0) {
          dispatch_async(dispatch_get_main_queue(), ^{
            [self adjustPlaybackSpeed:speed];
          });
      }
    });
}

- (void)prepareForDisplay {
    DYYYReleaseCommentPauseLockIfRecycled(self);
    %orig;
    if (!DYYYShouldHandleSpeedFeatures()) {
        return;
    }

    BOOL autoRestoreSpeed = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYAutoRestoreSpeed"];
    if (autoRestoreSpeed) {
        setCurrentSpeedIndex(0);
    }
    float speed = getCurrentSpeed();
    if (speed != 1.0) {
        [self adjustPlaybackSpeed:speed];
    }
    updateSpeedButtonUI();
}

%new
- (void)adjustPlaybackSpeed:(float)speed {
    [self setVideoControllerPlaybackRate:speed];
}

%end

%hook AWEDPlayerFeedPlayerViewController

- (BOOL)play {
    if (DYYYShouldBlockAutoPlayForLockedPlayer(self)) {
        return NO;
    }
    return %orig;
}

- (void)playOrResumeVideo:(long long)video {
    if (DYYYShouldBlockAutoPlayForLockedPlayer(self)) {
        return;
    }
    %orig(video);
}

- (void)playWithAnimation {
    if (DYYYShouldBlockAutoPlayForLockedPlayer(self)) {
        return;
    }
    %orig;
}

- (void)viewDidLayoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYEnableFullScreen") && !DYYYIsInDetailVideoPage(self)) {
        UIView *contentView = self.contentView;
        if (contentView && contentView.superview) {
            CGRect frame = contentView.frame;
            CGFloat parentHeight = contentView.superview.frame.size.height;

            if (frame.size.height == parentHeight - gCurrentTabBarHeight) {
                frame.size.height = parentHeight;
                contentView.frame = frame;
            } else if (frame.size.height == parentHeight - (gCurrentTabBarHeight * 2)) {
                frame.size.height = parentHeight - gCurrentTabBarHeight;
                contentView.frame = frame;
            }
        }
    }
}

- (void)setIsAutoPlay:(BOOL)arg0 {
    %orig(arg0);
    if (!DYYYShouldHandleSpeedFeatures()) {
        return;
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      if ([[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYUserAgreementAccepted"]) {
          float defaultSpeed = [[NSUserDefaults standardUserDefaults] floatForKey:@"DYYYDefaultSpeed"];
          if (defaultSpeed > 0 && defaultSpeed != 1) {
              dispatch_async(dispatch_get_main_queue(), ^{
                [self setVideoControllerPlaybackRate:defaultSpeed];
              });
          }
      }
      float speed = getCurrentSpeed();
      if (speed != 1.0) {
          dispatch_async(dispatch_get_main_queue(), ^{
            [self adjustPlaybackSpeed:speed];
          });
      }
    });
}

- (void)prepareForDisplay {
    DYYYReleaseCommentPauseLockIfRecycled(self);
    %orig;
    if (!DYYYShouldHandleSpeedFeatures()) {
        return;
    }
    BOOL autoRestoreSpeed = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYAutoRestoreSpeed"];
    if (autoRestoreSpeed) {
        setCurrentSpeedIndex(0);
    }
    float speed = getCurrentSpeed();
    if (speed != 1.0) {
        [self adjustPlaybackSpeed:speed];
    }
    updateSpeedButtonUI();
}

%new
- (void)adjustPlaybackSpeed:(float)speed {
    [self setVideoControllerPlaybackRate:speed];
}

%end

%hook AWEDPlayerViewController_Merge

- (BOOL)play {
    if (DYYYShouldBlockAutoPlayForLockedPlayer(self)) {
        return NO;
    }
    return %orig;
}

- (void)playOrResumeVideo:(long long)video {
    if (DYYYShouldBlockAutoPlayForLockedPlayer(self)) {
        return;
    }
    %orig(video);
}

- (void)playWithAnimation {
    if (DYYYShouldBlockAutoPlayForLockedPlayer(self)) {
        return;
    }
    %orig;
}

- (BOOL)feed_play {
    if (DYYYShouldBlockAutoPlayForLockedPlayer(self)) {
        return NO;
    }
    return %orig;
}

- (void)feed_playOrResumeVideo:(long long)video {
    if (DYYYShouldBlockAutoPlayForLockedPlayer(self)) {
        return;
    }
    %orig(video);
}

- (void)feed_playWithAnimation {
    if (DYYYShouldBlockAutoPlayForLockedPlayer(self)) {
        return;
    }
    %orig;
}

- (void)viewDidLayoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYEnableFullScreen") && !DYYYIsInDetailVideoPage(self)) {
        UIView *contentView = self.contentView;
        if (contentView && contentView.superview) {
            CGRect frame = contentView.frame;
            CGFloat parentHeight = contentView.superview.frame.size.height;

            if (frame.size.height == parentHeight - gCurrentTabBarHeight) {
                frame.size.height = parentHeight;
                contentView.frame = frame;
            } else if (frame.size.height == parentHeight - (gCurrentTabBarHeight * 2)) {
                frame.size.height = parentHeight - gCurrentTabBarHeight;
                contentView.frame = frame;
            }
        }
    }
}

- (void)setIsAutoPlay:(BOOL)arg0 {
    %orig(arg0);
    if (!DYYYShouldHandleSpeedFeatures()) {
        return;
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      if ([[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYUserAgreementAccepted"]) {
          float defaultSpeed = [[NSUserDefaults standardUserDefaults] floatForKey:@"DYYYDefaultSpeed"];
          if (defaultSpeed > 0 && defaultSpeed != 1) {
              dispatch_async(dispatch_get_main_queue(), ^{
                [self setVideoControllerPlaybackRate:defaultSpeed];
              });
          }
      }
      float speed = getCurrentSpeed();
      if (speed != 1.0) {
          dispatch_async(dispatch_get_main_queue(), ^{
            [self adjustPlaybackSpeed:speed];
          });
      }
    });
}

- (void)prepareForDisplay {
    DYYYReleaseCommentPauseLockIfRecycled(self);
    %orig;
    if (!DYYYShouldHandleSpeedFeatures()) {
        return;
    }
    BOOL autoRestoreSpeed = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYAutoRestoreSpeed"];
    if (autoRestoreSpeed) {
        setCurrentSpeedIndex(0);
    }
    float speed = getCurrentSpeed();
    if (speed != 1.0) {
        [self adjustPlaybackSpeed:speed];
    }
    updateSpeedButtonUI();
}

%new
- (void)adjustPlaybackSpeed:(float)speed {
    [self setVideoControllerPlaybackRate:speed];
}

%end

static BOOL DYYYIsInHomeLiveTab(UIViewController *vc) {
    if (!vc) {
        return NO;
    }
    Class liveTabCls = %c(AWEFeedLiveTabViewController);
    Class livePreStreamCls = %c(AWELiveTabPreStreamViewController);
    Class liveMultiTabCls = %c(AWEFeedLiveMultiTabPreviewStreamViewController);
    UIViewController *cur = vc;
    for (int depth = 0; cur && depth < 12; depth++) {
        if ((liveTabCls && [cur isKindOfClass:liveTabCls]) ||
            (livePreStreamCls && [cur isKindOfClass:livePreStreamCls]) ||
            (liveMultiTabCls && [cur isKindOfClass:liveMultiTabCls])) {
            return YES;
        }
        cur = cur.parentViewController;
    }
    return NO;
}

static void DYYYStretchFullScreenChildViewIfNeeded(UIView *view, CGFloat targetHeight) {
    if (!view || targetHeight <= 0.0) {
        return;
    }
    CGRect f = view.frame;
    if (fabs(f.origin.y) <= 1.0 && f.size.height > 0.0 && f.size.height < targetHeight - 0.5 && f.size.height >= targetHeight - 160.0) {
        f.size.height = targetHeight;
        view.frame = f;
    }
}

static void DYYYApplyLiveTabFullScreenLayout(AWEFeedLiveTabViewController *vc) {
    if (!vc || !DYYYGetBool(@"DYYYEnableFullScreen") || !vc.isViewLoaded || !vc.view) {
        return;
    }
    CGFloat screenH = [UIScreen mainScreen].bounds.size.height;
    if (screenH <= 0.0) {
        return;
    }
    // 防止进入顶部直播页瞬间底部透出上一标签页视频画面，同时向上修正外层被截短 83pt 的容器
    vc.view.backgroundColor = [UIColor blackColor];
    UIView *sup = vc.view.superview;
    if (sup && fabs(sup.frame.origin.y) <= 1.0) {
        DYYYStretchFullScreenChildViewIfNeeded(sup, screenH);
    }
    DYYYStretchFullScreenChildViewIfNeeded(vc.view, screenH);

    CGFloat targetH = vc.view.bounds.size.height;
    if (targetH >= screenH - 1.0) {
        if ([vc respondsToSelector:@selector(multiTabBackgroundView)] && vc.multiTabBackgroundView) {
            DYYYStretchFullScreenChildViewIfNeeded(vc.multiTabBackgroundView, targetH);
        }
        if ([vc respondsToSelector:@selector(portalContainerView)] && vc.portalContainerView) {
            DYYYStretchFullScreenChildViewIfNeeded(vc.portalContainerView, targetH);
        }
        if ([vc respondsToSelector:@selector(multiTabPreViewVC)] && vc.multiTabPreViewVC && vc.multiTabPreViewVC.isViewLoaded) {
            DYYYStretchFullScreenChildViewIfNeeded(vc.multiTabPreViewVC.view, targetH);
        }
    }
}

%hook AWEFeedLiveTabViewController

- (double)containerBottomPadding {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return 0.0;
    }
    return %orig;
}

- (double)containerSafeBottomPadding {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        return 0.0;
    }
    return %orig;
}

- (void)viewDidLoad {
    %orig;
    DYYYApplyLiveTabFullScreenLayout(self);
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    DYYYApplyLiveTabFullScreenLayout(self);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    DYYYApplyLiveTabFullScreenLayout(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    DYYYApplyLiveTabFullScreenLayout(self);
}

- (void)loadMultiTab {
    %orig;
    DYYYApplyLiveTabFullScreenLayout(self);
}

- (void)layoutMultiTab {
    %orig;
    DYYYApplyLiveTabFullScreenLayout(self);
}

%end

%hook AWEFeedLiveMultiTabPreviewStreamViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if (!DYYYGetBool(@"DYYYEnableFullScreen") || !self.isViewLoaded || !self.view) {
        return;
    }
    CGFloat screenH = [UIScreen mainScreen].bounds.size.height;
    DYYYStretchFullScreenChildViewIfNeeded(self.view, screenH);
    if ([self respondsToSelector:@selector(multiTabSlidingView)] && self.multiTabSlidingView) {
        DYYYStretchFullScreenChildViewIfNeeded(self.multiTabSlidingView, self.view.bounds.size.height);
    }
}

- (void)viewDidLayoutSubviews {
    %orig;
    if (!DYYYGetBool(@"DYYYEnableFullScreen") || !self.isViewLoaded || !self.view) {
        return;
    }
    CGFloat screenH = [UIScreen mainScreen].bounds.size.height;
    DYYYStretchFullScreenChildViewIfNeeded(self.view, screenH);
    if ([self respondsToSelector:@selector(multiTabSlidingView)] && self.multiTabSlidingView) {
        DYYYStretchFullScreenChildViewIfNeeded(self.multiTabSlidingView, self.view.bounds.size.height);
    }
}

%end

%hook AWELiveTabPreStreamViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if (!DYYYGetBool(@"DYYYEnableFullScreen") || !self.isViewLoaded || !self.view) {
        return;
    }
    CGFloat screenH = [UIScreen mainScreen].bounds.size.height;
    DYYYStretchFullScreenChildViewIfNeeded(self.view, screenH);
    if ([self respondsToSelector:@selector(feedTableViewController)] && self.feedTableViewController && self.feedTableViewController.isViewLoaded) {
        DYYYStretchFullScreenChildViewIfNeeded(self.feedTableViewController.view, self.view.bounds.size.height);
    }
}

- (void)viewDidLayoutSubviews {
    %orig;
    if (!DYYYGetBool(@"DYYYEnableFullScreen") || !self.isViewLoaded || !self.view) {
        return;
    }
    CGFloat screenH = [UIScreen mainScreen].bounds.size.height;
    DYYYStretchFullScreenChildViewIfNeeded(self.view, screenH);
    if ([self respondsToSelector:@selector(feedTableViewController)] && self.feedTableViewController && self.feedTableViewController.isViewLoaded) {
        DYYYStretchFullScreenChildViewIfNeeded(self.feedTableViewController.view, self.view.bounds.size.height);
    }
}

%end

static BOOL DYYYIsPortraitScreenAndView(UIViewController *vc) {
    CGSize screenSize = [UIScreen mainScreen].bounds.size;
    if (screenSize.height <= screenSize.width) {
        return NO;
    }
    if (vc && vc.isViewLoaded && vc.view) {
        CGSize viewSize = vc.view.bounds.size;
        if (viewSize.width > 0.0 && viewSize.height > 0.0 && viewSize.width > viewSize.height) {
            return NO;
        }
    }
    return YES;
}

static void DYYYRestoreFullScreenFeedTableIfNeeded(AWEFeedTableViewController *feedVC) {
    if (!feedVC || !DYYYGetBool(@"DYYYEnableFullScreen") || DYYYIsInDetailVideoPage(feedVC)) {
        return;
    }
    if (!DYYYIsPortraitScreenAndView(feedVC)) {
        return;
    }
    CGFloat screenH = [UIScreen mainScreen].bounds.size.height;
    if (screenH <= 0.0 || ![feedVC respondsToSelector:@selector(tableView)]) {
        return;
    }
    UITableView *tv = feedVC.tableView;
    if (![tv isKindOfClass:[UITableView class]] || !tv.window) {
        return;
    }
    BOOL frameChanged = NO;
    if (fabs(tv.frame.origin.y) <= 1.0 && tv.frame.size.height > 0.0 && tv.frame.size.height < screenH - 0.5 && tv.frame.size.height >= screenH - 160.0) {
        CGRect f = tv.frame;
        f.size.height = screenH;
        tv.frame = f;
        frameChanged = YES;
    }
    BOOL cellHeightShort = NO;
    NSIndexPath *topIndex = nil;
    for (UITableViewCell *cell in tv.visibleCells) {
        if (cell.frame.size.height > 0.0 && cell.frame.size.height < screenH - 1.0 && cell.frame.size.height >= screenH - 160.0) {
            cellHeightShort = YES;
            topIndex = [tv indexPathForCell:cell];
            break;
        }
    }
    if (frameChanged || cellHeightShort) {
        [tv beginUpdates];
        [tv endUpdates];
        if (topIndex) {
            CGFloat targetY = topIndex.row * screenH;
            if (fabs(tv.contentOffset.y - targetY) > 1.0 && targetY >= 0.0) {
                [tv setContentOffset:CGPointMake(tv.contentOffset.x, targetY) animated:NO];
            }
        }
    }
}

// 41.7.0 适配：首页全屏下统一修正非详情 AWEFeedTableViewController 的竖屏行高与底距，
// 同时解决：1）顶部「直播」页首次加载露出下一条直播间；2）横屏直播间返回竖屏刷视频错位
%hook AWEFeedTableViewController

- (double)tableViewBottomInsetForAllPlatform {
    if (DYYYGetBool(@"DYYYEnableFullScreen") && !DYYYIsInDetailVideoPage(self) && DYYYIsPortraitScreenAndView(self)) {
        return 0.0;
    }
    return %orig;
}

- (double)cellHeight {
    if (DYYYGetBool(@"DYYYEnableFullScreen") && !DYYYIsInDetailVideoPage(self) && DYYYIsPortraitScreenAndView(self)) {
        CGFloat screenH = [UIScreen mainScreen].bounds.size.height;
        if (screenH > 0.0) {
            return screenH;
        }
    }
    return %orig;
}

- (double)tableView:(id)tableView heightForRowAtIndexPath:(id)indexPath {
    if (DYYYGetBool(@"DYYYEnableFullScreen") && !DYYYIsInDetailVideoPage(self) && DYYYIsPortraitScreenAndView(self)) {
        CGFloat screenH = [UIScreen mainScreen].bounds.size.height;
        if (screenH > 0.0) {
            return screenH;
        }
    }
    return %orig;
}

- (double)smartSlidePageSnapCellHeightForIndex:(long long)index {
    if (DYYYGetBool(@"DYYYEnableFullScreen") && !DYYYIsInDetailVideoPage(self) && DYYYIsPortraitScreenAndView(self)) {
        CGFloat screenH = [UIScreen mainScreen].bounds.size.height;
        if (screenH > 0.0) {
            return screenH;
        }
    }
    return %orig;
}

- (void)applyTableViewLayoutForAllPlatform {
    %orig;
    DYYYRestoreFullScreenFeedTableIfNeeded(self);
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    DYYYRestoreFullScreenFeedTableIfNeeded(self);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    DYYYRestoreFullScreenFeedTableIfNeeded(self);
    __weak AWEFeedTableViewController *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        DYYYRestoreFullScreenFeedTableIfNeeded(weakSelf);
    });
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    %orig(size, coordinator);
    if (size.height > size.width && DYYYGetBool(@"DYYYEnableFullScreen") && !DYYYIsInDetailVideoPage(self)) {
        __weak AWEFeedTableViewController *weakSelf = self;
        if (coordinator) {
            [coordinator animateAlongsideTransition:nil
                                         completion:^(__unused id<UIViewControllerTransitionCoordinatorContext> ctx) {
                DYYYRestoreFullScreenFeedTableIfNeeded(weakSelf);
            }];
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                DYYYRestoreFullScreenFeedTableIfNeeded(weakSelf);
            });
        }
    }
}

%end

%hook AWELiveNewPreStreamViewController

- (void)viewDidLayoutSubviews {
    %orig;
    if (!DYYYGetBool(@"DYYYEnableFullScreen") || !self.isViewLoaded || !self.view) {
        return;
    }
    if (!DYYYIsInDetailVideoPage(self) && DYYYIsInHomeLiveTab(self)) {
        CGFloat screenH = [UIScreen mainScreen].bounds.size.height;
        DYYYStretchFullScreenChildViewIfNeeded(self.view, screenH);
        if ([self respondsToSelector:@selector(streamView)] && self.streamView) {
            DYYYStretchFullScreenChildViewIfNeeded(self.streamView, self.view.bounds.size.height);
        }
    }
}

%end

%hook AWEFeedTableView

- (void)setFrame:(CGRect)frame {
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        CGSize screenSize = [UIScreen mainScreen].bounds.size;
        if (screenSize.height > screenSize.width) {
            UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:self];
            if (vc && !DYYYIsInDetailVideoPage(vc)) {
                CGFloat screenH = screenSize.height;
                if (fabs(frame.origin.y) <= 1.0 && frame.size.height > 0.0 && frame.size.height < screenH - 0.5 && frame.size.height >= screenH - 160.0) {
                    frame.size.height = screenH;
                }
            }
        }
    }
    %orig(frame);
}

- (void)layoutSubviews {
    %orig;

    UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:self];
    if (DYYYIsInDetailVideoPage(vc)) {
        return;
    }

    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        CGSize screenSize = [UIScreen mainScreen].bounds.size;
        if (screenSize.height <= screenSize.width) {
            return;
        }
        CGFloat targetH = self.superview ? self.superview.frame.size.height : 0.0;
        if (screenSize.height > targetH && targetH >= screenSize.height - 160.0) {
            targetH = screenSize.height;
        }
        if (targetH > 0.0 && fabs(self.frame.size.height - targetH) > 0.5) {
            CGRect frame = self.frame;
            frame.size.height = targetH;
            self.frame = frame;
        }
    } else if (gCurrentTabBarHeight > 0) {
        UIWindow *keyWindow = [DYYYUtils getActiveWindow];
        if (keyWindow && keyWindow.safeAreaInsets.bottom == 0) {
            return;
        }

        CGRect frame = self.frame;
        frame.size.height = self.superview.frame.size.height - gCurrentTabBarHeight;
        self.frame = frame;
    }
}
%end

%hook AWEFeedTableViewCell
- (void)prepareForReuse {
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
    %orig;
}

- (void)layoutSubviews {
    %orig;
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
}
%end

%hook AWEFeedViewCell
- (void)prepareForReuse {
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
    %orig;
}

- (void)layoutSubviews {
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
    %orig;
}

- (void)setModel:(id)model {
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
    %orig;
}

// 41.7.0 适配：AWEFeedViewCell 使用 configWithModel:/configureWithModel: 替代 setModel:
- (void)configWithModel:(id)model {
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
    %orig;
}

- (void)configureWithModel:(id)model {
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
    %orig;
}
%end

%hook UIViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    isAppInTransition = YES;
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
    DYYYScheduleFloatingButtonsVisibilityRefresh();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      isAppInTransition = NO;
    });
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    DYYYScheduleFloatingButtonsVisibilityRefresh();
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    isAppInTransition = YES;
    DYYYScheduleFloatingButtonsVisibilityRefresh();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      isAppInTransition = NO;
    });
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    DYYYScheduleFloatingButtonsVisibilityRefresh();
}
%end

%hook AFDPureModePageContainerViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    isPureViewVisible = YES;
    DYYYRefreshAllFloatingButtonsVisibility();
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    isPureViewVisible = NO;
    DYYYRefreshAllFloatingButtonsVisibility();
}
%end

%hook AWEFeedContainerViewController
- (void)aweme:(id)arg1 currentIndexWillChange:(NSInteger)arg2 {
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
    %orig;
}

- (void)aweme:(id)arg1 currentIndexDidChange:(NSInteger)arg2 {
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
    %orig;
}

// 41.7.0 适配：切换频道回调方法
- (void)slidingViewController:(id)controller willFinishTransitionFromPreviousIndex:(long long)previousIndex currentIndex:(long long)currentIndex transitionInfo:(id)info {
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
    %orig;
}

- (void)slidingViewController:(id)controller didFinishTransitionFromPreviousIndex:(long long)previousIndex currentIndex:(long long)currentIndex {
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
    %orig;
}

- (void)viewWillLayoutSubviews {
    %orig;
    if (hideButton && hideButton.isElementsHidden) {
        [hideButton hideUIElements];
    }
}
%end

static id dyyyWindowKeyObserverToken = nil;
static id dyyyDidBecomeActiveToken = nil;
static id dyyyWillResignActiveToken = nil;
static id dyyyKeyboardWillShowToken = nil;
static void *DYYYGlobalTransparencyContext = &DYYYGlobalTransparencyContext;

static void DYYYRemoveAppLifecycleObservers(void) {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    if (dyyyWindowKeyObserverToken) {
        [center removeObserver:dyyyWindowKeyObserverToken];
        dyyyWindowKeyObserverToken = nil;
    }
    if (dyyyDidBecomeActiveToken) {
        [center removeObserver:dyyyDidBecomeActiveToken];
        dyyyDidBecomeActiveToken = nil;
    }
    if (dyyyWillResignActiveToken) {
        [center removeObserver:dyyyWillResignActiveToken];
        dyyyWillResignActiveToken = nil;
    }
}

static void DYYYRemoveKeyboardObserver(void) {
    if (dyyyKeyboardWillShowToken) {
        [[NSNotificationCenter defaultCenter] removeObserver:dyyyKeyboardWillShowToken];
        dyyyKeyboardWillShowToken = nil;
    }
}

%hook AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    BOOL result = %orig;
    initTargetClassNames();

    updateGlobalTransparencyCache();

    [[NSUserDefaults standardUserDefaults] addObserver:(NSObject *)self forKeyPath:kDYYYGlobalTransparencyKey options:NSKeyValueObservingOptionNew context:DYYYGlobalTransparencyContext];

    BOOL isEnabled = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYEnableFloatClearButton"];
    if (isEnabled) {
        if (hideButton) {
            [hideButton removeFromSuperview];
            hideButton = nil;
        }

        CGFloat buttonSize = [[NSUserDefaults standardUserDefaults] floatForKey:@"DYYYEnableFloatClearButtonSize"] ?: 40.0;
        hideButton = [[HideUIButton alloc] initWithFrame:CGRectMake(0, 0, buttonSize, buttonSize)];
        hideButton.alpha = 0.5;

        NSString *savedPositionString = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYHideUIButtonPosition"];
        if (savedPositionString) {
            hideButton.center = CGPointFromString(savedPositionString);
        } else {
            CGFloat screenWidth = [UIScreen mainScreen].bounds.size.width;
            CGFloat screenHeight = [UIScreen mainScreen].bounds.size.height;
            hideButton.center = CGPointMake(screenWidth - buttonSize / 2 - 5, screenHeight / 2);
        }

        hideButton.hidden = NO;
        [getKeyWindow() addSubview:hideButton];
        updateClearButtonVisibility();

        DYYYRemoveAppLifecycleObservers();

        dyyyWindowKeyObserverToken = [[NSNotificationCenter defaultCenter] addObserverForName:UIWindowDidBecomeKeyNotification
                                                                                       object:nil
                                                                                        queue:[NSOperationQueue mainQueue]
                                                                                   usingBlock:^(NSNotification *_Nonnull notification) {
                                                                                     updateClearButtonVisibility();
                                                                                   }];

        dyyyDidBecomeActiveToken = [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                                                     object:nil
                                                                                      queue:[NSOperationQueue mainQueue]
                                                                                 usingBlock:^(NSNotification *_Nonnull notification) {
                                                                                   isAppActive = YES;
                                                                                   updateClearButtonVisibility();
                                                                                 }];

        dyyyWillResignActiveToken = [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationWillResignActiveNotification
                                                                                      object:nil
                                                                                       queue:[NSOperationQueue mainQueue]
                                                                                  usingBlock:^(NSNotification *_Nonnull notification) {
                                                                                    isAppActive = NO;
                                                                                    updateClearButtonVisibility();
                                                                                  }];
    } else {
        DYYYRemoveAppLifecycleObservers();
    }

    return result;
}

- (void)applicationWillTerminate:(UIApplication *)application {
    DYYYRemoveAppLifecycleObservers();
    DYYYRemoveKeyboardObserver();
    %orig;
}

- (void)dealloc {
    DYYYRemoveAppLifecycleObservers();
    DYYYRemoveKeyboardObserver();
    @try {
        [[NSUserDefaults standardUserDefaults] removeObserver:(NSObject *)self forKeyPath:kDYYYGlobalTransparencyKey context:DYYYGlobalTransparencyContext];
    } @catch (NSException *exception) {
        NSLog(@"[DYYY] KVO removeObserver failed: %@", exception);
    } 
    %orig;
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary<NSKeyValueChangeKey, id> *)change context:(void *)context {
    if (context == DYYYGlobalTransparencyContext) {
        dispatch_async(dispatch_get_main_queue(), ^{
          updateGlobalTransparencyCache();
          [[NSNotificationCenter defaultCenter] postNotificationName:kDYYYGlobalTransparencyDidChangeNotification object:nil];
        });
    } else {
        %orig(keyPath, object, change, context);
    }
}

%end

static Class GuideViewClass = nil;
static Class MuteViewClass = nil;
static Class TagViewClass = nil;

// 41.7.0 适配：统一处理信息流直播预览卡片（AWELiveNewPreStreamViewController）的顶层栈布局
// 1. 禁止对嵌套子 IESLiveStackView 重复做 transform（修复左下角文字裂开/整体上漂 -20/-40pt 问题）
// 2. 完整接入界面设置中的「昵称文案缩放」「右侧栏缩放度」「昵称/文案下移距离」与「首页全屏」控制
static void DYYYApplyLivePreStreamStackTransform(UIView *stackView) {
    if (!stackView || !stackView.superview) {
        return;
    }

    // 若外层已有 IESLiveStackView / AWEElementStackView，子栈绝不重复施加 transform
    Class liveStackClass = NSClassFromString(@"IESLiveStackView");
    Class elemStackClass = NSClassFromString(@"AWEElementStackView");
    UIView *ancestor = stackView.superview;
    while (ancestor) {
        if ((liveStackClass && [ancestor isKindOfClass:liveStackClass]) ||
            (elemStackClass && [ancestor isKindOfClass:elemStackClass])) {
            if (!CGAffineTransformIsIdentity(stackView.transform)) {
                stackView.transform = CGAffineTransformIdentity;
            }
            return;
        }
        ancestor = ancestor.superview;
    }

    CGFloat boundsWidth = stackView.bounds.size.width;
    CGFloat boundsHeight = stackView.bounds.size.height;
    if (boundsWidth <= 0.0 || boundsHeight <= 0.0) {
        return;
    }

    CGFloat superWidth = stackView.superview.bounds.size.width;
    CGFloat superHeight = stackView.superview.bounds.size.height;
    // 使用 center + bounds 计算未变换前的几何位置，防止重复 layoutSubviews 时漂移
    CGFloat untransformedCenterX = stackView.center.x;
    CGFloat untransformedMinX = untransformedCenterX - boundsWidth * 0.5;
    CGFloat untransformedMaxY = stackView.center.y + boundsHeight * 0.5;

    Class commonGuideClass = NSClassFromString(@"AWELivePreStreamLiveCommonGuideView");
    Class statusLabelClass = NSClassFromString(@"AWELiveFeedStatusLabel");

    BOOL hasTag = (TagViewClass && [DYYYUtils containsSubviewOfClass:TagViewClass inContainer:stackView]);
    BOOL hasGuide = (GuideViewClass && [DYYYUtils containsSubviewOfClass:GuideViewClass inContainer:stackView]) ||
                    (commonGuideClass && [DYYYUtils containsSubviewOfClass:commonGuideClass inContainer:stackView]) ||
                    (statusLabelClass && [DYYYUtils containsSubviewOfClass:statusLabelClass inContainer:stackView]);
    BOOL hasMute = (MuteViewClass && [DYYYUtils containsSubviewOfClass:MuteViewClass inContainer:stackView]);

    BOOL isLeftBottom = hasTag;
    BOOL isGuide = !isLeftBottom && hasGuide;
    BOOL isRight = !isLeftBottom && !isGuide &&
                   (hasMute || (superWidth > 0.0 && untransformedCenterX > superWidth * 0.65 && boundsWidth < superWidth * 0.45 && untransformedMaxY > superHeight * 0.45));
    if (!isLeftBottom && !isGuide && !isRight && superWidth > 0.0 && superHeight > 0.0 && untransformedMinX < superWidth * 0.35 && untransformedMaxY > superHeight * 0.45) {
        isLeftBottom = YES;
    }

    if (!isGuide && !isRight && !isLeftBottom) {
        if (!CGAffineTransformIsIdentity(stackView.transform)) {
            stackView.transform = CGAffineTransformIdentity;
        }
        return;
    }

    const BOOL shouldShiftUp = DYYYGetBool(@"DYYYEnableFullScreen");
    const CGFloat labelScaleValue = DYYYGetFloat(@"DYYYNicknameScale");
    const CGFloat targetLabelScale = (labelScaleValue > 0.01) ? labelScaleValue : 1.0;
    const CGFloat elementScaleValue = DYYYGetFloat(@"DYYYElementScale");
    const CGFloat targetElementScale = (elementScaleValue > 0.01) ? elementScaleValue : 1.0;

    // 同步界面设置中的「昵称下移距离」与「文案下移距离」（两者均设时取幅度较大值，不重复叠加）
    const CGFloat nickOffset = DYYYGetFloat(@"DYYYNicknameVerticalOffset");
    const CGFloat descOffset = DYYYGetFloat(@"DYYYDescriptionVerticalOffset");
    CGFloat leftVerticalOffset = 0.0;
    if (fabs(nickOffset) >= 0.01 && fabs(descOffset) >= 0.01) {
        leftVerticalOffset = (fabs(descOffset) >= fabs(nickOffset)) ? descOffset : nickOffset;
    } else if (fabs(descOffset) >= 0.01) {
        leftVerticalOffset = descOffset;
    } else if (fabs(nickOffset) >= 0.01) {
        leftVerticalOffset = nickOffset;
    }

    CGFloat currentScale = 1.0;
    CGFloat tx = 0.0;
    CGFloat ty = 0.0;

    if (isGuide) {
        currentScale = targetLabelScale;
        tx = 0.0; // 水平居中
        ty = (boundsHeight - boundsHeight * currentScale) * 0.5 + leftVerticalOffset;
    } else if (isRight) {
        currentScale = targetElementScale;
        tx = (boundsWidth - boundsWidth * currentScale) * 0.5;   // 右对齐
        ty = (boundsHeight - boundsHeight * currentScale) * 0.5; // 底对齐
    } else if (isLeftBottom) {
        currentScale = targetLabelScale;
        tx = -(boundsWidth - boundsWidth * currentScale) * 0.5;                       // 左对齐
        ty = (boundsHeight - boundsHeight * currentScale) * 0.5 + leftVerticalOffset; // 底对齐 + 下移距离
    }

    if (shouldShiftUp && gCurrentTabBarHeight > 0.0) {
        UIWindow *keyWindow = stackView.window ?: [DYYYUtils getActiveWindow];
        BOOL containerReachesScreenBottom = YES;
        if (keyWindow && stackView.superview) {
            CGRect superRectInWin = [stackView.superview convertRect:stackView.superview.bounds toView:keyWindow];
            CGFloat screenH = keyWindow.bounds.size.height;
            if (screenH > 0.0 && CGRectGetMaxY(superRectInWin) > 0.0 && CGRectGetMaxY(superRectInWin) < screenH - 25.0) {
                containerReachesScreenBottom = NO;
            }
        }
        if (containerReachesScreenBottom) {
            CGFloat targetHeight = (keyWindow && keyWindow.safeAreaInsets.bottom == 0)
                                       ? MAX(0.0, gCurrentTabBarHeight - originalTabBarHeight)
                                       : gCurrentTabBarHeight;
            ty -= targetHeight;
        }
    }

    CGAffineTransform targetTransform = CGAffineTransformMake(currentScale, 0, 0, currentScale, tx, ty);
    if (!CGAffineTransformEqualToTransform(stackView.transform, targetTransform)) {
        stackView.transform = targetTransform;
    }
}

%hook AWEElementStackView

- (void)setAlpha:(CGFloat)alpha {
    BOOL isApplyingGlobal = (dyyyGlobalTransparencyMutationDepth > 0);
    if (!isApplyingGlobal) {
        objc_setAssociatedObject(self, &kDYYYGlobalTransparencyBaseAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    // 纯净模式功能（41.7.0 修复：仅作用于首页信息流，不影响私聊/作者页详情视频 + 主线程安全）
    static AWMSafeDispatchTimer *pureModeTimer = nil;
    static int attempts = 0;
    static BOOL pureModeSet = NO;
    UIViewController *stackOwnerVC = [DYYYUtils firstAvailableViewControllerFromView:self];
    if (DYYYGetBool(@"DYYYEnablePure") && !DYYYIsInDetailVideoPage(stackOwnerVC)) {
        %orig(0.0);
        if (pureModeSet) {
            return;
        }
        dispatch_block_t startPureTimer = ^{
          if (pureModeSet) {
              return;
          }
          if (!pureModeTimer) {
              pureModeTimer = [[AWMSafeDispatchTimer alloc] init];
          }
          if (!pureModeTimer.isRunning) {
              attempts = 0;
              __weak AWMSafeDispatchTimer *weakTimer = pureModeTimer;
              [pureModeTimer startWithInterval:0.5
                                        leeway:0.1
                                         queue:dispatch_get_main_queue()
                                       repeats:YES
                                       handler:^{
                                         AWMSafeDispatchTimer *strongTimer = weakTimer;
                                         UIWindow *keyWindow = [DYYYUtils getActiveWindow];
                                         if (keyWindow && keyWindow.rootViewController) {
                                             UIViewController *feedVC = [DYYYUtils findViewControllerOfClass:NSClassFromString(@"AWEFeedTableViewController")
                                                                                            inViewController:keyWindow.rootViewController];
                                             if (feedVC) {
                                                 @try {
                                                     if ([feedVC respondsToSelector:NSSelectorFromString(@"setPureMode:")]) {
                                                         [feedVC setValue:@YES forKey:@"pureMode"];
                                                     }
                                                 } @catch (__unused NSException *exception) {
                                                 }
                                                 pureModeSet = YES;
                                                 [strongTimer cancel];
                                                 pureModeTimer = nil;
                                                 attempts = 0;
                                                 return;
                                             }
                                         }
                                         attempts++;
                                         if (attempts >= 10) {
                                             [strongTimer cancel];
                                             pureModeTimer = nil;
                                             attempts = 0;
                                         }
                                       }];
          }
        };
        if ([NSThread isMainThread]) {
            startPureTimer();
        } else {
            dispatch_async(dispatch_get_main_queue(), startPureTimer);
        }
        return;
    }

    // 清理纯净模式的残留状态
    if (pureModeTimer) {
        if ([NSThread isMainThread]) {
            [pureModeTimer cancel];
            pureModeTimer = nil;
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
              [pureModeTimer cancel];
              pureModeTimer = nil;
            });
        }
    }
    attempts = 0;
    pureModeSet = NO;

    // 41.7.0 适配：不再由离屏/隐藏的 AWEElementStackView 误改 dyyyCommentViewVisible（评论区可见状态已由 AWECommentContainerViewController 精准维护）
    if (!isApplyingGlobal && self.window && !dyyyIsPerformingFloatClearOperation) {
        updateSpeedButtonVisibility();
        updateClearButtonVisibility();
        updateAutoPlayButtonVisibility();
    }

    // 值守全局透明度
    CGFloat finalAlpha = alpha;
    if (!isApplyingGlobal && self.tag != DYYY_IGNORE_GLOBAL_ALPHA_TAG && gGlobalTransparency != kInvalidAlpha) {
        CGFloat clampedAlpha = MIN(MAX(alpha, 0.0), 1.0);
        finalAlpha = clampedAlpha * gGlobalTransparency;
    }

    // 统一应用透明度
    if (fabs(self.alpha - finalAlpha) >= 0.01) {
        %orig(finalAlpha);
    }
}

+ (void)initialize {
    GuideViewClass = NSClassFromString(@"AWELivePrestreamGuideView");
    MuteViewClass = NSClassFromString(@"AFDCancelMuteAwemeView");
    TagViewClass = NSClassFromString(@"AWELiveFeedLabelTagView");
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    dyyyCommentViewVisible = NO;
    updateSpeedButtonVisibility();
    updateClearButtonVisibility();
    updateAutoPlayButtonVisibility();
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    dyyyCommentViewVisible = YES;
    updateSpeedButtonVisibility();
    updateClearButtonVisibility();
    updateAutoPlayButtonVisibility();
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) {
        [self dyyy_applyGlobalTransparency];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dyyy_applyGlobalTransparency) name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    } else {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    %orig;
}

- (void)layoutSubviews {
    %orig;

    UIViewController *viewController = [DYYYUtils firstAvailableViewControllerFromView:self];

    if ([viewController isKindOfClass:%c(AWELiveNewPreStreamViewController)]) {
        DYYYApplyLivePreStreamStackTransform(self);
        return;
    }

    if ([viewController isKindOfClass:%c(AWEPlayInteractionViewController)]) {
        // 避免嵌套 AWEElementStackView 重复叠加缩放
        UIView *ancestor = self.superview;
        while (ancestor) {
            if ([ancestor isKindOfClass:%c(AWEElementStackView)]) {
                if (!CGAffineTransformIsIdentity(self.transform)) {
                    self.transform = CGAffineTransformIdentity;
                }
                return;
            }
            ancestor = ancestor.superview;
        }

        NSString *label = self.accessibilityLabel ?: @"";

        // 排除底部通栏栈（如「合集 · xxx」、相关搜索、底栏热点条）以及顶部信息栈（如限时日常顶栏头像/昵称/音乐条），
        // 避免被误判为右侧栏或左侧文案栈而错误缩放/右移
        CGFloat superW = self.superview ? self.superview.bounds.size.width : 0.0;
        CGFloat superH = self.superview ? self.superview.bounds.size.height : 0.0;
        BOOL isBottomStack = ([label isEqualToString:@"bottom"] ||
                              (superW > 0.0 && self.bounds.size.width >= superW * 0.85));
        BOOL isTopStack = ([label isEqualToString:@"top"] ||
                           [label rangeOfString:@"top" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                           (superH > 0.0 && self.center.y < superH * 0.35));
        if (isBottomStack || isTopStack) {
            if (!CGAffineTransformIsIdentity(self.transform)) {
                self.transform = CGAffineTransformIdentity;
            }
            return;
        }

        BOOL hasAnchor = [DYYYUtils containsSubviewOfClass:NSClassFromString(@"AWEFeedAnchorContainerView") inContainer:self];
        BOOL hasAvatar = [DYYYUtils containsSubviewOfClass:NSClassFromString(@"AWEPlayInteractionUserAvatarView") inContainer:self];

        BOOL onRightHalf = (superW <= 0.0 || self.center.x > superW * 0.50);
        BOOL isRightStack = ([label isEqualToString:@"right"] || (hasAvatar && onRightHalf));
        BOOL isLeftStack = NO;
        NSArray *subviews = [self.subviews copy];
        if (!isRightStack && onRightHalf) {
            for (NSInteger i = (NSInteger)subviews.count - 1; i >= 0; i--) {
                UIView *sub = subviews[i];
                if ([sub respondsToSelector:@selector(elementClassName)]) {
                    NSString *elementClassName = [sub performSelector:@selector(elementClassName)];
                    if ([elementClassName containsString:@"UserAvatar"] ||
                        [elementClassName containsString:@"DiggElement"] ||
                        [elementClassName containsString:@"CommentElement"] ||
                        [elementClassName containsString:@"CollectionElement"] ||
                        [elementClassName containsString:@"ShareElement"] ||
                        [elementClassName containsString:@"MusicElement"]) {
                        isRightStack = YES;
                        break;
                    }
                }
            }
        }

        if (!isRightStack) {
            isLeftStack = ([label isEqualToString:@"left"] || hasAnchor ||
                           [DYYYUtils containsSubviewOfClass:%c(AWEUserNameLabel) inContainer:self] ||
                           [DYYYUtils containsSubviewOfClass:NSClassFromString(@"AWEPlayInteractionDescriptionLabel") inContainer:self] ||
                           [DYYYUtils containsSubviewOfClass:NSClassFromString(@"AWEPlayInteractionDescriptionScrollView") inContainer:self]);
            if (!isLeftStack) {
                for (NSInteger i = (NSInteger)subviews.count - 1; i >= 0; i--) {
                    UIView *sub = subviews[i];
                    if ([sub respondsToSelector:@selector(elementClassName)]) {
                        NSString *elementClassName = [sub performSelector:@selector(elementClassName)];
                        if ([elementClassName containsString:@"Description"] ||
                            [elementClassName containsString:@"Author"] ||
                            [elementClassName containsString:@"UserName"] ||
                            [elementClassName containsString:@"Timestamp"] ||
                            [elementClassName containsString:@"PublishTime"] ||
                            [elementClassName containsString:@"Anchor"]) {
                            isLeftStack = YES;
                            break;
                        }
                    }
                }
            }
            // 几何位置兜底：严格限定窄于 85% 屏宽且中心偏左，仅命中无文案无锚点的左侧作者栈，不误伤底部通栏
            if (!isLeftStack && self.superview && superW > 0.0 && self.bounds.size.width > 100.0 && self.bounds.size.width < superW * 0.85 && self.bounds.size.height > 10.0) {
                CGFloat superH = self.superview.bounds.size.height;
                if (superH > 0.0 &&
                    self.center.x < superW * 0.48 &&
                    (self.center.x - self.bounds.size.width * 0.5) < 40.0 &&
                    (self.center.y + self.bounds.size.height * 0.5) > superH * 0.45) {
                    isLeftStack = YES;
                }
            }
        }

        // 右侧元素的处理逻辑（先重置 transform 再在未缩放坐标系测量并嵌入自动连播按钮，最后统一应用右侧栏缩放度）
        if (isRightStack) {
            NSString *scaleValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYElementScale"];
            self.transform = CGAffineTransformIdentity;
            DYYYUpdateRightStackAutoPlayButton((UIStackView *)self);
            CGFloat scale = (scaleValue.length > 0) ? [scaleValue floatValue] : 1.0;
            if (scale > 0 && fabs(scale - 1.0) >= 0.001) {
                CGFloat w = self.bounds.size.width;
                CGFloat h = self.bounds.size.height;
                CGFloat right_tx = (w - w * scale) * 0.5;
                CGFloat ty = (h - h * scale) * 0.5;
                self.transform = CGAffineTransformMake(scale, 0, 0, scale, right_tx, ty);
            } else {
                self.transform = CGAffineTransformIdentity;
            }
        }
        // 左侧元素的处理逻辑（直接基于 bounds 计算左底锚点位移，并避让日常视频快捷回复表情栏）
        else if (isLeftStack) {
            NSString *scaleValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYNicknameScale"];
            CGFloat scale = (scaleValue.length > 0) ? [scaleValue floatValue] : 1.0;
            CGFloat w = self.bounds.size.width;
            CGFloat h = self.bounds.size.height;
            CGFloat left_tx = 0.0;
            CGFloat ty = 0.0;
            if (scale > 0 && fabs(scale - 1.0) >= 0.001) {
                left_tx = -(w - w * scale) * 0.5;
                ty = (h - h * scale) * 0.5;
            } else {
                scale = 1.0;
            }

            // 修复日常视频（限时日常）快捷表情回复栏与昵称/文案重叠（兼顾昵称/文案下移距离、底栏高度及全屏/非全屏模式）
            if (viewController.isViewLoaded && viewController.view && self.superview) {
                CGRect replyRect = DYYYFindVisibleFastReplyRectInContainer(viewController.view);
                if (!CGRectIsNull(replyRect)) {
                    CGPoint baseCenterInVC = [self.superview convertPoint:self.center toView:viewController.view];
                    CGFloat scaledH = h * scale;
                    CGFloat childExtraDown = MAX(0.0, MAX(DYYYGetFloat(@"DYYYNicknameVerticalOffset"), DYYYGetFloat(@"DYYYDescriptionVerticalOffset"))) * scale;
                    CGFloat visualMaxY = baseCenterInVC.y + scaledH * 0.5 + ty + childExtraDown;
                    CGFloat visualMinY = baseCenterInVC.y - scaledH * 0.5 + ty;
                    // 同时检查子视图在未叠加外层 lift 时的实际下沿，覆盖任意局部下移 transform
                    for (UIView *sub in subviews) {
                        if (sub.hidden || sub.alpha <= 0.05 || sub.bounds.size.height <= 0.5) {
                            continue;
                        }
                        CGFloat subLocalMaxY = CGRectGetMaxY(sub.frame);
                        CGFloat subMappedY = baseCenterInVC.y + (subLocalMaxY - h * 0.5) * scale + ty;
                        if (subMappedY > visualMaxY) {
                            visualMaxY = subMappedY;
                        }
                    }
                    if (visualMaxY > CGRectGetMinY(replyRect) - 6.0 && visualMinY < CGRectGetMaxY(replyRect)) {
                        CGFloat lift = visualMaxY - CGRectGetMinY(replyRect) + 8.0;
                        if (lift > 0.0 && lift < 220.0) {
                            ty -= lift;
                        }
                    }
                }
            }

            CGAffineTransform targetTransform = CGAffineTransformMake(scale, 0, 0, scale, left_tx, ty);
            if (!CGAffineTransformEqualToTransform(self.transform, targetTransform)) {
                self.transform = targetTransform;
            }
        }
    }
}

%end

%hook IESLiveStackView

+ (void)initialize {
    GuideViewClass = NSClassFromString(@"AWELivePrestreamGuideView");
    MuteViewClass = NSClassFromString(@"AFDCancelMuteAwemeView");
    TagViewClass = NSClassFromString(@"AWELiveFeedLabelTagView");
}

- (void)setAlpha:(CGFloat)alpha {
    BOOL isApplyingGlobal = (dyyyGlobalTransparencyMutationDepth > 0);
    if (!isApplyingGlobal) {
        objc_setAssociatedObject(self, &kDYYYGlobalTransparencyBaseAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    // 41.7.0 适配：IESLiveStackView 不应篡改 dyyyCommentViewVisible（避免离屏直播栈 alpha=0 误藏悬浮倍速按钮）

    CGFloat finalAlpha = alpha;
    if (!isApplyingGlobal && self.tag != DYYY_IGNORE_GLOBAL_ALPHA_TAG && gGlobalTransparency != kInvalidAlpha) {
        CGFloat clampedAlpha = MIN(MAX(alpha, 0.0), 1.0);
        finalAlpha = clampedAlpha * gGlobalTransparency;
    }

    if (fabs(self.alpha - finalAlpha) >= 0.01) {
        %orig(finalAlpha);
    }
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) {
        [self dyyy_applyGlobalTransparency];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dyyy_applyGlobalTransparency) name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    } else {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    %orig;
}

- (void)layoutSubviews {
    %orig;

    UIViewController *viewController = [DYYYUtils firstAvailableViewControllerFromView:self];

    if ([viewController isKindOfClass:%c(AWELiveNewPreStreamViewController)]) {
        DYYYApplyLivePreStreamStackTransform(self);
    }
}

%end

%hook AWEStoryContainerCollectionView
- (void)layoutSubviews {
    %orig;
    if ([self.subviews count] == 2)
        return;

    // 获取 enableEnterProfile 属性来判断是否是主页
    id enableEnterProfile = [self valueForKey:@"enableEnterProfile"];
    BOOL isHome = (enableEnterProfile != nil && [enableEnterProfile boolValue]);
    if (!isHome)
        return;

    UIViewController *ownerVC = [DYYYUtils firstAvailableViewControllerFromView:self];
    if (DYYYIsInDetailVideoPage(ownerVC)) {
        return;
    }

    for (UIView *subview in self.subviews) {
        if ([subview isKindOfClass:[UIView class]]) {
            UIView *nextResponder = (UIView *)subview.nextResponder;

            // 处理主页的情况（作者页/私聊详情页不再累加位移，修复进入作者页视频错位）
            if ([nextResponder isKindOfClass:%c(AWEPlayInteractionViewController)]) {
                if (DYYYIsInDetailVideoPage((UIViewController *)nextResponder)) {
                    continue;
                }
                UIViewController *awemeBaseViewController = [nextResponder valueForKey:@"awemeBaseViewController"];
                if (![awemeBaseViewController isKindOfClass:%c(AWEFeedCellViewController)]) {
                    continue;
                }

                CGRect frame = subview.frame;
                if (DYYYGetBool(@"DYYYEnableFullScreen")) {
                    frame.size.height = subview.superview.frame.size.height - gCurrentTabBarHeight;
                    subview.frame = frame;
                }
            }
        }
    }
}
%end

%hook AFDFastSpeedView
- (void)layoutSubviews {
    %orig;

    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYEnableFullScreen"]) {
        return;
    }

    static char kDYFastSpeedBgKey;
    NSArray *bgViews = objc_getAssociatedObject(self, &kDYFastSpeedBgKey);
    if (!bgViews) {
        NSMutableArray *tmp = [NSMutableArray array];
        for (UIView *subview in self.subviews) {
            if ([subview class] == [UIView class]) {
                [tmp addObject:subview];
            }
        }
        bgViews = [tmp copy];
        objc_setAssociatedObject(self, &kDYFastSpeedBgKey, bgViews, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    for (UIView *view in bgViews) {
        view.backgroundColor = [UIColor clearColor];
    }
}
%end

%hook TTPlayerView

- (void)layoutSubviews {
    %orig;
    UIView *parent = self.superview;
    if (parent) {
        parent.backgroundColor = self.backgroundColor;
    }
}

%end

%hook TTMetalView
- (void)setCenter:(CGPoint)center {
    BOOL shouldAdjust = NO;
    UIView *view = (UIView *)self;
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        CGFloat viewWidth = CGRectGetWidth(view.bounds);
        CGFloat screenWidth = [UIScreen mainScreen].bounds.size.width;
        if (viewWidth + 0.5f >= screenWidth) {
            UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:view];
            Class playClass = %c(AWEPlayVideoViewController);
            if (playClass && [vc isKindOfClass:playClass] && !DYYYIsInDetailVideoPage(vc)) {
                AWEPlayVideoViewController *playVC = (AWEPlayVideoViewController *)vc;
                AWEAwemeModel *model = playVC.model;
                if ([model respondsToSelector:@selector(isShowLandscapeEntryView)] && model.isShowLandscapeEntryView) {
                    shouldAdjust = YES;
                }
            }
        }
    }

    if (shouldAdjust) {
        CGFloat offset = gCurrentTabBarHeight > 0 ? gCurrentTabBarHeight : originalTabBarHeight;
        if (offset > 0) {
            center.y -= offset * 0.5;
        }
    }

    %orig(center);
}
%end

%hook TTMetalViewNew
- (void)setCenter:(CGPoint)center {
    BOOL shouldAdjust = NO;
    UIView *view = (UIView *)self;
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        CGFloat viewWidth = CGRectGetWidth(view.bounds);
        CGFloat screenWidth = [UIScreen mainScreen].bounds.size.width;
        if (viewWidth + 0.5f >= screenWidth) {
            UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:view];
            Class playClass = %c(AWEPlayVideoViewController);
            if (playClass && [vc isKindOfClass:playClass] && !DYYYIsInDetailVideoPage(vc)) {
                AWEPlayVideoViewController *playVC = (AWEPlayVideoViewController *)vc;
                AWEAwemeModel *model = playVC.model;
                if ([model respondsToSelector:@selector(isShowLandscapeEntryView)] && model.isShowLandscapeEntryView) {
                    shouldAdjust = YES;
                }
            }
        }
    }

    if (shouldAdjust) {
        CGFloat offset = gCurrentTabBarHeight > 0 ? gCurrentTabBarHeight : originalTabBarHeight;
        if (offset > 0) {
            center.y -= offset * 0.5;
        }
    }

    %orig(center);
}
%end

// 隐藏图片滑条 + 全局透明度同步
%hook AWEStoryProgressContainerView

- (void)setAlpha:(CGFloat)alpha {
    BOOL isApplyingGlobal = (dyyyGlobalTransparencyMutationDepth > 0);
    if (!isApplyingGlobal) {
        objc_setAssociatedObject(self, &kDYYYGlobalTransparencyBaseAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CGFloat finalAlpha = alpha;
    if (!isApplyingGlobal && self.tag != DYYY_IGNORE_GLOBAL_ALPHA_TAG && gGlobalTransparency != kInvalidAlpha && !DYYYHasGlobalTransparencyAncestor(self)) {
        CGFloat clampedAlpha = MIN(MAX(alpha, 0.0), 1.0);
        finalAlpha = clampedAlpha * gGlobalTransparency;
    }

    if (fabs(self.alpha - finalAlpha) >= 0.01) {
        %orig(finalAlpha);
    }
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) {
        if (!DYYYHasGlobalTransparencyAncestor(self)) {
            [self dyyy_applyGlobalTransparency];
        }
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dyyy_applyGlobalTransparency) name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    } else {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    %orig;
}

- (void)setCenter:(CGPoint)center {
    // 41.7.0 适配：个人主页/视频放大（PureModePageCellViewController）无首页底栏，不再额外减去底栏高度避免进度条异常抬升
    %orig(center);
}

- (BOOL)isHidden {
    BOOL originalValue = %orig;
    BOOL customHide = DYYYGetBool(@"DYYYHideDotsIndicator");
    return originalValue || customHide;
}

- (void)setHidden:(BOOL)hidden {
    BOOL forceHide = DYYYGetBool(@"DYYYHideDotsIndicator");
    %orig(forceHide ? YES : hidden);
}
%end

static void DYYYApplyLandscapeEntryTransform(UIView *entryView) {
    if (!entryView) {
        return;
    }
    NSString *scaleValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYNicknameScale"];
    CGFloat scale = scaleValue.length > 0 ? [scaleValue floatValue] : 1.0;
    if (scale <= 0.0) {
        scale = 1.0;
    }

    // 41.7.0 适配：开启首页全屏后，16:9 横屏视频随全屏容器下移半个底栏高度，交互层却扣除了底栏高度导致「全屏观看」按钮上移遮挡视频；
    // 按交互层实际缩短量 delta 的一半做正向纵向补偿，使按钮准确回落到视频画面下方。
    CGFloat ty = 0.0;
    if (DYYYGetBool(@"DYYYEnableFullScreen")) {
        UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:entryView];
        if (vc && !DYYYIsInDetailVideoPage(vc)) {
            UIViewController *interVC = vc;
            Class playInterCls = %c(AWEPlayInteractionViewController);
            for (int depth = 0; interVC && playInterCls && ![interVC isKindOfClass:playInterCls] && depth < 8; depth++) {
                interVC = interVC.parentViewController;
            }
            CGFloat screenH = [UIScreen mainScreen].bounds.size.height;
            if (interVC && interVC.isViewLoaded && interVC.view && screenH > 0.0) {
                CGFloat delta = screenH - interVC.view.frame.size.height;
                if (delta > 20.0 && delta < 160.0) {
                    ty = delta * 0.5;
                }
            }
        }
    }

    CGAffineTransform targetTransform = CGAffineTransformMake(scale, 0, 0, scale, 0, ty);
    if (!CGAffineTransformEqualToTransform(entryView.transform, targetTransform)) {
        entryView.transform = targetTransform;
    }
}

%hook AWELandscapeFeedEntryView

- (void)setAlpha:(CGFloat)alpha {
    BOOL isApplyingGlobal = (dyyyGlobalTransparencyMutationDepth > 0);
    if (!isApplyingGlobal) {
        objc_setAssociatedObject(self, &kDYYYGlobalTransparencyBaseAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CGFloat finalAlpha = alpha;
    if (!isApplyingGlobal && self.tag != DYYY_IGNORE_GLOBAL_ALPHA_TAG && gGlobalTransparency != kInvalidAlpha) {
        CGFloat clampedAlpha = MIN(MAX(alpha, 0.0), 1.0);
        finalAlpha = clampedAlpha * gGlobalTransparency;
    }

    if (fabs(self.alpha - finalAlpha) >= 0.01) {
        %orig(finalAlpha);
    }
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) {
        [self dyyy_applyGlobalTransparency];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dyyy_applyGlobalTransparency) name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
        DYYYApplyLandscapeEntryTransform(self);
    } else {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    }
}

- (void)setHidden:(BOOL)hidden {
    %orig(hidden);
    if (!hidden) {
        DYYYApplyLandscapeEntryTransform(self);
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    %orig;
}

- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYRemoveEntry")) {
        [self removeFromSuperview];
        return;
    }
    if (DYYYGetBool(@"DYYYHideEntry")) {
        for (UIView *subview in self.subviews) {
            subview.hidden = YES;
        }
        return;
    }

    DYYYApplyLandscapeEntryTransform(self);
}

%end

%hook AWEIMFeedVideoQuickReplayInputViewController

- (void)viewDidLayoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideReply")) {
        [self.view removeFromSuperview];
        return;
    }
}

%end

%hook AWEAwemeDetailTableView

- (void)setFrame:(CGRect)frame {
    // 41.7.0 修复：AWEAwemeDetailTableView 仅用于私聊/作者页等详情视频页，首页全屏不应强行拉伸其高度以免造成私聊视频抬高与作者页错位
    %orig(frame);
}

%end

%hook AWEMixVideoPanelMoreView

- (void)setFrame:(CGRect)frame {
    UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:self];
    if (DYYYGetBool(@"DYYYEnableFullScreen") && !DYYYIsInDetailVideoPage(vc)) {
        CGFloat targetY = frame.origin.y - gCurrentTabBarHeight;
        CGFloat screenHeightMinusGDiff = [UIScreen mainScreen].bounds.size.height - gCurrentTabBarHeight;

        CGFloat tolerance = 10.0;

        if (fabs(targetY - screenHeightMinusGDiff) <= tolerance) {
            frame.origin.y = targetY;
        }
    }
    %orig(frame);
}

- (void)layoutSubviews {
    %orig;

    UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:self];
    if (DYYYGetBool(@"DYYYEnableFullScreen") && !DYYYIsInDetailVideoPage(vc)) {
        self.backgroundColor = [UIColor clearColor];
    }
}

%end

%hook CommentInputContainerView

- (void)didMoveToWindow {
    %orig;
    if (DYYYGetBool(@"DYYYEnableCommentBlur")) {
        [DYYYUtils styleCommentInputContainerForBlur:(UIView *)self];
    }
}

- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYEnableCommentBlur")) {
        [DYYYUtils styleCommentInputContainerForBlur:(UIView *)self];
    }
    UIViewController *parentVC = nil;
    if ([self respondsToSelector:@selector(viewController)]) {
        id viewController = [self performSelector:@selector(viewController)];
        if ([viewController respondsToSelector:@selector(parentViewController)]) {
            parentVC = [viewController parentViewController];
        }
    }

    if (parentVC && ([parentVC isKindOfClass:%c(AWEAwemeDetailTableViewController)] || [parentVC isKindOfClass:%c(AWEAwemeDetailCellViewController)])) {
        static char kDYCommentHideCacheKey;
        UIView *target = objc_getAssociatedObject(self, &kDYCommentHideCacheKey);
        if (!target) {
            for (UIView *subview in [self subviews]) {
                if ([subview class] == [UIView class]) {
                    target = subview;
                    objc_setAssociatedObject(self, &kDYCommentHideCacheKey, target, OBJC_ASSOCIATION_ASSIGN);
                    break;
                }
            }
        }
        if (target) {
            target.hidden = ([(UIView *)self frame].size.height == gCurrentTabBarHeight);
        }
    }
}

%end

// 隐藏上次看到
%hook DUXPopover
- (void)layoutSubviews {
    %orig;

    if (!DYYYGetBool(@"DYYYHidePopover")) {
        return;
    }

    id rawContent = nil;
    @try {
        rawContent = [self valueForKey:@"content"];
    } @catch (__unused NSException *e) {
        return;
    }

    NSString *text = [rawContent isKindOfClass:NSString.class] ? (NSString *)rawContent : [rawContent description];

    if ([text containsString:@"上次看到"]) {
        self.hidden = YES;
        return;
    }
}
%end

%hook _TtC21AWEIncentiveSwiftImpl29IncentivePendantContainerView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHidePendantGroup")) {
        [self removeFromSuperview];
    }
}
%end

// 41.7.0 适配：激励挂件容器更名为 _TtC21AWEIncentiveSwiftImpl20PendantContainerView
%hook _TtC21AWEIncentiveSwiftImpl20PendantContainerView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHidePendantGroup")) {
        [self removeFromSuperview];
    }
}
%end

// 41.7.0 适配：移除评论区顶部 AI 解析（DYYYHideCommentDiscover）
%hook AWEAwemeModel
- (id)commentAIParseTabConfig {
    if (DYYYGetBool(@"DYYYHideCommentDiscover")) {
        return nil;
    }
    return %orig;
}
%end

%hook AWECodeGenFeedCommentPanelAiTabStructV2Model
- (BOOL)showCommentAiTab {
    if (DYYYGetBool(@"DYYYHideCommentDiscover")) {
        return NO;
    }
    return %orig;
}

- (BOOL)fitAiSummarize {
    if (DYYYGetBool(@"DYYYHideCommentDiscover")) {
        return NO;
    }
    return %orig;
}
%end

%hook _TtC25AWECommentDCFeedSwiftImpl20CommentDCFeedService
- (BOOL)shouldShowAIParseTabWithAwemeModel:(id)model enterFrom:(id)from {
    if (DYYYGetBool(@"DYYYHideCommentDiscover")) {
        return NO;
    }
    return %orig(model, from);
}
%end

%hook AWECommentModuleService
- (BOOL)shouldShowAIParseTabWithAwemeModel:(id)model enterFrom:(id)from {
    if (DYYYGetBool(@"DYYYHideCommentDiscover")) {
        return NO;
    }
    return %orig(model, from);
}
%end

%hook AWECommentSwiftAdaptor
- (BOOL)shouldShowAIParseTabWithAwemeModel:(id)model enterFrom:(id)from {
    if (DYYYGetBool(@"DYYYHideCommentDiscover")) {
        return NO;
    }
    return %orig(model, from);
}
%end

%hook AWECommentABTestServiceObjc
+ (BOOL)commentAiAnalysis {
    if (DYYYGetBool(@"DYYYHideCommentDiscover")) {
        return NO;
    }
    return %orig;
}
%end

%hook AWECommentResponseModel
- (id)commentSummaryTipsModel {
    if (DYYYGetBool(@"DYYYHideCommentDiscover")) {
        return nil;
    }
    return %orig;
}
%end

%hook _TtC28AWECommentPanelListSwiftImpl35CommentSummaryTipsSectionController
- (CGSize)sizeForItemAtIndex:(long long)index model:(id)model collectionViewSize:(CGSize)size {
    if (DYYYGetBool(@"DYYYHideCommentDiscover")) {
        return CGSizeZero;
    }
    return %orig(index, model, size);
}
%end

%hook _TtC28AWECommentPanelListSwiftImpl22CommentSummaryTipsCell
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHideCommentDiscover")) {
        self.hidden = YES;
    }
}
%end

// 移除极速版我的片面红包横幅
%hook AWELuckyCatBannerView
- (id)initWithFrame:(CGRect)frame {
    return nil;
}

- (id)init {
    return nil;
}
%end

static NSString *const kHideRecentAppsKey = @"DYYYHideSidebarRecentApps";
static NSString *const kHideRecentUsersKey = @"DYYYHideSidebarRecentUsers";

%hook AWELeftSideBarModel

- (NSArray *)moduleModels {
    NSArray *originalModels = %orig;

    BOOL shouldHideRecentApps = DYYYGetBool(kHideRecentAppsKey);
    BOOL shouldHideRecentUsers = DYYYGetBool(kHideRecentUsersKey);

    if (!shouldHideRecentApps && !shouldHideRecentUsers) {
        return originalModels;
    }

    NSMutableArray *filteredModels = [NSMutableArray arrayWithCapacity:originalModels.count];

    for (id moduleModel in originalModels) {
        if ([moduleModel respondsToSelector:@selector(moduleID)]) {
            NSString *moduleID = [moduleModel moduleID];

            if (shouldHideRecentApps && [moduleID isEqualToString:@"recently_apps_module"]) {
                continue;
            }

            if (shouldHideRecentUsers && [moduleID isEqualToString:@"recently_users_module"]) {
                continue;
            }
        }

        id filteredModule = [self filterModuleItems:moduleModel];
        if (filteredModule) {
            [filteredModels addObject:filteredModule];
        }
    }

    return [filteredModels copy];
}

%new
- (id)filterModuleItems:(id)moduleModel {
    if (![moduleModel respondsToSelector:@selector(items)] || ![moduleModel respondsToSelector:@selector(moduleID)]) {
        return moduleModel;
    }

    NSString *moduleID = [moduleModel moduleID];
    NSArray *originalItems = [moduleModel items];

    if ([moduleID isEqualToString:@"top_area"]) {
        // 只保留天气、设置、扫一扫
        NSMutableArray *filteredItems = [NSMutableArray array];

        for (id item in originalItems) {
            if ([item respondsToSelector:@selector(businessType)]) {
                NSString *businessType = [item businessType];

                // 保留需要的组件
                if ([businessType isEqualToString:@"weather_time_tip_component"] || [businessType isEqualToString:@"setting_page_component"] ||
                    [businessType isEqualToString:@"top_area_vertical_cell"]) {
                    [filteredItems addObject:item];
                }
            }
        }

        // 创建新的模块对象，保持原有属性但更新items
        if ([moduleModel respondsToSelector:@selector(copy)]) {
            id newModule = [moduleModel copy];
            if ([newModule respondsToSelector:@selector(setItems:)]) {
                [newModule setItems:[filteredItems copy]];
            }
            return newModule;
        }
    }

    return moduleModel;
}

%end

@interface UIDropShadowView : UIView
@end

// 修复 ios26 模态透明效果
// %hook UIDropShadowView

// - (void)didMoveToSuperview {
//     %orig;

//     if (@available(iOS 26.0, *)) {
//         self.backgroundColor = UIColor.clearColor;
//         self.opaque = NO;
//     }
// }

// - (void)layoutSubviews {
//     %orig;

//     if (@available(iOS 26.0, *)) {
//         self.backgroundColor = UIColor.clearColor;
//         self.opaque = NO;
//     }
// }

// - (void)setBackgroundColor:(UIColor *)color {
//     if (@available(iOS 26.0, *)) {
//         %orig(UIColor.clearColor);
//         return;
//     }
//     %orig;
// }

// %end

%hook AFDViewedBottomView
- (void)layoutSubviews {
    %orig;

    if (DYYYGetBool(@"DYYYEnableFullScreen")) {

        self.backgroundColor = [UIColor clearColor];

        self.effectView.hidden = YES;
    }
}
%end

// 极速版红包激励挂件容器视图类组（移除逻辑）
%group IncentivePendantGroup
%hook AWEIncentiveSwiftImplDOUYINLite_IncentivePendantContainerView
- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYHidePendantGroup")) {
        [self removeFromSuperview];
    }
}
%end
%end

// View scaling fix when comment blur is enabled
%group BDMultiContentImageViewGroup
%hook BDMultiContentContainer_ImageContentView

- (void)setTransform:(CGAffineTransform)transform {
    if (DYYYGetBool(@"DYYYEnableCommentBlur")) {
        return;
    }
    %orig(transform);
}

%end
%end

%hook AWEStoryContainerCollectionView

- (void)setFrame:(CGRect)frame {
    if (DYYYGetBool(@"DYYYEnableCommentBlur")) {
        if (frame.origin.y != 0) {
            return;
        }
    }
    %orig(frame);
}

%end

%hook AWEDPlayerProgressContainerView

- (void)setBackgroundColor:(UIColor *)backgroundColor {
    if (DYYYGetBool(@"DYYYEnableFullScreen") && DYYYIsDarkOpaqueColor(backgroundColor)) {
        %orig([UIColor clearColor]);
        return;
    }
    %orig;
}

- (void)didAddSubview:(UIView *)subview {
    %orig;
    if (DYYYGetBool(@"DYYYEnableFullScreen") && [subview isMemberOfClass:[UIView class]] && DYYYIsDarkOpaqueColor(subview.backgroundColor)) {
        subview.backgroundColor = [UIColor clearColor];
    }
}

- (void)setAlpha:(CGFloat)alpha {
    BOOL isApplyingGlobal = (dyyyGlobalTransparencyMutationDepth > 0);
    if (!isApplyingGlobal) {
        objc_setAssociatedObject(self, &kDYYYGlobalTransparencyBaseAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(self, &kDYYYGlobalTransparencyContainerKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    CGFloat finalAlpha = alpha;
    if (!isApplyingGlobal && self.tag != DYYY_IGNORE_GLOBAL_ALPHA_TAG && gGlobalTransparency != kInvalidAlpha && !DYYYHasGlobalTransparencyAncestor(self)) {
        CGFloat clampedAlpha = MIN(MAX(alpha, 0.0), 1.0);
        finalAlpha = clampedAlpha * gGlobalTransparency;
    }

    if (fabs(self.alpha - finalAlpha) >= 0.01) {
        %orig(finalAlpha);
    }
}

- (void)didMoveToWindow {
    %orig;
    objc_setAssociatedObject(self, &kDYYYGlobalTransparencyContainerKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DYYYClearProgressContainerDarkBackgrounds(self);
    if (self.window) {
        [self dyyy_applyGlobalTransparency];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dyyy_applyGlobalTransparency) name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    } else {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    %orig;
}

- (void)layoutSubviews {
    %orig;
    DYYYClearProgressContainerDarkBackgrounds(self);
}

%end

// 章节进度条同步全局透明度
%hook AWEDemaciaChapterProgressSlider

- (void)setAlpha:(CGFloat)alpha {
    BOOL isApplyingGlobal = (dyyyGlobalTransparencyMutationDepth > 0);
    if (!isApplyingGlobal) {
        objc_setAssociatedObject(self, &kDYYYGlobalTransparencyBaseAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CGFloat finalAlpha = alpha;
    if (!isApplyingGlobal && self.tag != DYYY_IGNORE_GLOBAL_ALPHA_TAG && gGlobalTransparency != kInvalidAlpha && !DYYYHasGlobalTransparencyAncestor(self)) {
        CGFloat clampedAlpha = MIN(MAX(alpha, 0.0), 1.0);
        finalAlpha = clampedAlpha * gGlobalTransparency;
    }

    if (fabs(self.alpha - finalAlpha) >= 0.01) {
        %orig(finalAlpha);
    }
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) {
        if (!DYYYHasGlobalTransparencyAncestor(self)) {
            [self dyyy_applyGlobalTransparency];
        }
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dyyy_applyGlobalTransparency) name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    } else {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:kDYYYGlobalTransparencyDidChangeNotification object:nil];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    %orig;
}

%end

// 41.7.0 适配：隐藏视频流直播预览底部的「推荐主播 / 立即推荐 / 上滑看更多内容」引导卡片
%hook AWELivePreStreamAlertElementServiceImp

- (BOOL)showElement:(id)element {
    if (DYYYGetBool(@"DYYYHideLivePreStreamRecommendCard") && DYYYIsLiveRecommendCardObject(element)) {
        return NO;
    }
    return %orig;
}

%end

%hook AWELivePreStreamQuitRoomCommonAlertElement

- (void)onUserQuitLiveRoom:(id)room {
    if (DYYYGetBool(@"DYYYHideLivePreStreamRecommendCard")) {
        return;
    }
    %orig;
}

- (void)handleLiveDurationReportedOnQuitNotification {
    if (DYYYGetBool(@"DYYYHideLivePreStreamRecommendCard")) {
        return;
    }
    %orig;
}

%end

%group DYYYLiveRecommendGuideGroup
%hook AWELiveSwiftImpl_AWELivePreStreamQuitRoomCommonAlertBasePage

- (void)showLiveAlertElementWithCompletion:(void (^)(BOOL))completion {
    if (DYYYGetBool(@"DYYYHideLivePreStreamRecommendCard")) {
        if (completion) {
            completion(NO);
        }
        return;
    }
    %orig;
}

- (id)elementView {
    id view = %orig;
    if (DYYYGetBool(@"DYYYHideLivePreStreamRecommendCard") && [view isKindOfClass:[UIView class]]) {
        ((UIView *)view).hidden = YES;
        ((UIView *)view).alpha = 0.0;
    }
    return view;
}

%end
%end

// 41.7.0 适配：禁止上传主页与视频访客记录（DYYYDisableVisitorRecord）
%hook AWEProfileRecordHelper

+ (void)postProfileRecordWithParams:(id)params {
    if (DYYYGetBool(@"DYYYDisableVisitorRecord")) {
        return;
    }
    %orig;
}

+ (void)postProfileRecordWithParams:(id)params completionBlock:(id)block {
    if (DYYYGetBool(@"DYYYDisableVisitorRecord")) {
        return;
    }
    %orig;
}

+ (void)postProfileRecordWithKey:(id)key valueDic:(id)dic {
    if (DYYYGetBool(@"DYYYDisableVisitorRecord")) {
        return;
    }
    %orig;
}

+ (void)postProfileRecordWithKey:(id)key valueDic:(id)dic completionBlock:(id)block {
    if (DYYYGetBool(@"DYYYDisableVisitorRecord")) {
        return;
    }
    %orig;
}

%end

%hook AWENetworkService

+ (id)requestWithRequest:(AWENetworkRequest *)request {
    if (DYYYGetBool(@"DYYYDisableVisitorRecord") &&
        [request respondsToSelector:@selector(urlString)] &&
        DYYYIsVisitorRecordURLString(request.urlString)) {
        return nil;
    }
    return %orig;
}

+ (id)_requestWithRequest:(AWENetworkRequest *)request {
    if (DYYYGetBool(@"DYYYDisableVisitorRecord") &&
        [request respondsToSelector:@selector(urlString)] &&
        DYYYIsVisitorRecordURLString(request.urlString)) {
        return nil;
    }
    return %orig;
}

+ (id)postWithURLString:(NSString *)urlstring params:(id)params completion:(id)completion {
    if (DYYYGetBool(@"DYYYDisableVisitorRecord") && DYYYIsVisitorRecordURLString(urlstring)) {
        return nil;
    }
    return %orig;
}

+ (id)postWithURLString:(NSString *)urlstring params:(id)params headers:(id)headers completion:(id)completion {
    if (DYYYGetBool(@"DYYYDisableVisitorRecord") && DYYYIsVisitorRecordURLString(urlstring)) {
        return nil;
    }
    return %orig;
}

+ (id)postWithURLString:(NSString *)urlstring params:(id)params modelClass:(Class)modelClass completion:(id)completion {
    if (DYYYGetBool(@"DYYYDisableVisitorRecord") && DYYYIsVisitorRecordURLString(urlstring)) {
        return nil;
    }
    return %orig;
}

+ (id)postWithURLString:(NSString *)urlstring params:(id)params responseBlock:(id)responseBlock completionBlock:(id)completionBlock {
    if (DYYYGetBool(@"DYYYDisableVisitorRecord") && DYYYIsVisitorRecordURLString(urlstring)) {
        return nil;
    }
    return %orig;
}

+ (id)postWithURLString:(NSString *)urlstring params:(id)params needCommonParams:(BOOL)needCommonParams completion:(id)completion {
    if (DYYYGetBool(@"DYYYDisableVisitorRecord") && DYYYIsVisitorRecordURLString(urlstring)) {
        return nil;
    }
    return %orig;
}

%end

// 41.7.0 适配：移除发布评论后出现的「去发布作品」引导入口（DYYYHideCommentPublishWork）
%group DYYYCommentPublishGuideComponentGroup
%hook AWECommentPanelListSwiftImpl_CommentCellAwemePublishGuideComponent

- (id)buildVirtualView:(id)view {
    if (DYYYGetBool(@"DYYYHideCommentPublishWork")) {
        return nil;
    }
    return %orig;
}

%end
%end

%group DYYYCommentPublishLabelComponentGroup
%hook AWECommentPanelListSwiftImpl_CommentCellPublishLabelComponent

- (id)buildVirtualView:(id)view {
    if (DYYYGetBool(@"DYYYHideCommentPublishWork")) {
        return nil;
    }
    return %orig;
}

%end
%end

%group DYYYCommentNoticePublishLabelComponentGroup
%hook AWECommentSwiftBizUI_TemplateCellBizNoitcePublishLabelComponent

- (id)buildVirtualView:(id)view {
    if (DYYYGetBool(@"DYYYHideCommentPublishWork")) {
        return nil;
    }
    return %orig;
}

%end
%end

// 41.7.0 适配：评论区开启毛玻璃时清除复用 Cell / Header 内作者名、时间/IP、展开回复等标签的白色实心底块 + 兜底隐藏「去发布作品」
%hook UICollectionReusableView

- (void)layoutSubviews {
    %orig;
    BOOL enableBlur = DYYYGetBool(@"DYYYEnableCommentBlur");
    BOOL hidePublishWork = DYYYGetBool(@"DYYYHideCommentPublishWork");
    if (!enableBlur && !hidePublishWork) {
        return;
    }
    NSString *clsName = NSStringFromClass([self class]);
    BOOL isCommentView = ([clsName containsString:@"Comment"] || [clsName containsString:@"comment"]);
    if (!isCommentView) {
        UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:self];
        if (vc) {
            NSString *vcName = NSStringFromClass([vc class]);
            isCommentView = ([vcName containsString:@"Comment"] || [vcName containsString:@"comment"]);
        }
    }
    if (isCommentView) {
        if (enableBlur) {
            [DYYYUtils clearCommentCellLabelBackgroundsInView:self];
        }
        if (hidePublishWork) {
            DYYYHidePublishWorkGuideInView(self);
        }
    }
}

%end

%hook UITableViewCell

- (void)layoutSubviews {
    %orig;
    if (!DYYYGetBool(@"DYYYEnableCommentBlur")) {
        return;
    }
    NSString *clsName = NSStringFromClass([self class]);
    BOOL isCommentView = ([clsName containsString:@"Comment"] || [clsName containsString:@"comment"]);
    if (!isCommentView) {
        UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:self];
        if (vc) {
            NSString *vcName = NSStringFromClass([vc class]);
            isCommentView = ([vcName containsString:@"Comment"] || [vcName containsString:@"comment"]);
        }
    }
    if (isCommentView) {
        [DYYYUtils clearCommentCellLabelBackgroundsInView:self];
    }
}

%end


%hook UITableViewHeaderFooterView

- (void)layoutSubviews {
    %orig;
    if (!DYYYGetBool(@"DYYYEnableCommentBlur")) {
        return;
    }
    NSString *clsName = NSStringFromClass([self class]);
    BOOL isCommentView = ([clsName containsString:@"Comment"] || [clsName containsString:@"comment"]);
    if (!isCommentView) {
        UIViewController *vc = [DYYYUtils firstAvailableViewControllerFromView:self];
        if (vc) {
            NSString *vcName = NSStringFromClass([vc class]);
            isCommentView = ([vcName containsString:@"Comment"] || [vcName containsString:@"comment"]);
        }
    }
    if (isCommentView) {
        [DYYYUtils clearCommentCellLabelBackgroundsInView:self];
    }
}

%end

// 41.7.0 适配：定向拦截「展开 N 条回复」Footer、输入框中段与输入框文本区的白块/灰底
%group DYYYCommentBaseFooterBlurGroup
%hook AWECommentPanelListSwiftImpl_CommentBaseFooterView

- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYEnableCommentBlur")) {
        [DYYYUtils clearCommentCellLabelBackgroundsInView:self];
    }
}

- (void)didMoveToWindow {
    %orig;
    if (DYYYGetBool(@"DYYYEnableCommentBlur")) {
        [DYYYUtils clearCommentCellLabelBackgroundsInView:self];
    }
}

- (void)onAWEUIThemeChange {
    %orig;
    if (DYYYGetBool(@"DYYYEnableCommentBlur")) {
        [DYYYUtils clearCommentCellLabelBackgroundsInView:self];
    }
}

%end
%end

%group DYYYCommentInputMiddleBlurGroup
%hook AWECommentInputViewSwiftImpl_CommentInputViewMiddleContainer

- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYEnableCommentBlur")) {
        [DYYYUtils styleCommentInputContainerForBlur:self];
    }
}

- (void)didMoveToWindow {
    %orig;
    if (DYYYGetBool(@"DYYYEnableCommentBlur")) {
        [DYYYUtils styleCommentInputContainerForBlur:self];
    }
}

%end
%end

%group DYYYCommentInputTextBlurGroup
%hook AWECommentInputViewSwiftImpl_CommentInputTextView

- (void)setBackgroundColor:(UIColor *)backgroundColor {
    if (DYYYGetBool(@"DYYYEnableCommentBlur")) {
        UIView *selfView = (UIView *)self;
        %orig([UIColor clearColor]);
        selfView.opaque = NO;
        selfView.layer.opaque = NO;
        return;
    }
    %orig(backgroundColor);
}

- (void)layoutSubviews {
    %orig;
    if (DYYYGetBool(@"DYYYEnableCommentBlur")) {
        UIView *selfView = (UIView *)self;
        selfView.backgroundColor = [UIColor clearColor];
        selfView.layer.backgroundColor = [UIColor clearColor].CGColor;
        selfView.opaque = NO;
        if ([self respondsToSelector:@selector(internalTextView)]) {
            UIView *tv = [self performSelector:@selector(internalTextView)];
            if ([tv isKindOfClass:[UIView class]]) {
                tv.backgroundColor = [UIColor clearColor];
                tv.layer.backgroundColor = [UIColor clearColor].CGColor;
                tv.opaque = NO;
            }
        }
        for (UIView *sub in selfView.subviews) {
            if (![sub isKindOfClass:[UIImageView class]]) {
                sub.backgroundColor = [UIColor clearColor];
                sub.layer.backgroundColor = [UIColor clearColor].CGColor;
                sub.opaque = NO;
            }
        }
    }
}

%end
%end

// 隐藏键盘 AI
static __weak UIView *cachedHideView = nil;
static void hideParentViewsSubviews(UIView *view) {
    if (!view)
        return;
    UIView *parentView = [view superview];
    if (!parentView)
        return;
    UIView *grandParentView = [parentView superview];
    if (!grandParentView)
        return;
    UIView *greatGrandParentView = [grandParentView superview];
    if (!greatGrandParentView)
        return;
    cachedHideView = greatGrandParentView;
    for (UIView *subview in greatGrandParentView.subviews) {
        subview.hidden = YES;
    }
}

// 递归查找目标视图
static void findTargetViewInView(UIView *view) {
    if (cachedHideView)
        return;
    if ([view isKindOfClass:NSClassFromString(@"AWESearchKeyboardVoiceSearchEntranceView")]) {
        hideParentViewsSubviews(view);
        return;
    }
    for (UIView *subview in view.subviews) {
        findTargetViewInView(subview);
        if (cachedHideView)
            break;
    }
}

%ctor {
    Class interactionBaseLabelClass = objc_getClass("AWECommentSwiftBizUI.CommentInteractionBaseLabel");
    if (interactionBaseLabelClass) {
        %init(DYYYCommentExactTimeGroup, AWECommentSwiftBizUI_CommentInteractionBaseLabel = interactionBaseLabelClass);
    }
    
    Class imMenuComponentClass = objc_getClass("AWEIMCustomMenuComponent");
    if (imMenuComponentClass) {
        SEL legacySelector = NSSelectorFromString(@"msg_showMenuForBubbleFrameInScreen:tapLocationInScreen:menuItemList:moreEmoticon:onCell:extra:");
        SEL tapLocationSelector = NSSelectorFromString(@"msg_showMenuForBubbleFrameInScreen:tapLocationInScreen:menuItemList:menuPanelOptions:moreEmoticon:onCell:extra:");
        SEL highLowSelector = NSSelectorFromString(@"msg_showMenuForBubbleFrameInScreen:highLocationInScreen:lowLocationInScreen:tryHighLocationFirst:menuItemList:menuPanelOptions:onCell:extra:");
        if (legacySelector && class_getInstanceMethod(imMenuComponentClass, legacySelector)) {
            %init(DYYYIMMenuLegacyGroup);
        }
        if (tapLocationSelector && class_getInstanceMethod(imMenuComponentClass, tapLocationSelector)) {
            %init(DYYYIMMenuTapLocationGroup);
        }
        if (highLowSelector && class_getInstanceMethod(imMenuComponentClass, highLowSelector)) {
            %init(DYYYIMMenuHighLowGroup);
        }
    }

    if (!DYYYGetBool(@"DYYYDisableSettingsGesture")) {
        %init(DYYYSettingsGesture);
    }
    if (DYYYGetBool(@"DYYYUserAgreementAccepted")) {
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
          Class wSwiftImpl = objc_getClass("AWECommentInputViewSwiftImpl.CommentInputContainerView");
          %init(CommentInputContainerView = wSwiftImpl);
        });
        // 始终初始化 AutoPlay 组，以便悬浮/右侧栏自动连播按钮实时动态切换（无需重启）
        %init(AutoPlay);
        isFloatAutoPlayButtonEnabled = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYEnableFloatAutoPlayButton"];
        if (DYYYGetBool(@"DYYYForceDownloadEmotion") ||
            DYYYGetBool(@"DYYYForceDownloadCommentAudio") ||
            DYYYGetBool(@"DYYYForceDownloadCommentImage")) {
            %init(EnableStickerSaveMenu);
        }
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        isFloatSpeedButtonEnabled = [defaults boolForKey:@"DYYYEnableFloatSpeedButton"];

        // 初始化红包激励挂件容器视图类组
        Class incentivePendantClass = objc_getClass("AWEIncentiveSwiftImplDOUYINLite.IncentivePendantContainerView");
        if (incentivePendantClass) {
            %init(IncentivePendantGroup, AWEIncentiveSwiftImplDOUYINLite_IncentivePendantContainerView = incentivePendantClass);
        }
        Class imageContentClass = objc_getClass("BDMultiContentContainer.ImageContentView");
        if (imageContentClass) {
            %init(BDMultiContentImageViewGroup, BDMultiContentContainer_ImageContentView = imageContentClass);
        }

        // 动态获取 Swift 类并初始化对应的组（41.7.0 迁移至 AWECommentCommerceSwiftImpl，兼容旧版回退）
        Class commentHeaderGeneralClass = objc_getClass("AWECommentCommerceSwiftImpl.CommentHeaderGeneralView")
                                              ?: objc_getClass("AWECommentPanelHeaderSwiftImpl.CommentHeaderGeneralView");
        if (commentHeaderGeneralClass) {
            %init(CommentHeaderGeneralGroup, AWECommentPanelHeaderSwiftImpl_CommentHeaderGeneralView = commentHeaderGeneralClass);
        }

        Class commentHeaderGoodsClass = objc_getClass("AWECommentCommerceSwiftImpl.CommentHeaderGoodsView")
                                            ?: objc_getClass("AWECommentPanelHeaderSwiftImpl.CommentHeaderGoodsView");
        if (commentHeaderGoodsClass) {
            %init(CommentHeaderGoodsGroup, AWECommentPanelHeaderSwiftImpl_CommentHeaderGoodsView = commentHeaderGoodsClass);
        }
        Class commentHeaderTemplateClass = objc_getClass("AWECommentPanelHeaderSwiftImpl.CommentHeaderTemplateAnchorView");
        if (commentHeaderTemplateClass) {
            %init(CommentHeaderTemplateGroup, AWECommentPanelHeaderSwiftImpl_CommentHeaderTemplateAnchorView = commentHeaderTemplateClass);
        }

        Class tipsVCClass = objc_getClass("AWECommentPanelListSwiftImpl.CommentBottomTipsContainerViewController");
        if (tipsVCClass) {
            %init(CommentBottomTipsVCGroup, AWECommentPanelListSwiftImpl_CommentBottomTipsContainerViewController = tipsVCClass);
        }

        Class liveRecommendBaseClass = objc_getClass("AWELiveSwiftImpl.AWELivePreStreamQuitRoomCommonAlertBasePage")
                                           ?: objc_getClass("_TtC16AWELiveSwiftImpl43AWELivePreStreamQuitRoomCommonAlertBasePage");
        if (liveRecommendBaseClass) {
            %init(DYYYLiveRecommendGuideGroup, AWELiveSwiftImpl_AWELivePreStreamQuitRoomCommonAlertBasePage = liveRecommendBaseClass);
        }

        Class commentCopyElemClass = objc_getClass("AWECommentLongPressPanelSwiftImpl.CommentLongPressPanelCopyElement")
                                         ?: objc_getClass("_TtC33AWECommentLongPressPanelSwiftImpl32CommentLongPressPanelCopyElement");
        if (commentCopyElemClass) {
            %init(DYYYCommentCopyElementGroup, AWECommentLongPressPanelSwiftImpl_CommentLongPressPanelCopyElement = commentCopyElemClass);
        }

        Class commentPublishGuideClass = objc_getClass("_TtCV28AWECommentPanelListSwiftImpl6NEWAPI37CommentCellAwemePublishGuideComponent")
                                             ?: objc_getClass("AWECommentPanelListSwiftImpl.NEWAPI.CommentCellAwemePublishGuideComponent");
        if (commentPublishGuideClass) {
            %init(DYYYCommentPublishGuideComponentGroup, AWECommentPanelListSwiftImpl_CommentCellAwemePublishGuideComponent = commentPublishGuideClass);
        }

        Class commentPublishLabelClass = objc_getClass("_TtCV28AWECommentPanelListSwiftImpl6NEWAPI32CommentCellPublishLabelComponent")
                                             ?: objc_getClass("AWECommentPanelListSwiftImpl.NEWAPI.CommentCellPublishLabelComponent");
        if (commentPublishLabelClass) {
            %init(DYYYCommentPublishLabelComponentGroup, AWECommentPanelListSwiftImpl_CommentCellPublishLabelComponent = commentPublishLabelClass);
        }

        Class commentNoticePublishLabelClass = objc_getClass("AWECommentSwiftBizUI.TemplateCellBizNoitcePublishLabelComponent")
                                                   ?: objc_getClass("_TtC20AWECommentSwiftBizUI42TemplateCellBizNoitcePublishLabelComponent");
        if (commentNoticePublishLabelClass) {
            %init(DYYYCommentNoticePublishLabelComponentGroup, AWECommentSwiftBizUI_TemplateCellBizNoitcePublishLabelComponent = commentNoticePublishLabelClass);
        }

        Class commentBaseFooterClass = objc_getClass("AWECommentPanelListSwiftImpl.CommentBaseFooterView")
                                           ?: objc_getClass("_TtC28AWECommentPanelListSwiftImpl21CommentBaseFooterView");
        if (commentBaseFooterClass) {
            %init(DYYYCommentBaseFooterBlurGroup, AWECommentPanelListSwiftImpl_CommentBaseFooterView = commentBaseFooterClass);
        }

        Class commentInputMiddleClass = objc_getClass("AWECommentInputViewSwiftImpl.CommentInputViewMiddleContainer")
                                            ?: objc_getClass("_TtC28AWECommentInputViewSwiftImpl31CommentInputViewMiddleContainer");
        if (commentInputMiddleClass) {
            %init(DYYYCommentInputMiddleBlurGroup, AWECommentInputViewSwiftImpl_CommentInputViewMiddleContainer = commentInputMiddleClass);
        }

        Class commentInputTextClass = objc_getClass("AWECommentInputViewSwiftImpl.CommentInputTextView")
                                          ?: objc_getClass("_TtC28AWECommentInputViewSwiftImpl20CommentInputTextView");
        if (commentInputTextClass) {
            %init(DYYYCommentInputTextBlurGroup, AWECommentInputViewSwiftImpl_CommentInputTextView = commentInputTextClass);
        }

        Class commentTimeCompClass = objc_getClass("_TtCV28AWECommentPanelListSwiftImpl6NEWAPI24CommentCellTimeComponent")
                                         ?: objc_getClass("AWECommentPanelListSwiftImpl.NEWAPI.CommentCellTimeComponent");
        if (commentTimeCompClass) {
            %init(DYYYCommentTimeComponentGroup, AWECommentPanelListSwiftImpl_CommentCellTimeComponent = commentTimeCompClass);
        }

        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        DYYYRemoveKeyboardObserver();
        dyyyKeyboardWillShowToken = [center addObserverForName:UIKeyboardWillShowNotification
                                                        object:nil
                                                         queue:[NSOperationQueue mainQueue]
                                                    usingBlock:^(NSNotification *notification) {
                                                      if (DYYYGetBool(@"DYYYHideKeyboardAI")) {
                                                          if (cachedHideView) {
                                                              for (UIView *subview in cachedHideView.subviews) {
                                                                  subview.hidden = YES;
                                                              }
                                                          } else {
                                                              for (UIWindow *window in [UIApplication sharedApplication].windows) {
                                                                  findTargetViewInView(window);
                                                                  if (cachedHideView)
                                                                      break;
                                                              }
                                                          }
                                                      }
                                                    }];
    }
}
