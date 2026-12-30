#import "AwemeHeaders.h"
#import "DYYYManager.h"
#import <MobileCoreServices/MobileCoreServices.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

#import "DYYYABTestHook.h"

#import "DYYYAboutDialogView.h"
#import "DYYYBottomAlertView.h"
#import "DYYYCustomInputView.h"
#import "DYYYIconOptionsDialogView.h"
#import "DYYYKeywordListView.h"
#import "DYYYOptionsSelectionView.h"

#import "DYYYConstants.h"
#import "DYYYFloatAutoPlayButton.h"
#import "DYYYSettingsHelper.h"
#import "DYYYUtils.h"

@class DYYYIconOptionsDialogView;
static void showIconOptionsDialog(NSString *title, UIImage *previewImage, NSString *saveFilename, void (^onClear)(void), void (^onSelect)(void));

#import "DYYYBackupPickerDelegate.h"
#import "DYYYImagePickerDelegate.h"

#ifdef __cplusplus
extern "C" {
#endif
void *kViewModelKey = &kViewModelKey;
#ifdef __cplusplus
}
#endif

static id dyyyRemoteConfigChangedToken = nil;
static char kDYYYWeatherViewGestureInstalledKey;
static char kDYYYWeatherSubviewGestureInstalledKey;
static char kDYYYSearchControllerKey;
static NSString *const kDYYYAlbumMediaDescriptionSettingIdentifier = DYYY_ALBUM_MEDIA_DESCRIPTION_KEY;

typedef NSArray<AWESettingSectionModel *> * (^DYYYSectionBuilderBlock)(void);

// ===== 插件设置顶部模糊搜索实现 =====
static NSString *DYYYNormalizeSearchText(NSString *text) {
    if (text.length == 0) {
        return @"";
    }
    NSString *lower = [[text lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableString *compact = [NSMutableString stringWithCapacity:lower.length];
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    for (NSUInteger i = 0; i < lower.length; i++) {
        unichar ch = [lower characterAtIndex:i];
        if (![ws characterIsMember:ch]) {
            [compact appendFormat:@"%C", ch];
        }
    }
    return compact;
}

static void DYYYExtractPinyin(NSString *text, NSString *__autoreleasing *outFull, NSString *__autoreleasing *outInitials) {
    if (text.length == 0) {
        if (outFull) *outFull = @"";
        if (outInitials) *outInitials = @"";
        return;
    }
    NSMutableString *mutableText = [text mutableCopy];
    CFStringTransform((__bridge CFMutableStringRef)mutableText, NULL, kCFStringTransformToLatin, NO);
    CFStringTransform((__bridge CFMutableStringRef)mutableText, NULL, kCFStringTransformStripCombiningMarks, NO);
    NSString *lower = [mutableText lowercaseString];
    NSArray<NSString *> *parts = [lower componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableString *full = [NSMutableString stringWithCapacity:lower.length];
    NSMutableString *initials = [NSMutableString stringWithCapacity:parts.count];
    for (NSString *part in parts) {
        if (part.length == 0) continue;
        [full appendString:part];
        unichar first = [part characterAtIndex:0];
        if ((first >= 'a' && first <= 'z') || (first >= '0' && first <= '9')) {
            [initials appendFormat:@"%C", first];
        }
    }
    if (outFull) *outFull = [full copy];
    if (outInitials) *outInitials = [initials copy];
}

// 跳字有序模糊匹配（返回 >0 表示匹配成功，字符越紧凑得分越高）
static NSInteger DYYYSubsequenceMatchScore(NSString *query, NSString *target, NSInteger baseScore) {
    NSUInteger qLen = query.length;
    NSUInteger tLen = target.length;
    if (qLen == 0 || tLen == 0 || qLen > tLen) {
        return 0;
    }
    NSUInteger qi = 0;
    NSInteger firstPos = -1;
    NSInteger lastPos = -1;
    NSInteger consecutiveBonus = 0;
    NSInteger prevPos = -2;

    for (NSUInteger ti = 0; ti < tLen && qi < qLen; ti++) {
        if ([target characterAtIndex:ti] == [query characterAtIndex:qi]) {
            if (firstPos < 0) {
                firstPos = (NSInteger)ti;
            }
            if ((NSInteger)ti == prevPos + 1) {
                consecutiveBonus += 10;
            }
            prevPos = (NSInteger)ti;
            lastPos = (NSInteger)ti;
            qi++;
        }
    }
    if (qi < qLen) {
        return 0;
    }
    NSInteger span = (lastPos - firstPos + 1);
    NSInteger gapPenalty = (span - (NSInteger)qLen) * 8;
    NSInteger score = baseScore + consecutiveBonus - gapPenalty;
    return score > 40 ? score : 40;
}

// 无序字符集合模糊匹配（如输入「透底栏」匹配「自定义底栏透明度」）
static BOOL DYYYAllCharsPresentInTarget(NSString *query, NSString *target) {
    if (query.length < 2 || target.length < query.length) {
        return NO;
    }
    for (NSUInteger i = 0; i < query.length; i++) {
        NSString *chStr = [query substringWithRange:NSMakeRange(i, 1)];
        if ([target rangeOfString:chStr].location == NSNotFound) {
            return NO;
        }
    }
    return YES;
}

@interface DYYYSettingsSearchEntry : NSObject
@property(nonatomic, strong) AWESettingItemModel *item;
@property(nonatomic, copy) NSString *categoryTitle;
@property(nonatomic, copy) NSString *sectionTitle;
@property(nonatomic, copy) NSString *titleNorm;
@property(nonatomic, copy) NSString *subTitleNorm;
@property(nonatomic, copy) NSString *pathNorm;
@property(nonatomic, copy) NSString *identifierNorm;
@property(nonatomic, copy) NSString *titlePinyin;
@property(nonatomic, copy) NSString *titleInitials;
@property(nonatomic, copy) NSString *subTitlePinyin;
@property(nonatomic, copy) NSString *subTitleInitials;
@property(nonatomic, copy) NSString *pathPinyin;
@property(nonatomic, copy) NSString *pathInitials;
@end

@implementation DYYYSettingsSearchEntry
@end

@interface DYYYSettingsSearchController : NSObject <UITextFieldDelegate>
@property(nonatomic, weak) AWESettingBaseViewController *settingsVC;
@property(nonatomic, weak) AWESettingsViewModel *viewModel;
@property(nonatomic, copy) NSArray<AWESettingSectionModel *> *defaultSections;
@property(nonatomic, copy) NSArray<NSDictionary *> *categoryBuilders;
@property(nonatomic, copy) NSArray<AWESettingSectionModel *> *extraRootSections;
@property(nonatomic, strong) NSArray<DYYYSettingsSearchEntry *> *cachedEntries;
@property(nonatomic, strong) UIView *headerContainer;
@property(nonatomic, strong) UIView *searchPillView;
@property(nonatomic, strong) UITextField *searchField;
@property(nonatomic, strong) UIButton *cancelButton;
@property(nonatomic, strong) NSLayoutConstraint *pillTrailingToContainer;
@property(nonatomic, strong) NSLayoutConstraint *pillTrailingToCancel;
@property(nonatomic, assign) BOOL isSearchActive;
@property(nonatomic, assign) NSUInteger searchGeneration;
- (void)attachToSettingsVCIfNeeded;
- (void)syncHeaderWidthIfNeeded;
- (void)refreshActiveSearchIfNeeded;
@end

@implementation DYYYSettingsSearchController

- (UIView *)buildHeaderViewWithWidth:(CGFloat)width {
    if (self.headerContainer) {
        return self.headerContainer;
    }
    CGFloat initWidth = width > 100.0 ? width : [UIScreen mainScreen].bounds.size.width;
    UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, initWidth, 56.0)];
    container.backgroundColor = [UIColor clearColor];
    container.autoresizingMask = UIViewAutoresizingFlexibleWidth;

    UIColor *pillBgColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
      return tc.userInterfaceStyle == UIUserInterfaceStyleDark
                 ? [UIColor colorWithWhite:1.0 alpha:0.12]
                 : [UIColor colorWithRed:0.93 green:0.93 blue:0.95 alpha:1.0];
    }];
    UIColor *textColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
      return tc.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor whiteColor] : [UIColor colorWithWhite:0.1 alpha:1.0];
    }];
    UIColor *placeholderColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
      return tc.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:1.0 alpha:0.45] : [UIColor colorWithWhite:0.45 alpha:1.0];
    }];

    UIView *pill = [[UIView alloc] init];
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    pill.backgroundColor = pillBgColor;
    pill.layer.cornerRadius = 10.0;
    pill.layer.masksToBounds = YES;
    [container addSubview:pill];

    UIImageView *iconView = [[UIImageView alloc] init];
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    iconView.tintColor = placeholderColor;
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:14.5 weight:UIImageSymbolWeightMedium];
        iconView.image = [UIImage systemImageNamed:@"magnifyingglass" withConfiguration:cfg];
    }
    [pill addSubview:iconView];

    UITextField *tf = [[UITextField alloc] init];
    tf.translatesAutoresizingMaskIntoConstraints = NO;
    tf.font = [UIFont systemFontOfSize:14.5];
    tf.textColor = textColor;
    tf.tintColor = [UIColor colorWithRed:0.996 green:0.173 blue:0.333 alpha:1.0];
    tf.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"模糊搜索功能（关键词 / 拼音 / 首字母）"
                                                               attributes:@{NSForegroundColorAttributeName : placeholderColor}];
    tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    tf.returnKeyType = UIReturnKeySearch;
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    tf.delegate = self;
    [tf addTarget:self action:@selector(searchTextDidChange:) forControlEvents:UIControlEventEditingChanged];
    [pill addSubview:tf];

    UIButton *cancelBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    cancelBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [cancelBtn setTitle:@"取消" forState:UIControlStateNormal];
    cancelBtn.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
    [cancelBtn setTitleColor:textColor forState:UIControlStateNormal];
    cancelBtn.alpha = 0.0;
    cancelBtn.hidden = YES;
    [cancelBtn addTarget:self action:@selector(cancelButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    [container addSubview:cancelBtn];

    self.pillTrailingToContainer = [pill.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-16.0];
    self.pillTrailingToCancel = [pill.trailingAnchor constraintEqualToAnchor:cancelBtn.leadingAnchor constant:-8.0];
    self.pillTrailingToCancel.active = NO;

    [NSLayoutConstraint activateConstraints:@[
        [pill.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:16.0],
        [pill.topAnchor constraintEqualToAnchor:container.topAnchor constant:8.0],
        [pill.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-8.0],
        self.pillTrailingToContainer,

        [iconView.leadingAnchor constraintEqualToAnchor:pill.leadingAnchor constant:11.0],
        [iconView.centerYAnchor constraintEqualToAnchor:pill.centerYAnchor],
        [iconView.widthAnchor constraintEqualToConstant:17.0],
        [iconView.heightAnchor constraintEqualToConstant:17.0],

        [tf.leadingAnchor constraintEqualToAnchor:iconView.trailingAnchor constant:7.0],
        [tf.trailingAnchor constraintEqualToAnchor:pill.trailingAnchor constant:-8.0],
        [tf.topAnchor constraintEqualToAnchor:pill.topAnchor],
        [tf.bottomAnchor constraintEqualToAnchor:pill.bottomAnchor],

        [cancelBtn.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-14.0],
        [cancelBtn.centerYAnchor constraintEqualToAnchor:pill.centerYAnchor],
        [cancelBtn.widthAnchor constraintEqualToConstant:42.0],
    ]];

    self.headerContainer = container;
    self.searchPillView = pill;
    self.searchField = tf;
    self.cancelButton = cancelBtn;
    return container;
}

- (void)attachToSettingsVCIfNeeded {
    AWESettingBaseViewController *vc = self.settingsVC;
    if (!vc || ![vc isViewLoaded]) {
        return;
    }
    UITableView *tv = nil;
    if ([vc respondsToSelector:@selector(tableView)]) {
        tv = vc.tableView;
    }
    if (![tv isKindOfClass:[UITableView class]]) {
        return;
    }
    UIView *header = [self buildHeaderViewWithWidth:tv.bounds.size.width];
    if (tv.tableHeaderView != header) {
        tv.tableHeaderView = header;
    }
    tv.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self syncHeaderWidthIfNeeded];
}

- (void)syncHeaderWidthIfNeeded {
    AWESettingBaseViewController *vc = self.settingsVC;
    if (!vc || ![vc isViewLoaded] || !self.headerContainer) {
        return;
    }
    UITableView *tv = [vc respondsToSelector:@selector(tableView)] ? vc.tableView : nil;
    if (![tv isKindOfClass:[UITableView class]]) {
        return;
    }
    CGFloat targetW = tv.bounds.size.width;
    if (targetW > 100.0 && fabs(self.headerContainer.frame.size.width - targetW) > 0.5) {
        CGRect f = self.headerContainer.frame;
        f.size.width = targetW;
        f.size.height = 56.0;
        self.headerContainer.frame = f;
        tv.tableHeaderView = self.headerContainer;
    }
}

- (void)setCancelVisible:(BOOL)visible animated:(BOOL)animated {
    if (visible) {
        self.cancelButton.hidden = NO;
    }
    void (^changes)(void) = ^{
      self.pillTrailingToContainer.active = !visible;
      self.pillTrailingToCancel.active = visible;
      self.cancelButton.alpha = visible ? 1.0 : 0.0;
      [self.headerContainer layoutIfNeeded];
    };
    void (^completion)(BOOL) = ^(BOOL finished) {
      if (!visible) {
          self.cancelButton.hidden = YES;
      }
    };
    if (animated) {
        [UIView animateWithDuration:0.2 animations:changes completion:completion];
    } else {
        changes();
        completion(YES);
    }
}

- (void)ensureSearchIndexBuilt {
    if (self.cachedEntries) {
        return;
    }
    NSMutableArray<DYYYSettingsSearchEntry *> *entries = [NSMutableArray array];
    NSMutableSet<NSString *> *seenKeys = [NSMutableSet set];

    void (^appendSections)(NSString *, NSArray<AWESettingSectionModel *> *) = ^(NSString *catTitle, NSArray<AWESettingSectionModel *> *sections) {
      for (AWESettingSectionModel *sec in sections) {
          if (![sec respondsToSelector:@selector(itemArray)]) continue;
          NSString *secTitle = ([sec respondsToSelector:@selector(sectionHeaderTitle)] && sec.sectionHeaderTitle.length > 0) ? sec.sectionHeaderTitle : @"";
          NSArray *items = sec.itemArray;
          for (id obj in items) {
              if (![obj isKindOfClass:%c(AWESettingItemModel)]) continue;
              AWESettingItemModel *item = (AWESettingItemModel *)obj;
              NSString *title = item.title ?: @"";
              if (title.length == 0) continue;
              NSString *ident = item.identifier ?: @"";
              NSString *dedupKey = [NSString stringWithFormat:@"%@|%@", ident, title];
              if ([seenKeys containsObject:dedupKey]) continue;
              [seenKeys addObject:dedupKey];

              NSString *sub = item.subTitle ?: @"";
              NSString *path = (secTitle.length > 0 && ![secTitle isEqualToString:catTitle])
                                   ? [NSString stringWithFormat:@"%@ · %@", catTitle, secTitle]
                                   : catTitle;

              DYYYSettingsSearchEntry *entry = [[DYYYSettingsSearchEntry alloc] init];
              entry.item = item;
              entry.categoryTitle = catTitle;
              entry.sectionTitle = secTitle;
              entry.titleNorm = DYYYNormalizeSearchText(title);
              entry.subTitleNorm = DYYYNormalizeSearchText(sub);
              entry.pathNorm = DYYYNormalizeSearchText(path);
              entry.identifierNorm = DYYYNormalizeSearchText(ident);

              NSString *tp = nil, *ti = nil;
              DYYYExtractPinyin(title, &tp, &ti);
              entry.titlePinyin = tp;
              entry.titleInitials = ti;

              NSString *sp = nil, *si = nil;
              DYYYExtractPinyin(sub, &sp, &si);
              entry.subTitlePinyin = sp;
              entry.subTitleInitials = si;

              NSString *pp = nil, *pi = nil;
              DYYYExtractPinyin(path, &pp, &pi);
              entry.pathPinyin = pp;
              entry.pathInitials = pi;

              [entries addObject:entry];
          }
      }
    };

    for (NSDictionary *catDef in self.categoryBuilders) {
        NSString *catTitle = catDef[@"title"] ?: @"";
        DYYYSectionBuilderBlock builder = catDef[@"builder"];
        if (builder) {
            NSArray<AWESettingSectionModel *> *sections = builder();
            appendSections(catTitle, sections);
        }
    }
    if (self.extraRootSections.count > 0) {
        appendSections(@"工具与关于", self.extraRootSections);
    }

    self.cachedEntries = [entries copy];
}

- (NSInteger)scoreEntry:(DYYYSettingsSearchEntry *)entry forTokens:(NSArray<NSString *> *)tokens {
    NSInteger totalScore = 0;
    for (NSString *token in tokens) {
        NSInteger best = 0;
        if ([entry.titleNorm isEqualToString:token]) {
            best = 1000;
        } else if ([entry.titleNorm hasPrefix:token]) {
            best = 650;
        } else if ([entry.titleNorm containsString:token]) {
            best = 460;
        }

        if (best < 360 && entry.titleInitials.length > 0) {
            if ([entry.titleInitials hasPrefix:token]) {
                best = MAX(best, 360);
            } else if ([entry.titleInitials containsString:token]) {
                best = MAX(best, 310);
            }
        }
        if (best < 340 && entry.titlePinyin.length > 0) {
            if ([entry.titlePinyin hasPrefix:token]) {
                best = MAX(best, 340);
            } else if ([entry.titlePinyin containsString:token]) {
                best = MAX(best, 290);
            }
        }
        if (best < 280) {
            NSInteger subseq = DYYYSubsequenceMatchScore(token, entry.titleNorm, 240);
            if (subseq > best) best = subseq;
        }
        if (best < 260 && entry.subTitleNorm.length > 0 && [entry.subTitleNorm containsString:token]) {
            best = 260;
        }
        if (best < 200 && entry.subTitleInitials.length > 0 && [entry.subTitleInitials containsString:token]) {
            best = 200;
        }
        if (best < 190 && entry.subTitlePinyin.length > 0 && [entry.subTitlePinyin containsString:token]) {
            best = 190;
        }
        if (best < 170 && entry.pathNorm.length > 0 &&
            ([entry.pathNorm containsString:token] || [entry.pathPinyin containsString:token] || [entry.pathInitials containsString:token])) {
            best = 170;
        }
        if (best < 150 && entry.identifierNorm.length > 0 && [entry.identifierNorm containsString:token]) {
            best = 150;
        }
        if (best < 140 && entry.titleInitials.length > 0) {
            NSInteger pySub = DYYYSubsequenceMatchScore(token, entry.titleInitials, 140);
            if (pySub > best) best = pySub;
        }
        if (best < 130 && entry.subTitleNorm.length > 0) {
            NSInteger subSubseq = DYYYSubsequenceMatchScore(token, entry.subTitleNorm, 130);
            if (subSubseq > best) best = subSubseq;
        }
        if (best == 0 && DYYYAllCharsPresentInTarget(token, entry.titleNorm)) {
            best = 95;
        }
        if (best == 0 && entry.subTitleNorm.length > 0 && DYYYAllCharsPresentInTarget(token, entry.subTitleNorm)) {
            best = 55;
        }

        if (best == 0) {
            return 0;
        }
        totalScore += best;
    }
    return totalScore;
}

- (void)reloadTableWithSections:(NSArray<AWESettingSectionModel *> *)sections {
    AWESettingBaseViewController *vc = self.settingsVC;
    AWESettingsViewModel *vm = self.viewModel;
    if (!vc || !vm) return;

    vm.sectionDataArray = sections;
    if ([vc respondsToSelector:@selector(itemModelToControllerMap)]) {
        NSMutableDictionary *map = [vc valueForKey:@"itemModelToControllerMap"];
        if ([map isKindOfClass:[NSMutableDictionary class]]) {
            [map removeAllObjects];
        }
    }
    if ([vc isViewLoaded] && [vc respondsToSelector:@selector(tableView)]) {
        [vc.tableView reloadData];
    }
}

- (void)performSearchWithRawQuery:(NSString *)rawQuery {
    NSString *trimmed = [rawQuery stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        if (self.isSearchActive) {
            self.isSearchActive = NO;
            self.cachedEntries = nil;
            [self reloadTableWithSections:self.defaultSections];
        }
        return;
    }

    self.isSearchActive = YES;
    [self ensureSearchIndexBuilt];

    // 拆分多关键词；若含中文输入法拼音空格（如全 ASCII 字母空格），同时支持紧凑匹配
    NSArray<NSString *> *rawParts = [[trimmed lowercaseString] componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    BOOL allSingleAsciiLetters = (rawParts.count > 1);
    for (NSString *p in rawParts) {
        if (p.length == 0) continue;
        [tokens addObject:p];
        if (p.length > 2) {
            allSingleAsciiLetters = NO;
        } else {
            for (NSUInteger i = 0; i < p.length; i++) {
                unichar c = [p characterAtIndex:i];
                if (c < 'a' || c > 'z') {
                    allSingleAsciiLetters = NO;
                    break;
                }
            }
        }
    }
    if (tokens.count == 0) {
        return;
    }
    NSString *compactQuery = DYYYNormalizeSearchText(trimmed);

    NSMutableArray<NSDictionary *> *scored = [NSMutableArray array];
    for (DYYYSettingsSearchEntry *entry in self.cachedEntries) {
        NSInteger score = [self scoreEntry:entry forTokens:tokens];
        if (score == 0 && allSingleAsciiLetters && compactQuery.length > 0) {
            score = [self scoreEntry:entry forTokens:@[ compactQuery ]];
        }
        if (score > 0) {
            [scored addObject:@{@"entry" : entry, @"score" : @(score)}];
        }
    }

    [scored sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
      return [b[@"score"] compare:a[@"score"]];
    }];

    if (scored.count == 0) {
        AWESettingItemModel *emptyItem = [[%c(AWESettingItemModel) alloc] init];
        emptyItem.identifier = @"DYYYSearchEmptyPlaceholder";
        emptyItem.title = [NSString stringWithFormat:@"未找到与「%@」相关的功能", trimmed];
        emptyItem.subTitle = @"试试更简短的关键词、功能备注词或拼音首字母（如：毛玻璃、加号、mbl）";
        emptyItem.detail = @"";
        emptyItem.type = 0;
        emptyItem.svgIconImageName = @"ic_magnifyingglass_outlined_20";
        emptyItem.cellType = 20;
        emptyItem.colorStyle = 0;
        emptyItem.isEnable = NO;

        AWESettingSectionModel *emptySec = [DYYYSettingsHelper createSectionWithTitle:@"搜索结果 (0)" items:@[ emptyItem ]];
        [self reloadTableWithSections:@[ emptySec ]];
        return;
    }

    // 按高分出现顺序分组展示（每组标题直接标明所属路径，如「隐藏设置 · 提示与位置信息」）
    NSMutableArray<NSString *> *groupOrder = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableArray<AWESettingItemModel *> *> *groupItems = [NSMutableDictionary dictionary];
    for (NSDictionary *row in scored) {
        DYYYSettingsSearchEntry *entry = row[@"entry"];
        NSString *groupKey = (entry.sectionTitle.length > 0 && ![entry.sectionTitle isEqualToString:entry.categoryTitle])
                                 ? [NSString stringWithFormat:@"%@ · %@", entry.categoryTitle, entry.sectionTitle]
                                 : entry.categoryTitle;
        NSMutableArray<AWESettingItemModel *> *arr = groupItems[groupKey];
        if (!arr) {
            arr = [NSMutableArray array];
            groupItems[groupKey] = arr;
            [groupOrder addObject:groupKey];
        }
        [arr addObject:entry.item];
    }

    NSMutableArray<AWESettingSectionModel *> *resultSections = [NSMutableArray arrayWithCapacity:groupOrder.count];
    for (NSUInteger i = 0; i < groupOrder.count; i++) {
        NSString *groupKey = groupOrder[i];
        NSString *headerTitle = (i == 0)
                                    ? [NSString stringWithFormat:@"搜索结果（共 %lu 项）· %@", (unsigned long)scored.count, groupKey]
                                    : groupKey;
        AWESettingSectionModel *sec = [DYYYSettingsHelper createSectionWithTitle:headerTitle items:groupItems[groupKey]];
        [resultSections addObject:sec];
    }

    [self reloadTableWithSections:resultSections];
}

- (void)refreshActiveSearchIfNeeded {
    if (!self.isSearchActive) return;
    NSString *cur = self.searchField.text ?: @"";
    self.cachedEntries = nil;
    [self performSearchWithRawQuery:cur];
}

- (void)searchTextDidChange:(UITextField *)textField {
    NSString *text = textField.text ?: @"";
    [self setCancelVisible:(textField.isFirstResponder || text.length > 0) animated:YES];

    NSUInteger gen = ++self.searchGeneration;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(80 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
      __strong typeof(weakSelf) strongSelf = weakSelf;
      if (!strongSelf || strongSelf.searchGeneration != gen) {
          return;
      }
      [strongSelf performSearchWithRawQuery:strongSelf.searchField.text ?: @""];
    });
}

- (void)cancelButtonTapped:(UIButton *)sender {
    self.searchGeneration++;
    self.searchField.text = @"";
    [self.searchField resignFirstResponder];
    [self setCancelVisible:NO animated:YES];
    if (self.isSearchActive) {
        self.isSearchActive = NO;
        self.cachedEntries = nil;
        [self reloadTableWithSections:self.defaultSections];
    }
}

- (void)textFieldDidBeginEditing:(UITextField *)textField {
    [self setCancelVisible:YES animated:YES];
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    if (textField.text.length == 0) {
        [self setCancelVisible:NO animated:YES];
    }
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    self.searchGeneration++;
    [self performSearchWithRawQuery:textField.text ?: @""];
    return YES;
}

@end

static void DYYYRemoveRemoteConfigObserver(void) {
    if (dyyyRemoteConfigChangedToken) {
        [[NSNotificationCenter defaultCenter] removeObserver:dyyyRemoteConfigChangedToken];
        dyyyRemoteConfigChangedToken = nil;
    }
}
%hook AWESettingBaseViewController
- (BOOL)useCardUIStyle {
    return YES;
}

- (AWESettingBaseViewModel *)viewModel {
    AWESettingBaseViewModel *original = %orig;
    if (!original)
        return objc_getAssociatedObject(self, &kViewModelKey);
    return original;
}

- (void)viewDidLoad {
    %orig;
    DYYYSettingsSearchController *searchCtrl = objc_getAssociatedObject(self, &kDYYYSearchControllerKey);
    if (searchCtrl) {
        [searchCtrl attachToSettingsVCIfNeeded];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    DYYYSettingsSearchController *searchCtrl = objc_getAssociatedObject(self, &kDYYYSearchControllerKey);
    if (searchCtrl) {
        [searchCtrl attachToSettingsVCIfNeeded];
        [searchCtrl refreshActiveSearchIfNeeded];
    }
}

- (void)viewDidLayoutSubviews {
    %orig;
    DYYYSettingsSearchController *searchCtrl = objc_getAssociatedObject(self, &kDYYYSearchControllerKey);
    if (searchCtrl) {
        [searchCtrl syncHeaderWidthIfNeeded];
    }
}

- (void)dealloc {
    DYYYRemoveRemoteConfigObserver();
    %orig;
}
%end

// 隐藏掉天气Label
%hook AWELeftSideBarWeatherLabel
- (id)initWithFrame:(CGRect)frame {
    id orig = %orig;
    self.hidden = YES;
    return orig;
}

- (void)drawTextInRect:(CGRect)rect {
    // 不做任何绘制，彻底隐藏
}
%end

%hook AWELeftSideBarWeatherView
- (void)layoutSubviews {
    %orig;
    self.hidden = YES;
}
%end

// 41.7.0 适配：首页左侧边栏与「我的」页右侧边栏顶栏左端统一采用圆角胶囊风格的「⚙ DYYY」快捷入口
static UIView *DYYYFindSideBarCapsuleSettingButtonInView(UIView *rootView, UIView *coordView) {
    if (!rootView) {
        return nil;
    }
    Class cap1 = NSClassFromString(@"AWELeftSideBarTopIconCapsuleView");
    Class cap2 = NSClassFromString(@"AWELeftSideBarTopRightLayoutCapsuleView");
    if ((cap1 && [rootView isKindOfClass:cap1]) || (cap2 && [rootView isKindOfClass:cap2])) {
        CGRect rect = [rootView convertRect:rootView.bounds toView:coordView];
        if (rect.size.height >= 20.0 && rect.size.height <= 48.0 && rect.origin.y < 140.0) {
            return rootView;
        }
    }
    NSString *acc = rootView.accessibilityLabel ?: @"";
    if ([acc isEqualToString:@"设置"] || [acc isEqualToString:@"扫一扫"]) {
        CGRect rect = [rootView convertRect:rootView.bounds toView:coordView];
        if (rect.size.height >= 16.0 && rect.size.height <= 48.0 && rect.origin.y < 140.0) {
            return rootView;
        }
    }
    for (UIView *sub in rootView.subviews) {
        if (sub.tag == 232324 || sub.tag == 232323) {
            continue;
        }
        UIView *found = DYYYFindSideBarCapsuleSettingButtonInView(sub, coordView);
        if (found) {
            return found;
        }
    }
    return nil;
}

static void DYYYEnsureCapsuleSideBarDYYYButton(UIView *hostView, id targetObj, SEL actionSel, UIView *refCapsuleView) {
    if (!hostView || hostView.bounds.size.width <= 0) {
        return;
    }

    UIView *legacyBtn = [hostView viewWithTag:232323];
    if (legacyBtn) {
        [legacyBtn removeFromSuperview];
    }

    UIButton *dyyyBtn = (UIButton *)[hostView viewWithTag:232324];
    if (!dyyyBtn) {
        dyyyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        dyyyBtn.tag = 232324;
        dyyyBtn.accessibilityLabel = @"DYYYSettingsButton";
        dyyyBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        [dyyyBtn setTitle:@"DYYY" forState:UIControlStateNormal];
        if (@available(iOS 13.0, *)) {
            UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightMedium];
            UIImage *gearImg = [UIImage systemImageNamed:@"gearshape" withConfiguration:symCfg];
            if (gearImg) {
                [dyyyBtn setImage:gearImg forState:UIControlStateNormal];
                dyyyBtn.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
                dyyyBtn.titleEdgeInsets = UIEdgeInsetsMake(0, 3, 0, -3);
            }
        }
        [dyyyBtn addTarget:targetObj action:actionSel forControlEvents:UIControlEventTouchUpInside];
        [hostView addSubview:dyyyBtn];
    }

    BOOL isDark = [DYYYUtils isDarkMode];
    UIColor *fgColor = isDark ? [UIColor whiteColor] : [UIColor colorWithWhite:0.1 alpha:1.0];
    UIColor *bgColor = isDark ? [UIColor colorWithRed:0.18 green:0.18 blue:0.19 alpha:1.0] : [UIColor whiteColor];
    dyyyBtn.tintColor = fgColor;
    [dyyyBtn setTitleColor:fgColor forState:UIControlStateNormal];
    dyyyBtn.backgroundColor = bgColor;

    CGFloat btnH = 34.0;
    CGFloat btnY = hostView.safeAreaInsets.top > 0 ? (hostView.safeAreaInsets.top + 8.0) : 56.0;
    CGFloat btnX = 16.0;
    CGFloat btnW = 84.0;

    UIView *refView = refCapsuleView ?: DYYYFindSideBarCapsuleSettingButtonInView(hostView, hostView);
    if (refView && refView.bounds.size.height > 0) {
        CGRect refRect = [refView convertRect:refView.bounds toView:hostView];
        if (refRect.size.height >= 16.0 && refRect.size.height <= 48.0 && refRect.origin.y >= 2.0) {
            btnH = MAX(34.0, refRect.size.height);
            btnY = CGRectGetMidY(refRect) - btnH / 2.0;
        }
        if (refRect.origin.x > btnX + 60.0) {
            btnW = MIN(88.0, refRect.origin.x - btnX - 10.0);
        }
    }

    dyyyBtn.frame = CGRectMake(btnX, btnY, btnW, btnH);
    dyyyBtn.layer.cornerRadius = btnH / 2.0;
    dyyyBtn.layer.masksToBounds = YES;
    [hostView bringSubviewToFront:dyyyBtn];
}

@interface AWELeftSideBarTopIconHorizontalView : UIView
@end

%hook AWELeftSideBarTopIconHorizontalView

- (void)didMoveToSuperview {
    %orig;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (![self.accessibilityLabel isEqualToString:@"设置"]) {
            return;
        }
        UIViewController *vc = [DYYYSettingsHelper findViewController:self];
        UIView *hostView = ([vc isKindOfClass:%c(AWELeftSideBarViewController)] && ((AWELeftSideBarViewController *)vc).contentView)
                               ? ((AWELeftSideBarViewController *)vc).contentView
                               : (self.superview.superview.superview ?: self.superview);
        DYYYEnsureCapsuleSideBarDYYYButton(hostView, self, @selector(dyyyButtonTapped), self);
    });
}

- (void)layoutSubviews {
    %orig;
    if (![self.accessibilityLabel isEqualToString:@"设置"]) {
        return;
    }
    UIViewController *vc = [DYYYSettingsHelper findViewController:self];
    UIView *hostView = ([vc isKindOfClass:%c(AWELeftSideBarViewController)] && ((AWELeftSideBarViewController *)vc).contentView)
                           ? ((AWELeftSideBarViewController *)vc).contentView
                           : (self.superview.superview.superview ?: self.superview);
    DYYYEnsureCapsuleSideBarDYYYButton(hostView, self, @selector(dyyyButtonTapped), self);
}

%new
- (void)dyyyButtonTapped {
    UIViewController *targetVC = [DYYYSettingsHelper findViewController:self];
    if (!targetVC) {
        UIWindow *activeWindow = [DYYYUtils getActiveWindow];
        targetVC = activeWindow.rootViewController ?: [DYYYUtils topView];
        while (targetVC.presentedViewController) {
            targetVC = targetVC.presentedViewController;
        }
    }
    BOOL hasAgreed = [DYYYSettingsHelper getUserDefaults:@"DYYYUserAgreementAccepted"];
    showDYYYSettingsVC(targetVC, hasAgreed);
}
%end

@interface AWELeftSideBarTopRightLayoutView : UIView
@end

%hook AWELeftSideBarTopRightLayoutView

- (void)didMoveToSuperview {
    %orig;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (![self.accessibilityLabel isEqualToString:@"设置"]) {
            return;
        }
        UIViewController *vc = [DYYYSettingsHelper findViewController:self];
        UIView *hostView = ([vc isKindOfClass:%c(AWELeftSideBarViewController)] && ((AWELeftSideBarViewController *)vc).contentView)
                               ? ((AWELeftSideBarViewController *)vc).contentView
                               : (self.superview.superview.superview ?: self.superview);
        DYYYEnsureCapsuleSideBarDYYYButton(hostView, self, @selector(dyyyButtonTapped), self);
    });
}

- (void)layoutSubviews {
    %orig;
    if (![self.accessibilityLabel isEqualToString:@"设置"]) {
        return;
    }
    UIViewController *vc = [DYYYSettingsHelper findViewController:self];
    UIView *hostView = ([vc isKindOfClass:%c(AWELeftSideBarViewController)] && ((AWELeftSideBarViewController *)vc).contentView)
                           ? ((AWELeftSideBarViewController *)vc).contentView
                           : (self.superview.superview.superview ?: self.superview);
    DYYYEnsureCapsuleSideBarDYYYButton(hostView, self, @selector(dyyyButtonTapped), self);
}

%new
- (void)dyyyButtonTapped {
    UIViewController *targetVC = [DYYYSettingsHelper findViewController:self];
    if (!targetVC) {
        UIWindow *activeWindow = [DYYYUtils getActiveWindow];
        targetVC = activeWindow.rootViewController ?: [DYYYUtils topView];
        while (targetVC.presentedViewController) {
            targetVC = targetVC.presentedViewController;
        }
    }
    BOOL hasAgreed = [DYYYSettingsHelper getUserDefaults:@"DYYYUserAgreementAccepted"];
    showDYYYSettingsVC(targetVC, hasAgreed);
}
%end

%hook AWELeftSideBarTopIconCapsuleView

- (void)layoutSubviews {
    %orig;
    NSString *labelText = ([self respondsToSelector:@selector(label)] && self.label) ? (self.label.text ?: @"") : @"";
    if (![self.accessibilityLabel isEqualToString:@"设置"] && ![labelText isEqualToString:@"设置"]) {
        return;
    }
    UIViewController *vc = [DYYYSettingsHelper findViewController:self];
    UIView *hostView = ([vc isKindOfClass:%c(AWELeftSideBarViewController)] && ((AWELeftSideBarViewController *)vc).contentView)
                           ? ((AWELeftSideBarViewController *)vc).contentView
                           : (self.superview.superview.superview ?: self.superview);
    DYYYEnsureCapsuleSideBarDYYYButton(hostView, self, @selector(dyyy_capsuleDYYYButtonTapped), self);
}

%new
- (void)dyyy_capsuleDYYYButtonTapped {
    UIViewController *targetVC = [DYYYSettingsHelper findViewController:self];
    if (!targetVC) {
        UIWindow *activeWindow = [DYYYUtils getActiveWindow];
        targetVC = activeWindow.rootViewController ?: [DYYYUtils topView];
        while (targetVC.presentedViewController) {
            targetVC = targetVC.presentedViewController;
        }
    }
    BOOL hasAgreed = [DYYYSettingsHelper getUserDefaults:@"DYYYUserAgreementAccepted"];
    showDYYYSettingsVC(targetVC, hasAgreed);
}

%end

%hook AWELeftSideBarTopRightLayoutCapsuleView

- (void)layoutSubviews {
    %orig;
    NSString *labelText = ([self respondsToSelector:@selector(label)] && self.label) ? (self.label.text ?: @"") : @"";
    if (![self.accessibilityLabel isEqualToString:@"设置"] && ![labelText isEqualToString:@"设置"]) {
        return;
    }
    UIViewController *vc = [DYYYSettingsHelper findViewController:self];
    UIView *hostView = ([vc isKindOfClass:%c(AWELeftSideBarViewController)] && ((AWELeftSideBarViewController *)vc).contentView)
                           ? ((AWELeftSideBarViewController *)vc).contentView
                           : (self.superview.superview.superview ?: self.superview);
    DYYYEnsureCapsuleSideBarDYYYButton(hostView, self, @selector(dyyy_capsuleDYYYButtonTapped), self);
}

%new
- (void)dyyy_capsuleDYYYButtonTapped {
    UIViewController *targetVC = [DYYYSettingsHelper findViewController:self];
    if (!targetVC) {
        UIWindow *activeWindow = [DYYYUtils getActiveWindow];
        targetVC = activeWindow.rootViewController ?: [DYYYUtils topView];
        while (targetVC.presentedViewController) {
            targetVC = targetVC.presentedViewController;
        }
    }
    BOOL hasAgreed = [DYYYSettingsHelper getUserDefaults:@"DYYYUserAgreementAccepted"];
    showDYYYSettingsVC(targetVC, hasAgreed);
}

%end

%hook AWELeftSideBarViewController

%new
- (void)dyyy_ensureRightSideBarCapsuleDYYYButton {
    UIView *hostView = ([self respondsToSelector:@selector(contentView)] && self.contentView) ? self.contentView : self.view;
    if (!hostView) {
        return;
    }
    UIView *refCap = DYYYFindSideBarCapsuleSettingButtonInView(hostView, hostView);
    DYYYEnsureCapsuleSideBarDYYYButton(hostView, self, @selector(dyyy_rightSideBarDYYYButtonTapped), refCap);
}

%new
- (void)dyyy_rightSideBarDYYYButtonTapped {
    UIViewController *targetVC = self;
    if (!targetVC.view.window) {
        UIWindow *activeWindow = [DYYYUtils getActiveWindow];
        targetVC = activeWindow.rootViewController ?: [DYYYUtils topView];
        while (targetVC.presentedViewController) {
            targetVC = targetVC.presentedViewController;
        }
    }
    BOOL hasAgreed = [DYYYSettingsHelper getUserDefaults:@"DYYYUserAgreementAccepted"];
    showDYYYSettingsVC(targetVC, hasAgreed);
}

- (void)viewDidLoad {
    %orig;
    [self dyyy_ensureRightSideBarCapsuleDYYYButton];
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [self dyyy_ensureRightSideBarCapsuleDYYYButton];
}

- (void)viewDidLayoutSubviews {
    %orig;
    [self dyyy_ensureRightSideBarCapsuleDYYYButton];
}

- (void)onLeftSideBarDidOpen {
    %orig;
    [self dyyy_ensureRightSideBarCapsuleDYYYButton];
}

%end

%hook AWEHPProfileSideBarViewController

%new
- (void)dyyy_ensureProfileSideBarDYYYButton {
    UIView *hostView = ([self respondsToSelector:@selector(containerView)] && self.containerView) ? self.containerView : self.view;
    DYYYEnsureCapsuleSideBarDYYYButton(hostView, self, @selector(dyyy_profileSideBarDYYYButtonTapped), nil);
}

%new
- (void)dyyy_profileSideBarDYYYButtonTapped {
    UIViewController *targetVC = self;
    if (!targetVC.view.window) {
        UIWindow *activeWindow = [DYYYUtils getActiveWindow];
        targetVC = activeWindow.rootViewController ?: [DYYYUtils topView];
        while (targetVC.presentedViewController) {
            targetVC = targetVC.presentedViewController;
        }
    }
    BOOL hasAgreed = [DYYYSettingsHelper getUserDefaults:@"DYYYUserAgreementAccepted"];
    showDYYYSettingsVC(targetVC, hasAgreed);
}

- (void)viewDidLoad {
    %orig;
    [self dyyy_ensureProfileSideBarDYYYButton];
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [self dyyy_ensureProfileSideBarDYYYButton];
}

- (void)viewDidLayoutSubviews {
    %orig;
    [self dyyy_ensureProfileSideBarDYYYButton];
}

%end

%hook AWELeftSideBarEntranceView
- (void)leftSideBarEntranceViewTapped:(UITapGestureRecognizer *)gesture {
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYEntrance"]) {
        %orig;
        return;
    }

    UIViewController *feedVC = [DYYYSettingsHelper findViewController:self];
    if (![feedVC isKindOfClass:%c(AWEFeedContainerViewController)]) {
        UIWindow *activeWindow = [DYYYUtils getActiveWindow];
        feedVC = activeWindow.rootViewController ?: [DYYYUtils topView];
        while (feedVC && ![feedVC isKindOfClass:%c(AWEFeedContainerViewController)]) {
            feedVC = feedVC.presentedViewController;
        }
    }

    if (feedVC) {
        [DYYYSettingsHelper openSettingsWithViewController:feedVC];
    } else {
        %orig;
    }
}
%end

%hook UIView
%new
+ (void)openDYYYSettingsFromSender:(UITapGestureRecognizer *)sender {
    UIView *targetView = objc_getAssociatedObject(sender, "targetView");
    if (targetView) {
        [DYYYSettingsHelper openSettingsFromView:targetView];
    }
}
%end

#ifdef __cplusplus
extern "C"
#endif
void showDYYYSettingsVC(UIViewController *rootVC, BOOL hasAgreed) {
    AWESettingBaseViewController *settingsVC = [[%c(AWESettingBaseViewController) alloc] init];
    if (!hasAgreed) {
        [DYYYSettingsHelper showAboutDialog:@"用户协议"
                                    message:@"本插件为开源项目\n仅供学习交流用途\n如有侵权请联系, GitHub 仓库：huami1314/DYYY\n请遵守当地法律法规, "
                                            @"逆向工程仅为学习目的\n盗用源码进行商业用途/发布但未标记开源项目必究\n详情请参阅项目内 MIT 许可证\n\n请输入\"我已阅读并同意继续使用\"以继续"
                                  onConfirm:^{
                                    [DYYYSettingsHelper showUserAgreementAlert];
                                  }];
    }

    // 等待视图加载并使用KVO安全访问属性
    dispatch_async(dispatch_get_main_queue(), ^{
      if ([settingsVC.view isKindOfClass:[UIView class]]) {
          for (UIView *subview in settingsVC.view.subviews) {
              if ([subview isKindOfClass:%c(AWENavigationBar)]) {
                  AWENavigationBar *navigationBar = (AWENavigationBar *)subview;
                  if ([navigationBar respondsToSelector:@selector(titleLabel)]) {
                      navigationBar.titleLabel.text = DYYY_NAME;
                  }
                  break;
              }
          }
      }
    });

    AWESettingsViewModel *viewModel = [[%c(AWESettingsViewModel) alloc] init];
    viewModel.colorStyle = 0;

    // 创建主分类列表
    AWESettingSectionModel *mainSection = [[%c(AWESettingSectionModel) alloc] init];
    mainSection.sectionHeaderTitle = @"功能";
    mainSection.sectionHeaderHeight = 40;
    mainSection.type = 0;
    NSMutableArray<AWESettingItemModel *> *mainItems = [NSMutableArray array];
    NSMutableArray<NSDictionary *> *searchableCategoryBuilders = [NSMutableArray array];

    // 创建基本设置分类项
    AWESettingItemModel *basicSettingItem = [[%c(AWESettingItemModel) alloc] init];
    basicSettingItem.identifier = @"DYYYBasicSettings";
    basicSettingItem.title = @"基本设置";
    basicSettingItem.type = 0;
    basicSettingItem.svgIconImageName = @"ic_gearsimplify_outlined_20";
    basicSettingItem.cellType = 26;
    basicSettingItem.colorStyle = 0;
    basicSettingItem.isEnable = YES;
    DYYYSectionBuilderBlock buildBasicSections = ^NSArray<AWESettingSectionModel *> * {
      // 创建基本设置二级界面的设置项
      NSMutableDictionary *cellTapHandlers = [NSMutableDictionary dictionary];

      // 【外观设置】分类
      NSMutableArray<AWESettingItemModel *> *appearanceItems = [NSMutableArray array];
      NSArray *appearanceSettings = @[
          @{@"identifier" : @"DYYYEnableDanmuColor",
            @"title" : @"启用弹幕改色",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_dansquare_outlined_20"},
          @{
              @"identifier" : @"DYYYDanmuColor",
              @"title" : @"自定弹幕颜色",
              @"subTitle" : @"填入 random 使用随机颜色弹幕",
              @"detail" : @"十六进制",
              @"cellType" : @20,
              @"imageName" : @"ic_dansquarenut_outlined_20"
          },
          @{
              @"identifier" : @"DYYYDanmuRainbowRotating",
              @"title" : @"旋转彩虹弹幕",
              @"subTitle" : @"启用后将覆盖上面的自定义弹幕颜色",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_dansquarenut_outlined_20"
          }
      ];

      for (NSDictionary *dict in appearanceSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict cellTapHandlers:cellTapHandlers];
          [appearanceItems addObject:item];
      }

      // 【视频播放设置】分类
      NSMutableArray<AWESettingItemModel *> *videoItems = [NSMutableArray array];
      NSArray *videoSettings = @[
          @{
              @"identifier" : @"DYYYVideoBGColor",
              @"title" : @"视频背景颜色",
              @"subTitle" : @"可以自定义部分横屏视频的背景颜色",
              @"detail" : @"",
              @"cellType" : @20,
              @"imageName" : @"ic_tv_outlined_20"
          },
          @{
              @"identifier" : @"DYYYShowScheduleDisplay",
              @"title" : @"显示进度时长",
              @"subTitle" : @"强制显示所有视频的进度条和时长",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_playertime_outlined_20"
          },
          @{@"identifier" : @"DYYYScheduleStyle",
            @"title" : @"进度时长样式",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_playertime_outlined_20"},
          @{@"identifier" : @"DYYYProgressLabelColor",
            @"title" : @"进度标签颜色",
            @"detail" : @"十六进制",
            @"cellType" : @26,
            @"imageName" : @"ic_playertime_outlined_20"},
          @{@"identifier" : @"DYYYTimelineVerticalPosition",
            @"title" : @"进度纵轴位置",
            @"detail" : @"-12.5",
            @"cellType" : @26,
            @"imageName" : @"ic_playertime_outlined_20"},
          @{@"identifier" : @"DYYYHideVideoProgress",
            @"title" : @"隐藏视频进度",
            @"subTitle" : @"隐藏视频进度条",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_playertime_outlined_20"},
          @{
              @"identifier" : @"DYYYEnableAutoPlay",
              @"title" : @"启用自动播放",
              @"subTitle" : @"暂时仅支持推荐、搜索和个人主页的自动连播",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_play_outlined_12"
          },
          @{
              @"identifier" : @"DYYYEnableBackgroundListen",
              @"title" : @"启用后台播放",
              @"subTitle" : @"使受到后台播放限制的视频可以在后台继续播放",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_play_outlined_12"
          },
          @{
              @"identifier" : @"DYYYDisableCastVPNCheck",
              @"title" : @"忽略投屏 VPN 检测",
              @"subTitle" : @"开启后在连接 VPN 时也可以正常投屏",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_tv_outlined_20"
          },
          @{@"identifier" : @"DYYYDefaultSpeed",
            @"title" : @"设置默认倍速",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_speed_outlined_20"},
          @{@"identifier" : @"DYYYLongPressSpeed",
            @"title" : @"设置长按倍速",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_speed_outlined_20"},
          @{
              @"identifier" : @"DYYYEnableLongPressSpeedGesture",
              @"title" : @"上下控制倍速",
              @"subTitle" : @"长按时可通过上下滑动调整倍速",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_speed_outlined_20"
          },
          @{@"identifier" : @"DYYYEnableArea",
            @"title" : @"时间属地显示",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_location_outlined_20"},
          @{
              @"identifier" : @"DYYYGeonamesUsername",
              @"title" : @"国外解析账号",
              @"subTitle" : @"使用 Geonames.org 账号解析国外 IP 属地",
              @"detail" : @"",
              @"cellType" : @20,
              @"imageName" : @"ic_ip_outlined_12"
          },
          @{@"identifier" : @"DYYYLabelStyle",
            @"title" : @"文案标签样式",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_tag_outlined_20"},
          @{@"identifier" : @"DYYYLabelColor",
            @"title" : @"属地标签颜色",
            @"detail" : @"十六进制",
            @"cellType" : @26,
            @"imageName" : @"ic_location_outlined_20"},
          @{
              @"identifier" : @"DYYYEnableRandomGradient",
              @"title" : @"属地随机渐变",
              @"subTitle" : @"启用后将覆盖上面的属地标签颜色",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_location_outlined_20"
          }
      ];

      for (NSDictionary *dict in videoSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict cellTapHandlers:cellTapHandlers];

          if ([item.identifier isEqualToString:@"DYYYDefaultSpeed"]) {
              NSString *savedSpeed = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYDefaultSpeed"];
              item.detail = savedSpeed ?: @"1.0x";

              item.cellTappedBlock = ^{
                NSArray *speedOptions = @[ @"0.75x", @"1.0x", @"1.25x", @"1.5x", @"2.0x", @"2.5x", @"3.0x" ];

                [DYYYOptionsSelectionView showWithPreferenceKey:@"DYYYDefaultSpeed"
                                                   optionsArray:speedOptions
                                                     headerText:@"选择默认倍速"
                                                 onPresentingVC:topView()
                                               selectionChanged:^(NSString *selectedValue) {
                                                 item.detail = selectedValue;
                                                 [item refreshCell];
                                               }];
              };
          }

          else if ([item.identifier isEqualToString:@"DYYYLongPressSpeed"]) {
              NSString *savedSpeed = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYLongPressSpeed"];
              item.detail = savedSpeed ?: @"2.0x";

              item.cellTappedBlock = ^{
                NSArray *speedOptions = @[ @"0.75x", @"1.0x", @"1.25x", @"1.5x", @"2.0x", @"2.5x", @"3.0x" ];

                [DYYYOptionsSelectionView showWithPreferenceKey:@"DYYYLongPressSpeed"
                                                   optionsArray:speedOptions
                                                     headerText:@"选择右侧长按倍速"
                                                 onPresentingVC:topView()
                                               selectionChanged:^(NSString *selectedValue) {
                                                 item.detail = selectedValue;
                                                 [item refreshCell];
                                               }];
              };
          }

          else if ([item.identifier isEqualToString:@"DYYYScheduleStyle"]) {
              NSString *savedStyle = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYScheduleStyle"];
              item.detail = savedStyle ?: @"默认";
              item.cellTappedBlock = ^{
                NSArray *styleOptions = @[ @"进度条两侧上下", @"进度条左侧剩余", @"进度条左侧完整", @"进度条右侧剩余", @"进度条右侧完整" ];

                [DYYYOptionsSelectionView showWithPreferenceKey:@"DYYYScheduleStyle"
                                                   optionsArray:styleOptions
                                                     headerText:@"选择进度时长样式"
                                                 onPresentingVC:topView()
                                               selectionChanged:^(NSString *selectedValue) {
                                                 item.detail = selectedValue;
                                                 [item refreshCell];
                                               }];
              };
          }

          else if ([item.identifier isEqualToString:@"DYYYLabelStyle"]) {
              NSString *savedStyle = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYLabelStyle"];
              item.detail = savedStyle ?: @"默认";
              item.cellTappedBlock = ^{
                NSArray *styleOptions = @[ @"文案标签显示", @"文案标签隐藏", @"文案标签禁止跳转搜索" ];

                [DYYYOptionsSelectionView showWithPreferenceKey:@"DYYYLabelStyle"
                                                   optionsArray:styleOptions
                                                     headerText:@"选择文案标签样式"
                                                 onPresentingVC:topView()
                                               selectionChanged:^(NSString *selectedValue) {
                                                 item.detail = selectedValue;
                                                 [item refreshCell];
                                               }];
              };
          }

          [videoItems addObject:item];
      }
      // 【杂项设置】分类
      NSMutableArray<AWESettingItemModel *> *miscellaneousItems = [NSMutableArray array];
      NSArray *miscellaneousSettings = @[
          @{@"identifier" : @"DYYYLiveQuality",
            @"title" : @"默认直播画质",
            @"detail" : @"自动",
            @"cellType" : @26,
            @"imageName" : @"ic_video_outlined_20"},
          @{@"identifier" : @"DYYYEnableLiveRealCount",
            @"title" : @"直播真实人数",
            @"subTitle" : @"仅对 1 万人以上（显示“X万/10万+”）的直播间生效，还原为精确在线人数",
            @"detail" : @"",
            @"cellType" : @37, 
            @"imageName" : @"ic_video_outlined_20"},
            
          @{@"identifier" : @"DYYYCommentExactTime",
            @"title" : @"评论具体时间",
            @"subTitle" : @"开启后评论区将显示具体的发布时间而非相对时间",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_clock_outlined_20"},
          @{@"identifier" : @"DYYYEnableVideoHighestQuality",
            @"title" : @"提高视频画质",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_squaretriangletwo_outlined_20"},
          @{@"identifier" : @"DYYYHideStatusbar",
            @"title" : @"隐藏系统顶栏",
            @"subTitle" : @"隐藏系统状态栏",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYEnablePure",
            @"title" : @"启用首页净化",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_rectangleportraittriangle_outlined_20"},
          @{@"identifier" : @"DYYYEnableFullScreen",
            @"title" : @"启用首页全屏",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_fullscreen_outlined_16"},
          @{@"identifier" : @"DYYYPauseVideoWhenCommentOpen",
            @"title" : @"评论区自动暂停",
            @"subTitle" : @"打开评论区时自动暂停视频播放，关闭评论区后自动恢复",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_play_outlined_12"},
          @{@"identifier" : @"DYYYDisableVisitorRecord",
            @"title" : @"禁止上传访客记录",
            @"subTitle" : @"访问他人主页或浏览视频时拦截访客记录上报请求",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_eyeslash_outlined_16"}
      ];

      for (NSDictionary *dict in miscellaneousSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict cellTapHandlers:cellTapHandlers];

          if ([item.identifier isEqualToString:@"DYYYLiveQuality"]) {
              NSString *savedQuality = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYLiveQuality"] ?: @"自动";
              item.detail = savedQuality;
              item.cellTappedBlock = ^{
                NSArray *qualities = @[ @"蓝光帧彩", @"蓝光", @"超清", @"高清", @"标清", @"自动" ];

                [DYYYOptionsSelectionView showWithPreferenceKey:@"DYYYLiveQuality"
                                                   optionsArray:qualities
                                                     headerText:@"选择默认直播画质\n无对应画质时会切换到比选择画质低一级的画质"
                                                 onPresentingVC:topView()
                                               selectionChanged:^(NSString *selectedValue) {
                                                 item.detail = selectedValue;
                                                 [item refreshCell];
                                               }];
              };
          }

          [miscellaneousItems addObject:item];
      }
      // 【过滤与屏蔽】分类
      NSMutableArray<AWESettingItemModel *> *filterItems = [NSMutableArray array];
      NSArray *filterSettings = @[
          @{@"identifier" : @"DYYYSkipLive",
            @"title" : @"推荐过滤直播",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_video_outlined_20"},
          @{
              @"identifier" : @"DYYYSkipAllLive",
              @"title" : @"全部过滤直播",
              @"subTitle" : @"开启后屏蔽直播页面之外的所有直播",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_video_outlined_20"
          },
          @{
              @"identifier" : @"DYYYSkipHotSpot",
              @"title" : @"推荐过滤热点",
              @"subTitle" : @"开启后会过滤推荐中的商品、团购、热点等",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_squaretriangletwo_outlined_20"
          },
          @{@"identifier" : @"DYYYSkipPhoto",
            @"title" : @"推荐过滤图文",
            @"subTitle" : @"开启后会过滤全部图文类型",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_video_outlined_20"},
          @{@"identifier" : @"DYYYSkipPhotoText",
            @"title" : @"推荐过滤文字",
            @"subTitle" : @"开启后会过滤带有文字标签的图文",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_video_outlined_20"},
          @{@"identifier" : @"DYYYSkipMusic",
            @"title" : @"推荐过滤音乐",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_video_outlined_20"},
          @{@"identifier" : @"DYYYSkipAIInteraction",
            @"title" : @"推荐过滤AI互动",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_video_outlined_20"},
          @{@"identifier" : @"DYYYFilterLowLikes",
            @"title" : @"推荐过滤低赞",
            @"detail" : @"0",
            @"cellType" : @26,
            @"imageName" : @"ic_thumbsdown_outlined_20"},
          @{@"identifier" : @"DYYYFilterUsers",
            @"title" : @"推荐过滤用户",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_userban_outlined_20"},
          @{@"identifier" : @"DYYYFilterKeywords",
            @"title" : @"推荐过滤文案",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_tag_outlined_20"},
          @{@"identifier" : @"DYYYFilterProp",
            @"title" : @"推荐过滤拍同款",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_tag_outlined_20"},
          @{
              @"identifier" : @"DYYYFilterTimeLimit",
              @"subTitle" : @"开启后只会推荐最近 N 天内发布的视频\n谨慎开启，最低建议为 10 天",
              @"title" : @"推荐视频时限",
              @"detail" : @"",
              @"cellType" : @20,
              @"imageName" : @"ic_playertime_outlined_20"
          },
          @{@"identifier" : @"DYYYFilterFeedHDR",
            @"title" : @"推荐过滤HDR",
            @"subTitle" : @"开启后推荐流会屏蔽 HDR 视频",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_sun_outlined"},
          @{@"identifier" : @"DYYYNoAds",
            @"title" : @"启用屏蔽广告",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_ad_outlined_20"},
          @{@"identifier" : @"DYYYHideTeenMode",
            @"title" : @"移除青少年弹窗",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_personcircleclean_outlined_20"},
          @{@"identifier" : @"DYYYNoUpdates",
            @"title" : @"屏蔽抖音检测更新",
            @"subTitle" : @"屏蔽抖音应用的版本更新",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_circletop_outlined"},
          @{@"identifier" : @"DYYYDisableLivePCDN",
            @"title" : @"屏蔽直播PCDN功能",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_video_outlined_20"}
      ];

      for (NSDictionary *dict in filterSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict cellTapHandlers:cellTapHandlers];

          if ([item.identifier isEqualToString:@"DYYYFilterLowLikes"]) {
              NSString *savedValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYFilterLowLikes"];
              item.detail = savedValue ?: @"0";
              item.cellTappedBlock = ^{
                [DYYYSettingsHelper showTextInputAlert:@"设置过滤赞数阈值"
                                           defaultText:item.detail
                                           placeholder:@"填0关闭功能"
                                             onConfirm:^(NSString *text) {
                                               NSScanner *scanner = [NSScanner scannerWithString:text];
                                               NSInteger value;
                                               BOOL isValidNumber = [scanner scanInteger:&value] && [scanner isAtEnd];

                                               if (isValidNumber) {
                                                   if (value < 0)
                                                       value = 0;
                                                   NSString *valueString = [NSString stringWithFormat:@"%ld", (long)value];
                                                   [DYYYSettingsHelper setUserDefaults:valueString forKey:@"DYYYFilterLowLikes"];

                                                   item.detail = valueString;
                                                   [item refreshCell];
                                               } else {
                                                   DYYYAboutDialogView *errorDialog = [[DYYYAboutDialogView alloc] initWithTitle:@"输入错误" message:@"\n\n请输入有效的数字\n\n"];
                                                   [errorDialog show];
                                               }
                                             }
                                              onCancel:nil];
              };
          } else if ([item.identifier isEqualToString:@"DYYYFilterUsers"]) {
              NSString *savedValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYFilterUsers"];
              item.detail = savedValue ?: @"";
              item.cellTappedBlock = ^{
                // 将保存的逗号分隔字符串转换为数组
                NSString *savedKeywords = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYFilterUsers"] ?: @"";
                NSArray *keywordArray = [savedKeywords length] > 0 ? [savedKeywords componentsSeparatedByString:@","] : @[];
                DYYYKeywordListView *keywordListView = [[DYYYKeywordListView alloc] initWithTitle:@"过滤用户列表" keywords:keywordArray];
                keywordListView.onConfirm = ^(NSArray *keywords) {
                  NSString *keywordString = [keywords componentsJoinedByString:@","];
                  [DYYYSettingsHelper setUserDefaults:keywordString forKey:@"DYYYFilterUsers"];
                  item.detail = keywordString;
                  [item refreshCell];
                };

                [keywordListView show];
              };
          } else if ([item.identifier isEqualToString:@"DYYYFilterKeywords"]) {
              NSString *savedValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYFilterKeywords"];
              item.detail = savedValue ?: @"";
              item.cellTappedBlock = ^{
                NSString *savedKeywords = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYFilterKeywords"] ?: @"";
                NSArray *keywordArray = [savedKeywords length] > 0 ? [savedKeywords componentsSeparatedByString:@","] : @[];
                DYYYKeywordListView *keywordListView = [[DYYYKeywordListView alloc] initWithTitle:@"设置过滤关键词" keywords:keywordArray];
                keywordListView.onConfirm = ^(NSArray *keywords) {
                  NSString *keywordString = [keywords componentsJoinedByString:@","];

                  [DYYYSettingsHelper setUserDefaults:keywordString forKey:@"DYYYFilterKeywords"];
                  item.detail = keywordString;
                  [item refreshCell];
                };
                [keywordListView show];
              };
          } else if ([item.identifier isEqualToString:@"DYYYFilterTimeLimit"]) {
              NSString *savedValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYFilterTimeLimit"];
              item.detail = savedValue ?: @"";
              item.cellTappedBlock = ^{
                [DYYYSettingsHelper showTextInputAlert:@"过滤视频的发布时间"
                                           defaultText:item.detail
                                           placeholder:@"单位为天"
                                             onConfirm:^(NSString *text) {
                                               NSString *trimmedText = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                                               [DYYYSettingsHelper setUserDefaults:trimmedText forKey:@"DYYYFilterTimeLimit"];
                                               item.detail = trimmedText ?: @"";
                                               [item refreshCell];
                                             }
                                              onCancel:nil];
              };
          } else if ([item.identifier isEqualToString:@"DYYYFilterProp"]) {
              NSString *savedValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYFilterProp"];
              item.detail = savedValue ?: @"";
              item.cellTappedBlock = ^{
                NSString *savedKeywords = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYFilterProp"] ?: @"";
                NSArray *keywordArray = [savedKeywords length] > 0 ? [savedKeywords componentsSeparatedByString:@","] : @[];
                DYYYKeywordListView *keywordListView = [[DYYYKeywordListView alloc] initWithTitle:@"设置过滤词（支持部分匹配）" keywords:keywordArray];
                keywordListView.onConfirm = ^(NSArray *keywords) {
                  NSString *keywordString = [keywords componentsJoinedByString:@","];

                  [DYYYSettingsHelper setUserDefaults:keywordString forKey:@"DYYYFilterProp"];
                  item.detail = keywordString;
                  [item refreshCell];
                };
                [keywordListView show];
              };
          }
          [filterItems addObject:item];
      }

      // 【二次确认】分类
      NSMutableArray<AWESettingItemModel *> *securityItems = [NSMutableArray array];
      NSArray *securitySettings = @[
          @{@"identifier" : @"DYYYFollowTips",
            @"title" : @"关注二次确认",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_userplus_outlined_20"},
          @{@"identifier" : @"DYYYCollectTips",
            @"title" : @"收藏二次确认",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_star_outlined_20"}
      ];

      for (NSDictionary *dict in securitySettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict];
          [securityItems addObject:item];
      }

      // 创建并组织所有section
      NSMutableArray *sections = [NSMutableArray array];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"外观设置" items:appearanceItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"视频播放" items:videoItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"杂项设置" items:miscellaneousItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"过滤与屏蔽" footerTitle:@"请不要同时开启过多过滤推荐项目，这会增大视频流加载延迟。" items:filterItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"二次确认" items:securityItems]];

      return sections;
    };
    [searchableCategoryBuilders addObject:@{@"title" : @"基本设置", @"builder" : buildBasicSections}];
    basicSettingItem.cellTappedBlock = ^{
      AWESettingBaseViewController *subVC = [DYYYSettingsHelper createSubSettingsViewController:@"基本设置" sections:buildBasicSections()];
      [rootVC.navigationController pushViewController:(UIViewController *)subVC animated:YES];
    };
    [mainItems addObject:basicSettingItem];

    // 创建界面设置分类项
    AWESettingItemModel *uiSettingItem = [[%c(AWESettingItemModel) alloc] init];
    uiSettingItem.identifier = @"DYYYUISettings";
    uiSettingItem.title = @"界面设置";
    uiSettingItem.type = 0;
    uiSettingItem.svgIconImageName = @"ic_ipadiphone_outlined";
    uiSettingItem.cellType = 26;
    uiSettingItem.colorStyle = 0;
    uiSettingItem.isEnable = YES;
    DYYYSectionBuilderBlock buildUISections = ^NSArray<AWESettingSectionModel *> * {
      // 创建界面设置二级界面的设置项
      NSMutableDictionary *cellTapHandlers = [NSMutableDictionary dictionary];

      // 【透明度设置】分类
      NSMutableArray<AWESettingItemModel *> *transparencyItems = [NSMutableArray array];
      NSArray *transparencySettings = @[
          @{@"identifier" : @"DYYYTopBarTransparent",
            @"title" : @"设置顶栏透明",
            @"detail" : @"0-1小数",
            @"cellType" : @26,
            @"imageName" : @"ic_module_outlined_20"},
          @{@"identifier" : @"DYYYGlobalTransparency",
            @"title" : @"设置全局透明",
            @"subTitle" : @"调节视频播放页交互控件（右侧栏、文案、弹幕、进度条及进度时间标签等）透明度，不影响顶部导航栏与底部标签栏",
            @"detail" : @"0-1小数",
            @"cellType" : @20,
            @"imageName" : @"ic_eye_outlined_20"},
          @{@"identifier" : @"DYYYAvatarViewTransparency",
            @"title" : @"首页头像透明",
            @"detail" : @"0-1小数",
            @"cellType" : @26,
            @"imageName" : @"ic_user_outlined_20"},
          @{@"identifier" : @"DYYYEnableCommentBlur",
            @"title" : @"评论区毛玻璃",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_comment_outlined_20"},
          @{@"identifier" : @"DYYYCommentCornerRadius",
            @"title" : @"评论区上半圆角",
            @"subTitle" : @"自定义展开评论区顶部左右圆角半径（0-60，0为直角，留空默认）",
            @"detail" : @"0-60，留空默认",
            @"cellType" : @26,
            @"imageName" : @"ic_comment_outlined_20"},
          @{@"identifier" : @"DYYYEnableNotificationTransparency",
            @"title" : @"通知栏毛玻璃",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_comment_outlined_20"},
          @{@"identifier" : @"DYYYNotificationCornerRadius",
            @"title" : @"通知圆角半径",
            @"detail" : @"默认12",
            @"cellType" : @26,
            @"imageName" : @"ic_comment_outlined_20"},
          @{@"identifier" : @"DYYYCommentBlurTransparent",
            @"title" : @"毛玻璃透明度",
            @"detail" : @"0-1小数",
            @"cellType" : @26,
            @"imageName" : @"ic_eye_outlined_20"},
      ];

      for (NSDictionary *dict in transparencySettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict cellTapHandlers:cellTapHandlers];
          [transparencyItems addObject:item];
      }

      // 【缩放与大小】分类
      NSMutableArray<AWESettingItemModel *> *scaleItems = [NSMutableArray array];
      NSArray *scaleSettings = @[
          @{@"identifier" : @"DYYYElementScale",
            @"title" : @"右侧栏缩放度",
            @"detail" : @"不填默认",
            @"cellType" : @26,
            @"imageName" : @"ic_zoomin_outlined_20"},
          @{@"identifier" : @"DYYYNicknameScale",
            @"title" : @"昵称文案缩放",
            @"detail" : @"不填默认",
            @"cellType" : @26,
            @"imageName" : @"ic_zoomin_outlined_20"},
          @{@"identifier" : @"DYYYNicknameVerticalOffset",
            @"title" : @"昵称下移距离",
            @"detail" : @"不填默认",
            @"cellType" : @26,
            @"imageName" : @"ic_pensketch_outlined_20"},
          @{@"identifier" : @"DYYYDescriptionVerticalOffset",
            @"title" : @"文案下移距离",
            @"detail" : @"不填默认",
            @"cellType" : @26,
            @"imageName" : @"ic_pensketch_outlined_20"},
          @{@"identifier" : @"DYYYIPLabelVerticalOffset",
            @"title" : @"属地上移距离",
            @"detail" : @"默认为 3",
            @"cellType" : @26,
            @"imageName" : @"ic_pensketch_outlined_20"},
          @{@"identifier" : @"DYYYTabBarHeight",
            @"title" : @"修改底栏高度",
            @"detail" : @"默认为空",
            @"cellType" : @26,
            @"imageName" : @"ic_pensketch_outlined_20"},
      ];

      for (NSDictionary *dict in scaleSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict cellTapHandlers:cellTapHandlers];
          [scaleItems addObject:item];
      }

      // 【标题自定义】分类
      NSMutableArray<AWESettingItemModel *> *titleItems = [NSMutableArray array];
      NSArray *titleSettings = @[
          @{@"identifier" : @"DYYYModifyTopTabText",
            @"title" : @"设置顶栏标题",
            @"detail" : @"标题=修改#标题=修改",
            @"cellType" : @26,
            @"imageName" : @"ic_tag_outlined_20"},
          @{@"identifier" : @"DYYYIndexTitle",
            @"title" : @"设置首页标题",
            @"detail" : @"不填默认",
            @"cellType" : @26,
            @"imageName" : @"ic_squaretriangle_outlined_20"},
          @{@"identifier" : @"DYYYFriendsTitle",
            @"title" : @"设置朋友标题",
            @"detail" : @"不填默认",
            @"cellType" : @26,
            @"imageName" : @"ic_usertwo_outlined_20"},
          @{@"identifier" : @"DYYYMsgTitle",
            @"title" : @"设置消息标题",
            @"detail" : @"不填默认",
            @"cellType" : @26,
            @"imageName" : @"ic_msg_outlined_20"},
          @{@"identifier" : @"DYYYSelfTitle",
            @"title" : @"设置我的标题",
            @"detail" : @"不填默认",
            @"cellType" : @26,
            @"imageName" : @"ic_user_outlined_20"},
          @{@"identifier" : @"DYYYCommentContent",
            @"title" : @"设置评论填充",
            @"detail" : @"善语结善缘，恶言伤人心",
            @"cellType" : @26,
            @"imageName" : @"ic_comment_outlined_20"},
      ];

      for (NSDictionary *dict in titleSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict cellTapHandlers:cellTapHandlers];
          if ([item.identifier isEqualToString:@"DYYYModifyTopTabText"]) {
              NSString *savedValue = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYModifyTopTabText"];
              item.detail = savedValue ?: @"";
              item.cellTappedBlock = ^{
                NSString *savedPairs = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYModifyTopTabText"] ?: @"";
                NSArray *pairArray = savedPairs.length > 0 ? [savedPairs componentsSeparatedByString:@"#"] : @[];
                DYYYKeywordListView *keywordListView = [[DYYYKeywordListView alloc] initWithTitle:@"设置顶栏标题" keywords:pairArray];
                keywordListView.addItemTitle = @"添加标题修改";
                keywordListView.editItemTitle = @"编辑标题修改";
                keywordListView.inputPlaceholder = @"原标题=新标题";
                keywordListView.onConfirm = ^(NSArray *keywords) {
                  NSString *keywordString = [keywords componentsJoinedByString:@"#"];
                  [DYYYSettingsHelper setUserDefaults:keywordString forKey:@"DYYYModifyTopTabText"];
                  item.detail = keywordString;
                  [item refreshCell];
                };
                [keywordListView show];
              };
          }
          [titleItems addObject:item];
      }

      // 【图标自定义】分类
      NSMutableArray<AWESettingItemModel *> *iconItems = [NSMutableArray array];

      [iconItems addObject:[DYYYSettingsHelper createIconCustomizationItemWithIdentifier:@"DYYYIconLikeBefore" title:@"未点赞图标" svgIcon:@"ic_heart_outlined_20" saveFile:@"like_before.png"]];
      [iconItems addObject:[DYYYSettingsHelper createIconCustomizationItemWithIdentifier:@"DYYYIconLikeAfter" title:@"已点赞图标" svgIcon:@"ic_heart_filled_20" saveFile:@"like_after.png"]];
      [iconItems addObject:[DYYYSettingsHelper createIconCustomizationItemWithIdentifier:@"DYYYIconComment" title:@"评论的图标" svgIcon:@"ic_comment_outlined_20" saveFile:@"comment.png"]];
      [iconItems addObject:[DYYYSettingsHelper createIconCustomizationItemWithIdentifier:@"DYYYIconUnfavorite" title:@"未收藏图标" svgIcon:@"ic_star_outlined_20" saveFile:@"unfavorite.png"]];
      [iconItems addObject:[DYYYSettingsHelper createIconCustomizationItemWithIdentifier:@"DYYYIconFavorite" title:@"已收藏图标" svgIcon:@"ic_star_filled_20" saveFile:@"favorite.png"]];
      [iconItems addObject:[DYYYSettingsHelper createIconCustomizationItemWithIdentifier:@"DYYYIconShare" title:@"分享的图标" svgIcon:@"ic_share_outlined" saveFile:@"share.png"]];
      [iconItems addObject:[DYYYSettingsHelper createIconCustomizationItemWithIdentifier:@"DYYYIconPlus" title:@"拍摄的图标" svgIcon:@"ic_camera_outlined" saveFile:@"tab_plus.png"]];

      NSMutableArray *sections = [NSMutableArray array];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"透明度设置" items:transparencyItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"缩放与大小" items:scaleItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"标题自定义" items:titleItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"图标自定义" items:iconItems]];
      return sections;
    };
    [searchableCategoryBuilders addObject:@{@"title" : @"界面设置", @"builder" : buildUISections}];
    uiSettingItem.cellTappedBlock = ^{
      AWESettingBaseViewController *subVC = [DYYYSettingsHelper createSubSettingsViewController:@"界面设置" sections:buildUISections()];
      [rootVC.navigationController pushViewController:(UIViewController *)subVC animated:YES];
    };

    [mainItems addObject:uiSettingItem];

    // 创建隐藏设置分类项
    AWESettingItemModel *hideSettingItem = [[%c(AWESettingItemModel) alloc] init];
    hideSettingItem.identifier = @"DYYYHideSettings";
    hideSettingItem.title = @"隐藏设置";
    hideSettingItem.type = 0;
    hideSettingItem.svgIconImageName = @"ic_eyeslash_outlined_20";
    hideSettingItem.cellType = 26;
    hideSettingItem.colorStyle = 0;
    hideSettingItem.isEnable = YES;
    DYYYSectionBuilderBlock buildHideSections = ^NSArray<AWESettingSectionModel *> * {
      // 创建隐藏设置二级界面的设置项

      // 【主界面元素】分类
      NSMutableArray<AWESettingItemModel *> *mainUiItems = [NSMutableArray array];
      NSArray *mainUiSettings = @[
          @{
              @"identifier" : @"DYYYHideBottomBg",
              @"title" : @"隐藏底栏背景",
              @"subTitle" : @"完全透明化底栏，可能需要配合首页全屏使用",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideBottomDot",
              @"title" : @"隐藏底栏红点",
              @"subTitle" : @"隐藏底栏各标签上的红点与未读数字角标",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideDoubleColumnEntry",
              @"title" : @"隐藏双列箭头",
              @"subTitle" : @"隐藏底栏首页旁的双列切换箭头",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideShopButton",
              @"title" : @"隐藏底栏商城",
              @"subTitle" : @"隐藏底栏中的「商城」入口标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideMessageButton",
              @"title" : @"隐藏底栏消息",
              @"subTitle" : @"隐藏底栏中的「消息」入口标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideFriendsButton",
              @"title" : @"隐藏底栏朋友",
              @"subTitle" : @"隐藏底栏中的「朋友」入口标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHidePlusButton",
              @"title" : @"隐藏底栏加号",
              @"subTitle" : @"隐藏底栏正中的「+」拍摄发布按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideMyButton",
              @"title" : @"隐藏底栏我的",
              @"subTitle" : @"隐藏底栏最右侧的「我」个人页标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideComment",
              @"title" : @"隐藏底栏评论",
              @"subTitle" : @"隐藏视频页底部的快捷评论输入框",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideHotSearch",
              @"title" : @"隐藏底栏热榜",
              @"subTitle" : @"隐藏视频底部的热点榜单提示条",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHidePadTabBarElements",
              @"title" : @"精简平板底栏",
              @"subTitle" : @"精简 iPad/平板模式下底栏中的冗余入口",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideTopBarBadge",
              @"title" : @"隐藏顶栏红点",
              @"subTitle" : @"隐藏顶栏频道红点角标（预留项，当前版本暂未挂载 Hook）",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          }
      ];

      for (NSDictionary *dict in mainUiSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict];
          [mainUiItems addObject:item];
      }

      // 【视频播放界面】分类（按抖音播放页右侧与画面实际 UI 顺序排列）
      NSMutableArray<AWESettingItemModel *> *videoUiItems = [NSMutableArray array];
      NSArray *videoUiSettings = @[
          @{
              @"identifier" : @"DYYYHideAvatarButton",
              @"title" : @"隐藏头像按钮",
              @"subTitle" : @"仅隐藏右侧作者头像本体并屏蔽点击（保留光圈、直播与加号）",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLOTAnimationView",
              @"title" : @"隐藏头像加号",
              @"subTitle" : @"仅隐藏图标，原始位置可点击并触发关注二次确认",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideFollowPromptView",
              @"title" : @"移除头像加号",
              @"subTitle" : @"完全移除头像下方关注加号，不可点击",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideAvatarRing",
              @"title" : @"隐藏头像光圈",
              @"subTitle" : @"隐藏作者头像外圈的彩色动态/日常光圈",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideAvatarLive",
              @"title" : @"隐藏头像直播提示",
              @"subTitle" : @"隐藏作者头像上的「直播中」红圈与提示标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLikeButton",
              @"title" : @"隐藏点赞按钮",
              @"subTitle" : @"隐藏播放页右侧点赞图标按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLikeLabel",
              @"title" : @"隐藏点赞数值",
              @"subTitle" : @"仅隐藏点赞图标下方的数量文字",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCommentButton",
              @"title" : @"隐藏评论按钮",
              @"subTitle" : @"隐藏播放页右侧评论图标按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCommentLabel",
              @"title" : @"隐藏评论数值",
              @"subTitle" : @"仅隐藏评论图标下方的数量文字",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCollectButton",
              @"title" : @"隐藏收藏按钮",
              @"subTitle" : @"隐藏播放页右侧收藏星星图标按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCollectLabel",
              @"title" : @"隐藏收藏数值",
              @"subTitle" : @"仅隐藏收藏图标下方的数量文字",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideShareButton",
              @"title" : @"隐藏分享按钮",
              @"subTitle" : @"隐藏播放页右侧转发/分享图标按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideShareLabel",
              @"title" : @"隐藏分享数值",
              @"subTitle" : @"仅隐藏分享图标下方的数量文字",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideMusicButton",
              @"title" : @"隐藏音乐按钮",
              @"subTitle" : @"隐藏播放页右下角旋转音乐唱片与听歌入口",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideRecommendAppDownload",
              @"title" : @"隐藏推荐应用下载",
              @"subTitle" : @"隐藏视频文案下方的推荐应用下载/引流横幅（如汽水音乐、抖音精选等）",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideEntry",
              @"title" : @"隐藏全屏观看",
              @"subTitle" : @"隐藏横屏视频下方的「全屏观看」按钮，原始位置仍可点击",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYRemoveEntry",
              @"title" : @"移除全屏观看",
              @"subTitle" : @"完全移除横屏视频下方的「全屏观看」按钮，不可点击",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideBack",
              @"title" : @"隐藏返回按钮",
              @"subTitle" : @"隐藏二级视频播放页左上角的返回箭头按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideGradient",
              @"title" : @"隐藏遮罩效果",
              @"subTitle" : @"移除视频文案或图片滑条可能出现的黑色背景遮罩效果，但可能对部分视频的文案可读性产生一定影响。",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          }
      ];

      for (NSDictionary *dict in videoUiSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict];
          [videoUiItems addObject:item];
      }

      // 【侧边栏】分类
      NSMutableArray<AWESettingItemModel *> *sidebarItems = [NSMutableArray array];
      NSArray *sidebarSettings = @[
          @{
              @"identifier" : @"DYYYHideSidebarRecentApps",
              @"title" : @"隐藏常用小程序",
              @"subTitle" : @"隐藏首页左侧边栏中的「常用小程序」卡片",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideSidebarRecentUsers",
              @"title" : @"隐藏常访问的人",
              @"subTitle" : @"隐藏首页左侧边栏中的「常访问的人」卡片",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideSidebarDot",
              @"title" : @"隐藏侧栏红点",
              @"subTitle" : @"隐藏首页左上角侧边栏图标上的红点提醒",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLeftSideBarVisual",
              @"title" : @"隐藏左侧边栏",
              @"subTitle" : @"仅隐藏首页左上角入口图标，原始位置可点击（保留我的页右上角入口）",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLeftSideBar",
              @"title" : @"移除左侧边栏",
              @"subTitle" : @"移除首页左上角入口，开启后原始位置无法点击（保留我的页右上角入口）",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          }
      ];

      for (NSDictionary *dict in sidebarSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict];
          [sidebarItems addObject:item];
      }

      // 【消息页与我的页】分类
      NSMutableArray<AWESettingItemModel *> *messageAndMineItems = [NSMutableArray array];
      NSArray *messageAndMineSettings = @[
          @{
              @"identifier" : @"DYYYHidePushBanner",
              @"title" : @"隐藏通知权限提示",
              @"subTitle" : @"隐藏消息页顶部「开启消息通知」引导横幅",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideMessageTabRedPacket",
              @"title" : @"隐藏消息顶栏装扮",
              @"subTitle" : @"隐藏消息页顶栏个性装扮入口（旧版为红包位置）",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideAvatarList",
              @"title" : @"隐藏消息头像列表",
              @"subTitle" : @"隐藏消息页顶部的横向好友头像与日常状态栏",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideAvatarBubble",
              @"title" : @"隐藏消息头像气泡",
              @"subTitle" : @"隐藏消息页顶部好友头像上的文字状态气泡",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideButton",
              @"title" : @"隐藏我的添加朋友",
              @"subTitle" : @"隐藏「我」个人主页左上角的「添加好友」按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideFamiliar",
              @"title" : @"隐藏朋友日常按钮",
              @"subTitle" : @"隐藏朋友页顶栏日常入口及未关注朋友的关注/不感兴趣按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideGroupShop",
              @"title" : @"隐藏群聊商店按钮",
              @"subTitle" : @"隐藏粉丝群聊天页顶部的群商店与活动扩展栏",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideGroupLiveIndicator",
              @"title" : @"隐藏群头像直播中",
              @"subTitle" : @"隐藏消息列表群聊/好友头像上的「直播中」状态标识",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideGroupInputActionBar",
              @"title" : @"隐藏聊天页工具栏",
              @"subTitle" : @"隐藏聊天输入框上方的快捷功能按钮条",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideReply",
              @"title" : @"隐藏底部私信回复",
              @"subTitle" : @"隐藏从私信点开视频时底部的快捷回复输入框",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHidePostView",
              @"title" : @"隐藏我的页作品下营销卡片",
              @"subTitle" : @"隐藏个人页作品栏底部的发布引导与「去分享」营销卡片（保留私密作品与合集管理）",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          }
      ];
      for (NSDictionary *dict in messageAndMineSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict];
          [messageAndMineItems addObject:item];
      }

      // 【提示与位置信息】分类
      NSMutableArray<AWESettingItemModel *> *infoItems = [NSMutableArray array];
      NSArray *infoSettings = @[
          @{@"identifier" : @"DYYYHideLiveView",
            @"title" : @"隐藏关注顶端",
            @"subTitle" : @"隐藏关注页顶端的直播列表（保留「N个直播」标签入口）",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_eyeslash_outlined_16"},
          @{
              @"identifier" : @"DYYYHideConcernCapsuleView",
              @"title" : @"隐藏关注直播",
              @"subTitle" : @"隐藏关注页顶端的「N个直播」（开启后无法进入关注直播列表）",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideMenuView",
              @"title" : @"隐藏同城顶端",
              @"subTitle" : @"隐藏同城页顶端的团购等菜单",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideNearbyCapsuleView",
              @"title" : @"隐藏吃喝玩乐",
              @"subTitle" : @"隐藏同城/附近页顶部的「吃喝玩乐」下拉胶囊提示条",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{@"identifier" : @"DYYYHideDiscover",
            @"title" : @"隐藏右上搜索",
            @"subTitle" : @"仅隐藏右上角搜索图标，原始位置仍可点击",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHideCommentDiscover",
            @"title" : @"移除评论区顶部AI解析",
            @"subTitle" : @"移除评论区顶部的 AI 解析 Tab 与 AI 总结提示",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHideCommentPublishWork",
            @"title" : @"移除评论去发布作品",
            @"subTitle" : @"隐藏发布评论后在评论时间旁出现的「去发布作品」引导入口",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHideInteractionSearch",
            @"title" : @"隐藏评论区大家都在搜",
            @"subTitle" : @"隐藏评论区顶部的「大家都在搜」与相关搜索词条",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_eyeslash_outlined_16"},
          @{
              @"identifier" : @"DYYYHideSearchBubble",
              @"title" : @"隐藏弹出热搜",
              @"subTitle" : @"隐藏从右上搜索位置处弹出的热搜气泡框",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideSearchSame",
              @"title" : @"隐藏搜索同款",
              @"subTitle" : @"隐藏视频画面中附带的「搜同款」贴纸入口",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideSearchEntrance",
              @"title" : @"隐藏顶部搜索框",
              @"subTitle" : @"隐藏视频播放页顶部的完整搜索栏入口",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideSearchEntranceIndicator",
              @"title" : @"隐藏搜索框背景",
              @"subTitle" : @"隐藏顶部搜索框的半透明底色胶囊，保留图标文字",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideDanmuButton",
              @"title" : @"隐藏弹幕按钮",
              @"subTitle" : @"隐藏视频左下角的「弹 / 发弹幕」开关与输入框",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCancelMute",
              @"title" : @"隐藏静音按钮",
              @"subTitle" : @"隐藏视频右下角静音播放时的「取消静音」按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideQuqishuiting",
              @"title" : @"隐藏去汽水听",
              @"subTitle" : @"隐藏视频及评论区顶部的「去汽水音乐听完整版」引导",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideGongChuang",
              @"title" : @"屏蔽共创信息",
              @"subTitle" : @"屏蔽视频作者栏中的联合投稿「共创成员」信息",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideHotspot",
              @"title" : @"隐藏热点提示",
              @"subTitle" : @"屏蔽视频底部的热点榜单/热搜话题引导条",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideRecommendTips",
              @"title" : @"隐藏推荐提示",
              @"subTitle" : @"隐藏视频底部的「推荐给朋友」提示标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideBottomRelated",
              @"title" : @"隐藏底部相关",
              @"subTitle" : @"屏蔽视频底部的「相关视频 / 短剧推荐」横条",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideShareContentView",
              @"title" : @"隐藏分享提示",
              @"subTitle" : @"隐藏视频下方弹出的「分享给朋友」强提醒气泡",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideAntiAddictedNotice",
              @"title" : @"隐藏作者声明及风险提示",
              @"subTitle" : @"隐藏文案下方的「作者声明 / 危险行为请勿模仿 / 虚构演绎」提示",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideFeedAnchorContainer",
              @"title" : @"隐藏视频锚点",
              @"subTitle" : @"隐藏左下角小程序、团购、商品、同城服务、游戏等通用锚点",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLocation",
              @"title" : @"隐藏视频定位",
              @"subTitle" : @"隐藏视频文案旁的地理位置/POI 定位标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideChallengeStickers",
              @"title" : @"隐藏挑战贴纸",
              @"subTitle" : @"隐藏视频画面中嵌入的话题/挑战贴纸",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideEditTag",
              @"title" : @"隐藏互动贴纸",
              @"subTitle" : @"隐藏视频画面中的投票、文字等编辑互动贴纸",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideTemplateLabel",
              @"title" : @"隐藏精选标签",
              @"subTitle" : @"隐藏视频上的「精选 / 官方模板」静态标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideFriendRecommend",
              @"title" : @"隐藏好友推荐",
              @"subTitle" : @"隐藏视频上方的「好友推荐 / XX推荐过」标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideTemplateTags",
              @"title" : @"隐藏校园提示",
              @"subTitle" : @"隐藏视频上的高校/校园认证提示标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideHisShop",
              @"title" : @"隐藏作者店铺",
              @"subTitle" : @"隐藏视频底部的作者橱窗/电商小店入口标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideTopBarLine",
              @"title" : @"隐藏顶栏横线",
              @"subTitle" : @"隐藏首页顶部频道栏当前选中标签下方的白色指示横线",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideTemplateVideo",
              @"title" : @"隐藏视频合集",
              @"subTitle" : @"隐藏推荐流视频底部的「合集 · XX」连续剧入口条",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideTemplatePlaylet",
              @"title" : @"隐藏短剧合集",
              @"subTitle" : @"隐藏推荐流视频底部的「短剧合集」选集入口条",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLiveGIF",
              @"title" : @"隐藏动图标签",
              @"subTitle" : @"隐藏视频/实况图上的「动图 / Live」类型标识",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideItemTag",
              @"title" : @"隐藏笔记标签",
              @"subTitle" : @"隐藏图文/视频作品上的「笔记」关联标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideBottomInteraction",
              @"title" : @"隐藏底部互动",
              @"subTitle" : @"隐藏视频底部出现的模板互动按钮（如分享、拍同款引导）",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCameraLocation",
              @"title" : @"隐藏相机定位",
              @"subTitle" : @"隐藏视频底部的拍摄设备/相机定位模板标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCommentViews",
              @"title" : @"隐藏评论视图",
              @"subTitle" : @"隐藏评论区顶部的短剧、定位、汽水音乐、商品/模板与热搜词条",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCommentTips",
              @"title" : @"隐藏评论提示",
              @"subTitle" : @"隐藏评论区底部的互动/规范引导提示条",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLiveCapsuleView",
              @"title" : @"隐藏直播提示",
              @"subTitle" : @"隐藏视频流与播放页中的各类「直播中」胶囊提示",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideStoryProgressSlide",
              @"title" : @"隐藏视频滑条",
              @"subTitle" : @"隐藏多段日常/故事视频底部的分段进度滑条",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideDotsIndicator",
              @"title" : @"隐藏图片滑条",
              @"subTitle" : @"隐藏图文作品底部的分页圆点/图片进度指示条",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideChapterProgress",
              @"title" : @"隐藏章节进度",
              @"subTitle" : @"隐藏可能出现在视频上方或者下方的章节进度条",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHidePopover",
              @"title" : @"隐藏上次看到",
              @"subTitle" : @"隐藏观看合集或返回列表时的「上次看到这里」弹窗气泡",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHidePrivateMessages",
              @"title" : @"隐藏分享私信",
              @"subTitle" : @"隐藏好友分享视频播放页底部的快捷私信回复栏",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideRightLabel",
              @"title" : @"隐藏昵称右侧",
              @"subTitle" : @"隐藏作者昵称右侧的「N人共创 / 章节要点 / 图集 / 下一章」标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHidePendantGroup",
              @"title" : @"隐藏红包悬浮",
              @"subTitle" : @"隐藏抖音极速版和抖音部分视频的红包悬浮按钮，可能失效，不修复。",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideScancode",
              @"title" : @"隐藏输入扫码",
              @"subTitle" : @"隐藏点击搜索后输入框右部的扫码按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHidePauseVideoRelatedWord",
              @"title" : @"隐藏暂停相关",
              @"subTitle" : @"隐藏暂停视频后出现的相关词条",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideKeyboardAI",
              @"title" : @"隐藏键盘 AI",
              @"subTitle" : @"隐藏搜索下方的 AI 和语音搜索按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          }
      ];

      for (NSDictionary *dict in infoSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict];
          [infoItems addObject:item];
      }

      // 【直播界面净化】分类
      NSMutableArray<AWESettingItemModel *> *livestreamItems = [NSMutableArray array];
      NSArray *livestreamSettings = @[
          @{
              @"identifier" : @"DYYYHideLivePlayground",
              @"title" : @"隐藏直播广场",
              @"subTitle" : @"隐藏直播间左上角/顶部的「更多直播 / 直播广场」抽屉入口",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideEnterLive",
              @"title" : @"隐藏进入直播",
              @"subTitle" : @"隐藏推荐流刷到直播预览时的「点击进入直播间」提示标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLiveRoomClose",
              @"title" : @"隐藏关闭按钮",
              @"subTitle" : @"隐藏直播间右上角的「×」关闭按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLiveRoomFullscreen",
              @"title" : @"隐藏横屏按钮",
              @"subTitle" : @"隐藏直播间全屏/横屏切换按钮，原始位置仍可点击",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideGiftPavilion",
              @"title" : @"隐藏礼物展馆",
              @"subTitle" : @"隐藏直播间内的礼物展馆网页浮层",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLiveRoomClear",
              @"title" : @"隐藏退出清屏",
              @"subTitle" : @"隐藏直播间清屏模式下的「退出清屏」悬浮按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLiveRoomMirroring",
              @"title" : @"隐藏投屏按钮",
              @"subTitle" : @"隐藏直播间界面中的「投屏」按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLiveDiscovery",
              @"title" : @"隐藏直播发现",
              @"subTitle" : @"隐藏直播频道顶部的「常看 / 直播发现」回访控制栏",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLivePreStreamRecommendCard",
              @"title" : @"隐藏直播推荐卡片",
              @"subTitle" : @"隐藏视频流直播预览底部的「推荐主播 / 立即推荐 / 上滑看更多内容」引导卡片",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLiveDetail",
              @"title" : @"隐藏直播热榜",
              @"subTitle" : @"隐藏主播下方的小时榜、人气榜、热度等信息",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideTouchView",
              @"title" : @"隐藏红包悬浮",
              @"subTitle" : @"隐藏主播下方的红包、福袋、积分等悬浮挂件",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideKTVSongIndicator",
              @"title" : @"隐藏直播点歌",
              @"subTitle" : @"隐藏 K 歌/语音直播间中的点歌悬浮标识",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLiveGoodsMsg",
              @"title" : @"隐藏商品推广",
              @"subTitle" : @"隐藏直播间右下角的商品讲解卡片和右上角的推广",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLiveLikeAnimation",
              @"title" : @"隐藏点赞动画",
              @"subTitle" : @"隐藏直播间右下角持续飘出的点赞爱心动画",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLivePopup",
              @"title" : @"隐藏进场特效",
              @"subTitle" : @"隐藏会员用户进入直播间时出现在弹幕顶部的动画特效",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLiveDanmaku",
              @"title" : @"隐藏滚动弹幕",
              @"subTitle" : @"隐藏直播间管理员发送的特殊横向滚动弹幕",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideLiveHotMessage",
              @"title" : @"隐藏大家在说",
              @"subTitle" : @"隐藏出现在弹幕顶部的大家说热搜词",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideStickerView",
              @"title" : @"隐藏文字贴纸",
              @"subTitle" : @"隐藏主播设置的预约直播和文字贴纸",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideGroupComponent",
              @"title" : @"隐藏礼物挑战",
              @"subTitle" : @"隐藏主播设置的发送礼物做挑战列表",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCellularAlert",
              @"title" : @"隐藏流量提醒",
              @"subTitle" : @"隐藏使用移动数据看直播时的流量消耗提示弹窗",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          }

      ];
      for (NSDictionary *dict in livestreamSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict];
          [livestreamItems addObject:item];
      }

      // 【长按面板】分类
      NSMutableArray<AWESettingItemModel *> *modernpanels = [NSMutableArray array];
      NSArray *modernpanelSettings = @[
          @{
              @"identifier" : @"DYYYSimplifyLongPressPanel",
              @"title" : @"精简长按面板",
              @"subTitle" : @"开启后将隐藏所有原始面板选项，只保留 DYYY 自定义功能",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          }
      ];

      for (NSDictionary *dict in modernpanelSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict];
          [modernpanels addObject:item];
      }

      // 隐藏面板项目（二级开关菜单 + 可选自定义补充关键词）
      NSArray<NSDictionary *> *panelCommonHideDefs = @[
          @{@"identifier" : @"DYYYHidePanelItemShare", @"title" : @"隐藏转发/分享好友", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemSave", @"title" : @"隐藏保存/下载", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemRecommend", @"title" : @"隐藏推荐", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemCollect", @"title" : @"隐藏收藏", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemDislike", @"title" : @"隐藏不感兴趣", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemReport", @"title" : @"隐藏举报", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemUnfollow", @"title" : @"隐藏取消关注/特别关注", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
      ];
      NSArray<NSDictionary *> *panelPlaybackHideDefs = @[
          @{@"identifier" : @"DYYYHidePanelItemSpeed", @"title" : @"隐藏倍速播放", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemClearScreen", @"title" : @"隐藏清屏播放", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemAutoPlay", @"title" : @"隐藏自动连播", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemResolution", @"title" : @"隐藏画质切换", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemScreenCast", @"title" : @"隐藏投屏", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemDanmaku", @"title" : @"隐藏弹幕设置", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemBgPlay", @"title" : @"隐藏听抖音/后台播放", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemPiP", @"title" : @"隐藏画中画", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemTimingClose", @"title" : @"隐藏定时关闭", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemSubtitle", @"title" : @"隐藏字幕设置", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
      ];
      NSArray<NSDictionary *> *panelExtraHideDefs = @[
          @{@"identifier" : @"DYYYHidePanelItemWatchLater", @"title" : @"隐藏稍后再看", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemPictureSearch", @"title" : @"隐藏识图/搜同款", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemAskAI", @"title" : @"隐藏问AI", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemDuet", @"title" : @"隐藏合拍/拍同款", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemTogether", @"title" : @"隐藏一起看", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemDouPlus", @"title" : @"隐藏DOU+/上热门", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
          @{@"identifier" : @"DYYYHidePanelItemQRCode", @"title" : @"隐藏二维码/复制链接", @"detail" : @"", @"cellType" : @6, @"imageName" : @"ic_eyeslash_outlined_16"},
      ];

      NSArray<NSArray<NSDictionary *> *> *allPanelHideGroups = @[ panelCommonHideDefs, panelPlaybackHideDefs, panelExtraHideDefs ];

      NSString * (^buildHidePanelItemsSummary)(void) = ^NSString * {
          NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
          NSInteger enabledCount = 0;
          for (NSArray<NSDictionary *> *group in allPanelHideGroups) {
              for (NSDictionary *def in group) {
                  if ([defaults boolForKey:def[@"identifier"]]) {
                      enabledCount++;
                  }
              }
          }
          NSString *customKeywords = [defaults stringForKey:@"DYYYHidePanelItems"];
          BOOL hasCustom = (customKeywords.length > 0);
          if (enabledCount > 0 && hasCustom) {
              return [NSString stringWithFormat:@"已选 %ld 项 + 自定义", (long)enabledCount];
          } else if (enabledCount > 0) {
              return [NSString stringWithFormat:@"已选 %ld 项", (long)enabledCount];
          } else if (hasCustom) {
              return @"已设自定义关键词";
          }
          return @"未设置";
      };

      AWESettingItemModel *hidePanelItemsEntry = [[%c(AWESettingItemModel) alloc] init];
      hidePanelItemsEntry.identifier = @"DYYYHidePanelItems";
      hidePanelItemsEntry.title = @"隐藏面板项目";
      hidePanelItemsEntry.subTitle = @"通过开关按项隐藏视频长按面板中的官方按钮（兼容自定义补充）";
      hidePanelItemsEntry.detail = buildHidePanelItemsSummary();
      hidePanelItemsEntry.type = 0;
      hidePanelItemsEntry.svgIconImageName = @"ic_eyeslash_outlined_16";
      hidePanelItemsEntry.cellType = 20;
      hidePanelItemsEntry.colorStyle = 0;
      hidePanelItemsEntry.isEnable = YES;

      __weak AWESettingItemModel *weakHidePanelItemsEntry = hidePanelItemsEntry;
      hidePanelItemsEntry.cellTappedBlock = ^{
        if (!weakHidePanelItemsEntry.isEnable) return;

        void (^refreshSummary)(void) = ^{
            AWESettingItemModel *strongEntry = weakHidePanelItemsEntry;
            if (strongEntry) {
                strongEntry.detail = buildHidePanelItemsSummary();
                [strongEntry refreshCell];
            }
        };

        NSMutableArray<AWESettingItemModel *> * (^buildSwitchItems)(NSArray<NSDictionary *> *) = ^NSMutableArray<AWESettingItemModel *> *(NSArray<NSDictionary *> *defs) {
            NSMutableArray<AWESettingItemModel *> *arr = [NSMutableArray arrayWithCapacity:defs.count];
            for (NSDictionary *def in defs) {
                AWESettingItemModel *sw = [DYYYSettingsHelper createSettingItem:def];
                void (^origSwitchBlock)(void) = [sw.switchChangedBlock copy];
                sw.switchChangedBlock = ^{
                    if (origSwitchBlock) {
                        origSwitchBlock();
                    }
                    refreshSummary();
                };
                [arr addObject:sw];
            }
            return arr;
        };

        NSMutableArray<AWESettingItemModel *> *commonItems = buildSwitchItems(panelCommonHideDefs);
        NSMutableArray<AWESettingItemModel *> *playbackItems = buildSwitchItems(panelPlaybackHideDefs);
        NSMutableArray<AWESettingItemModel *> *extraItems = buildSwitchItems(panelExtraHideDefs);

        AWESettingItemModel *customKeywordItem = [DYYYSettingsHelper createSettingItem:@{
            @"identifier" : @"DYYYHidePanelItems",
            @"title" : @"自定义补充关键词",
            @"subTitle" : @"若上方未包含某些冷门按钮，可在此填写按钮名（逗号分隔），一般无需填写",
            @"detail" : @"未设置",
            @"cellType" : @20,
            @"imageName" : @"ic_eyeslash_outlined_16"
        }];
        NSString *savedCustom = [[NSUserDefaults standardUserDefaults] stringForKey:@"DYYYHidePanelItems"];
        customKeywordItem.detail = savedCustom.length > 0 ? savedCustom : @"未设置";
        __weak AWESettingItemModel *weakCustomItem = customKeywordItem;
        customKeywordItem.cellTappedBlock = ^{
          AWESettingItemModel *strongCustom = weakCustomItem;
          if (!strongCustom || !strongCustom.isEnable) return;
          NSString *cur = [[NSUserDefaults standardUserDefaults] stringForKey:@"DYYYHidePanelItems"] ?: @"";
          [DYYYSettingsHelper showTextInputAlert:@"自定义补充隐藏关键词"
                                     defaultText:cur
                                     placeholder:@"多个按钮名用逗号分隔，留空清除"
                                       onConfirm:^(NSString *text) {
                                         NSString *trimmedText = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                                         [DYYYSettingsHelper setUserDefaults:trimmedText forKey:@"DYYYHidePanelItems"];
                                         strongCustom.detail = trimmedText.length > 0 ? trimmedText : @"未设置";
                                         [strongCustom refreshCell];
                                         refreshSummary();
                                       }
                                        onCancel:nil];
        };

        NSMutableArray *panelSections = [NSMutableArray array];
        [panelSections addObject:[DYYYSettingsHelper createSectionWithTitle:@"常用操作" items:commonItems]];
        [panelSections addObject:[DYYYSettingsHelper createSectionWithTitle:@"播放与画面控制" items:playbackItems]];
        [panelSections addObject:[DYYYSettingsHelper createSectionWithTitle:@"扩展与互动功能" items:extraItems]];
        [panelSections addObject:[DYYYSettingsHelper createSectionWithTitle:@"自定义补充（可选）"
                                                                footerTitle:@"开启「精简长按面板」时会直接隐藏全部官方按钮，无需逐项勾选"
                                                                      items:@[ customKeywordItem ]]];

        AWESettingBaseViewController *panelSubVC = [DYYYSettingsHelper createSubSettingsViewController:@"隐藏面板项目" sections:panelSections];
        [rootVC.navigationController pushViewController:(UIViewController *)panelSubVC animated:YES];
      };
      [modernpanels addObject:hidePanelItemsEntry];

      // 【长按评论分类】
      NSMutableArray<AWESettingItemModel *> *commentpanel = [NSMutableArray array];
      NSArray *commentpanelSettings = @[
          @{
              @"identifier" : @"DYYYHideCommentShareToFriends",
              @"title" : @"隐藏评论分享",
              @"subTitle" : @"隐藏长按评论面板顶部的「分享给好友/联系人」横向栏",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCommentLongPressCopy",
              @"title" : @"隐藏评论复制",
              @"subTitle" : @"隐藏长按评论菜单中的「复制」按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCommentLongPressSaveImage",
              @"title" : @"隐藏评论保存",
              @"subTitle" : @"隐藏长按评论菜单中的「保存图片/表情」按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCommentLongPressReport",
              @"title" : @"隐藏评论举报",
              @"subTitle" : @"隐藏长按评论菜单中的「举报」按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCommentLongPressSearch",
              @"title" : @"隐藏评论搜索",
              @"subTitle" : @"隐藏长按评论菜单中的「搜一搜」按钮及评论搜索锚点",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCommentLongPressDaily",
              @"title" : @"隐藏评论转发日常",
              @"subTitle" : @"隐藏长按评论菜单中的「转发到日常」按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCommentLongPressVideoReply",
              @"title" : @"隐藏评论视频回复",
              @"subTitle" : @"隐藏长按评论菜单中的「拍视频回复」按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          },
          @{
              @"identifier" : @"DYYYHideCommentLongPressPictureSearch",
              @"title" : @"隐藏评论识别图片",
              @"subTitle" : @"隐藏长按评论菜单中的「识图 / 识别图片」按钮",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_eyeslash_outlined_16"
          }
      ];
      for (NSDictionary *dict in commentpanelSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict];
          [commentpanel addObject:item];
      }
      // 创建并组织所有section
      NSMutableArray *sections = [NSMutableArray array];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"主界面元素" items:mainUiItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"视频播放界面" items:videoUiItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"侧边栏元素" items:sidebarItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"消息页与我的页" items:messageAndMineItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"提示与位置信息" items:infoItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"直播间界面" items:livestreamItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"隐藏面板功能" footerTitle:@"隐藏视频长按面板中的功能" items:modernpanels]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"隐藏长按评论功能" footerTitle:@"隐藏评论长按面板中的功能" items:commentpanel]];
      return sections;
    };
    [searchableCategoryBuilders addObject:@{@"title" : @"隐藏设置", @"builder" : buildHideSections}];
    // 同步索引「隐藏面板项目」二级开关页，支持搜索具体官方长按面板按钮
    [searchableCategoryBuilders addObject:@{
        @"title" : @"隐藏设置 · 隐藏面板项目",
        @"builder" : ^NSArray<AWESettingSectionModel *> * {
          NSArray<NSDictionary *> *defs = @[
              @{@"identifier" : @"DYYYHidePanelItemShare", @"title" : @"隐藏转发/分享好友", @"subTitle" : @"隐藏视频长按面板中的转发/分享好友按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemSave", @"title" : @"隐藏保存/下载", @"subTitle" : @"隐藏视频长按面板中的保存/下载按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemRecommend", @"title" : @"隐藏推荐", @"subTitle" : @"隐藏视频长按面板中的推荐按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemCollect", @"title" : @"隐藏收藏", @"subTitle" : @"隐藏视频长按面板中的收藏按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemDislike", @"title" : @"隐藏不感兴趣", @"subTitle" : @"隐藏视频长按面板中的不感兴趣按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemReport", @"title" : @"隐藏举报", @"subTitle" : @"隐藏视频长按面板中的举报按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemUnfollow", @"title" : @"隐藏取消关注/特别关注", @"subTitle" : @"隐藏视频长按面板中的取消关注/特别关注按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemSpeed", @"title" : @"隐藏倍速播放", @"subTitle" : @"隐藏视频长按面板中的倍速播放按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemClearScreen", @"title" : @"隐藏清屏播放", @"subTitle" : @"隐藏视频长按面板中的清屏播放按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemAutoPlay", @"title" : @"隐藏自动连播", @"subTitle" : @"隐藏视频长按面板中的自动连播按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemResolution", @"title" : @"隐藏画质切换", @"subTitle" : @"隐藏视频长按面板中的画质切换按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemScreenCast", @"title" : @"隐藏投屏", @"subTitle" : @"隐藏视频长按面板中的投屏按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemDanmaku", @"title" : @"隐藏弹幕设置", @"subTitle" : @"隐藏视频长按面板中的弹幕设置按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemBgPlay", @"title" : @"隐藏听抖音/后台播放", @"subTitle" : @"隐藏视频长按面板中的听抖音/后台播放按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemPiP", @"title" : @"隐藏画中画", @"subTitle" : @"隐藏视频长按面板中的画中画按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemTimingClose", @"title" : @"隐藏定时关闭", @"subTitle" : @"隐藏视频长按面板中的定时关闭按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemSubtitle", @"title" : @"隐藏字幕设置", @"subTitle" : @"隐藏视频长按面板中的字幕设置按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemWatchLater", @"title" : @"隐藏稍后再看", @"subTitle" : @"隐藏视频长按面板中的稍后再看按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemPictureSearch", @"title" : @"隐藏识图/搜同款", @"subTitle" : @"隐藏视频长按面板中的识图/搜同款按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemAskAI", @"title" : @"隐藏问AI", @"subTitle" : @"隐藏视频长按面板中的问AI按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemDuet", @"title" : @"隐藏合拍/拍同款", @"subTitle" : @"隐藏视频长按面板中的合拍/拍同款按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemTogether", @"title" : @"隐藏一起看", @"subTitle" : @"隐藏视频长按面板中的一起看按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemDouPlus", @"title" : @"隐藏DOU+/上热门", @"subTitle" : @"隐藏视频长按面板中的DOU+/上热门按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
              @{@"identifier" : @"DYYYHidePanelItemQRCode", @"title" : @"隐藏二维码/复制链接", @"subTitle" : @"隐藏视频长按面板中的二维码/复制链接按钮", @"detail" : @"", @"cellType" : @37, @"imageName" : @"ic_eyeslash_outlined_16"},
          ];
          NSMutableArray<AWESettingItemModel *> *items = [NSMutableArray arrayWithCapacity:defs.count];
          for (NSDictionary *d in defs) {
              [items addObject:[DYYYSettingsHelper createSettingItem:d]];
          }
          return @[ [DYYYSettingsHelper createSectionWithTitle:@"长按面板开关" items:items] ];
        }
    }];
    hideSettingItem.cellTappedBlock = ^{
      AWESettingBaseViewController *subVC = [DYYYSettingsHelper createSubSettingsViewController:@"隐藏设置" sections:buildHideSections()];
      [rootVC.navigationController pushViewController:(UIViewController *)subVC animated:YES];
    };
    [mainItems addObject:hideSettingItem];

    // 创建顶栏移除分类项
    AWESettingItemModel *removeSettingItem = [[%c(AWESettingItemModel) alloc] init];
    removeSettingItem.identifier = @"DYYYRemoveSettings";
    removeSettingItem.title = @"顶栏移除";
    removeSettingItem.type = 0;
    removeSettingItem.svgIconImageName = @"ic_doublearrowup_outlined_20";
    removeSettingItem.cellType = 26;
    removeSettingItem.colorStyle = 0;
    removeSettingItem.isEnable = YES;
    DYYYSectionBuilderBlock buildRemoveSections = ^NSArray<AWESettingSectionModel *> * {
      // 创建顶栏移除二级界面的设置项
      NSMutableArray<AWESettingItemModel *> *removeSettingsItems = [NSMutableArray array];
      NSArray *removeSettings = @[
          @{@"identifier" : @"DYYYHideHotContainer",
            @"title" : @"移除推荐",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHideFriend",
            @"title" : @"移除朋友",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHideFollow",
            @"title" : @"移除关注",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHideMediumVideo",
            @"title" : @"移除精选",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHideMall",
            @"title" : @"移除商城",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHideNearby",
            @"title" : @"移除同城",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHideGroupon",
            @"title" : @"移除团购",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHideTabLive",
            @"title" : @"移除直播",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHidePadHot",
            @"title" : @"移除热点",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHideHangout",
            @"title" : @"移除经验",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHidePlaylet",
            @"title" : @"移除短剧",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHideCinema",
            @"title" : @"移除看剧",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHideKidsV2",
            @"title" : @"移除少儿",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHideGame",
            @"title" : @"移除游戏",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"},
          @{@"identifier" : @"DYYYHideMediumVideo",
            @"title" : @"移除长视频",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_xmark_outlined_20"}
      ];

      for (NSDictionary *dict in removeSettings) {
          AWESettingItemModel *item = [[%c(AWESettingItemModel) alloc] init];
          item.identifier = dict[@"identifier"];
          item.title = dict[@"title"];
          NSString *savedDetail = [[NSUserDefaults standardUserDefaults] objectForKey:item.identifier];
          item.detail = savedDetail ?: dict[@"detail"];
          item.type = 1000;
          item.svgIconImageName = dict[@"imageName"];
          item.cellType = [dict[@"cellType"] integerValue];
          item.colorStyle = 0;
          item.isEnable = YES;
          item.isSwitchOn = [DYYYSettingsHelper getUserDefaults:item.identifier];
          __weak AWESettingItemModel *weakItem = item;
          item.switchChangedBlock = ^{
            __strong AWESettingItemModel *strongItem = weakItem;
            if (strongItem) {
                BOOL isSwitchOn = !strongItem.isSwitchOn;
                strongItem.isSwitchOn = isSwitchOn;
                [DYYYSettingsHelper setUserDefaults:@(isSwitchOn) forKey:strongItem.identifier];
            }
          };
          [removeSettingsItems addObject:item];
      }

      NSMutableArray *sections = [NSMutableArray array];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"顶栏选项" items:removeSettingsItems]];

      return sections;
    };
    [searchableCategoryBuilders addObject:@{@"title" : @"顶栏移除", @"builder" : buildRemoveSections}];
    removeSettingItem.cellTappedBlock = ^{
      AWESettingBaseViewController *subVC = [DYYYSettingsHelper createSubSettingsViewController:@"顶栏移除" sections:buildRemoveSections()];
      [rootVC.navigationController pushViewController:(UIViewController *)subVC animated:YES];
    };
    [mainItems addObject:removeSettingItem];

    // 创建增强设置分类项
    AWESettingItemModel *enhanceSettingItem = [[%c(AWESettingItemModel) alloc] init];
    enhanceSettingItem.identifier = @"DYYYEnhanceSettings";
    enhanceSettingItem.title = @"增强设置";
    enhanceSettingItem.type = 0;
    enhanceSettingItem.svgIconImageName = @"ic_squaresplit_outlined_20";
    enhanceSettingItem.cellType = 26;
    enhanceSettingItem.colorStyle = 0;
    enhanceSettingItem.isEnable = YES;
    DYYYSectionBuilderBlock buildEnhanceSections = ^NSArray<AWESettingSectionModel *> * {
      // 创建增强设置二级界面的设置项
      NSMutableDictionary *cellTapHandlers = [NSMutableDictionary dictionary];

      // 【长按面板设置】分类
      NSMutableArray<AWESettingItemModel *> *longPressItems = [NSMutableArray array];
      NSArray *longPressSettings = @[
          @{@"identifier" : @"DYYYLongPressSaveVideo",
            @"title" : @"长按保存当前视频",
            @"subTitle" : @"无水印保存当前视频（不保证下载最高原画质量）",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_boxarrowdown_outlined"},
          @{@"identifier" : @"DYYYLongPressSaveCover",
            @"title" : @"长按保存视频封面",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_boxarrowdown_outlined"},
          @{@"identifier" : @"DYYYLongPressSaveAudio",
            @"title" : @"长按保存视频音乐",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_boxarrowdown_outlined"},
          @{@"identifier" : @"DYYYLongPressSaveCurrentImage",
            @"title" : @"长按保存当前图片",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_boxarrowdown_outlined"},
          @{@"identifier" : @"DYYYLongPressSaveAllImages",
            @"title" : @"长按保存所有图片",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_boxarrowdown_outlined"},
          @{@"identifier" : @"DYYYLongPressCreateVideo",
            @"title" : @"长按面板制作视频",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_videosearch_outlined_20"},
          @{@"identifier" : @"DYYYLongPressCopyText",
            @"title" : @"长按复制视频文案",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_rectangleonrectangleup_outlined_20"},
          @{@"identifier" : @"DYYYLongPressCopyLink",
            @"title" : @"长按复制分享链接",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_rectangleonrectangleup_outlined_20"},
          @{@"identifier" : @"DYYYLongPressApiDownload",
            @"title" : @"长按接口解析下载",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_cloudarrowdown_outlined_20"},
          @{@"identifier" : @"DYYYLongPressFilterUser",
            @"title" : @"长按面板过滤用户",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_userban_outlined_20"},
          @{@"identifier" : @"DYYYLongPressFilterTitle",
            @"title" : @"长按面板过滤文案",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_funnel_outlined_20"},
          @{@"identifier" : @"DYYYLongPressTimerClose",
            @"title" : @"长按定时关闭抖音",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_c_alarm_outlined"}
      ];

      for (NSDictionary *dict in longPressSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict];
          [longPressItems addObject:item];
      }

      // 【媒体保存】分类
      NSMutableArray<AWESettingItemModel *> *downloadItems = [NSMutableArray array];
      NSArray *downloadSettings = @[
          @{
              @"identifier" : kDYYYAlbumMediaDescriptionSettingIdentifier,
              @"title" : @"保存作品信息",
              @"subTitle" : @"保存图片/视频到相册时写入作者、作品链接、文案和发布时间",
              @"detail" : @"",
              @"cellType" : @6,
              @"imageName" : @"ic_cloudarrowdown_outlined_20"
          },
          @{
              @"identifier" : @"DYYYInterfaceDownload",
              @"title" : @"接口解析保存媒体",
              @"subTitle" : @"填入自定义的解析接口，标准格式请查阅\nGithub 仓库内的 README 文件",
              @"detail" : @"",
              @"cellType" : @20,
              @"imageName" : @"ic_cloudarrowdown_outlined_20"
          },
          @{@"identifier" : @"DYYYShowAllVideoQuality",
            @"title" : @"接口显示清晰选项",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_hamburgernut_outlined_20"},
          @{@"identifier" : @"DYYYEnableSheetBlur",
            @"title" : @"保存面板玻璃效果",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_list_outlined"},
          @{@"identifier" : @"DYYYSheetBlurTransparent",
            @"title" : @"面板毛玻璃透明度",
            @"detail" : @"0-1小数",
            @"cellType" : @26,
            @"imageName" : @"ic_eye_outlined_20"},
          @{@"identifier" : @"DYYYCommentLivePhotoNotWaterMark",
            @"title" : @"移除评论实况水印",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_livephoto_outlined_20"},
          @{@"identifier" : @"DYYYCommentNotWaterMark",
            @"title" : @"移除评论图片水印",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_removeimage_outlined_20"},
        @{
            @"identifier" : @"DYYYForceDownloadCommentImage",
            @"title" : @"保存评论区图片",
            @"subTitle" : @"长按评论可保存所有实况和图片",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_image_outlined"
        },
        @{
            @"identifier" : @"DYYYForceDownloadCommentAudio",
            @"title" : @"保存评论区语音",
            @"subTitle" : @"长按语音评论可下载并分享",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_playbackquaver_outlined"
        },
        @{
            @"identifier" : @"DYYYForceDownloadEmotion",
            @"title" : @"保存评论区表情包",
            @"subTitle" : @"长按评论或者长按表情包",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_emoji_outlined"
        },
          @{@"identifier" : @"DYYYForceDownloadPreviewEmotion",
            @"title" : @"保存预览页表情包",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_emoji_outlined"},
          @{@"identifier" : @"DYYYForceDownloadIMEmotion",
            @"title" : @"保存聊天页表情包",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_emoji_outlined"},
          @{@"identifier" : @"DYYYHapticFeedbackEnabled",
            @"title" : @"下载完成震动反馈",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_gearsimplify_outlined_20"}
      ];

      for (NSDictionary *dict in downloadSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict cellTapHandlers:cellTapHandlers];

          // 相册作品信息默认关闭；首次展示设置页时同步默认值
          if ([item.identifier isEqualToString:kDYYYAlbumMediaDescriptionSettingIdentifier] &&
              ![[NSUserDefaults standardUserDefaults] objectForKey:kDYYYAlbumMediaDescriptionSettingIdentifier]) {
              [DYYYSettingsHelper setUserDefaults:@NO forKey:kDYYYAlbumMediaDescriptionSettingIdentifier];
              item.isSwitchOn = NO;
          }

          // 特殊处理接口解析保存媒体选项
          if ([item.identifier isEqualToString:@"DYYYInterfaceDownload"]) {
              // 获取已保存的接口URL
              NSString *savedURL = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYInterfaceDownload"];
              item.detail = savedURL.length > 0 ? savedURL : @"不填关闭";

              item.cellTappedBlock = ^{
                NSString *defaultText = [item.detail isEqualToString:@"不填关闭"] ? @"" : item.detail;
                [DYYYSettingsHelper showTextInputAlert:@"设置媒体解析接口"
                                           defaultText:defaultText
                                           placeholder:@"解析接口以url=结尾"
                                             onConfirm:^(NSString *text) {
                                               // 保存用户输入的接口URL
                                               NSString *trimmedText = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                                               [DYYYSettingsHelper setUserDefaults:trimmedText forKey:@"DYYYInterfaceDownload"];

                                               item.detail = trimmedText.length > 0 ? trimmedText : @"不填关闭";

                                               [item refreshCell];
                                             }
                                              onCancel:nil];
              };
          }
          [downloadItems addObject:item];
      }

      // 【交互增强】分类
      NSMutableArray<AWESettingItemModel *> *interactionItems = [NSMutableArray array];
      NSArray *interactionSettings = @[
          @{
              @"identifier" : @"DYYYDisableSettingsGesture",
              @"title" : @"禁用双指长按入口",
              @"subTitle" : @"开启后将禁用双指长按弹出的设置入口，开启或者关闭此选项都需要重启抖音以生效",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_gearsimplify_outlined_20"
          },
          @{
              @"identifier" : @"DYYYEntrance",
              @"title" : @"左侧边栏快捷入口",
              @"subTitle" : @"将侧边栏替换为 DYYY 快捷入口",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_circlearrowin_outlined_20"
          },
          @{
              @"identifier" : @"DYYYDisableSidebarGesture",
              @"title" : @"禁止侧滑进入边栏",
              @"subTitle" : @"禁止在首页最左边的页面时右滑进入侧边栏",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_circlearrowin_outlined_20"
          },
          @{
              @"identifier" : @"DYYYVideoGesture",
              @"title" : @"横屏视频交互增强",
              @"subTitle" : @"横屏看视频时，左侧20%上下滑调亮度，右侧20%上下滑调音量（中间区域保持翻页）",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_phonearrowdown_outlined_20"
          },
          @{
              @"identifier" : @"DYYYDisableAutoEnterLive",
              @"title" : @"禁用自动进入直播",
              @"subTitle" : @"禁止顶栏直播下自动进入直播间",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_video_outlined_20"
          },
          @{
              @"identifier" : @"DYYYDisableAutoHideLive",
              @"title" : @"禁止直播标签收缩",
              @"subTitle" : @"禁止直播类型选择标签自动收缩成直播发现标签",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_video_outlined_20"
          },
          @{@"identifier" : @"DYYYEnableSaveAvatar",
            @"title" : @"启用保存他人头像",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_personcircleclean_outlined_20"},
          @{@"identifier" : @"DYYYCommentCopyText",
            @"title" : @"复制评论移除昵称",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_at_outlined_20"},
          @{
              @"identifier" : @"DYYYBioCopyText",
              @"title" : @"长按简介复制简介",
              @"subTitle" : @"长按个人主页的简介复制",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_rectangleonrectangleup_outlined_20"
          },
          @{
              @"identifier" : @"DYYYLongPressCopyTextEnabled",
              @"title" : @"长按文案复制文案",
              @"subTitle" : @"长按视频左下角的文案复制",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_rectangleonrectangleup_outlined_20"
          },
          @{
              @"identifier" : @"DYYYMusicCopyText",
              @"title" : @"评论音乐点击复制",
              @"subTitle" : @"含有音乐的视频打开评论区时，移除顶部歌曲去汽水听，点击复制歌曲名",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_quaver_outlined_20"
          },
          @{@"identifier" : @"DYYYAutoSelectOriginalPhoto",
            @"title" : @"启用自动勾选原图",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_image_outlined_20"},
          @{
              @"identifier" : @"DYYYEnableModernPanel",
              @"title" : @"启用新版长按面板",
              @"subTitle" : @"启用抖音灰度测试的新版长按面板",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_squaresplit_outlined_20"
          },
          @{@"identifier" : @"DYYYLongPressPanelBlur",
            @"title" : @"长按面板玻璃效果",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_squaresplit_outlined_20"},
          @{@"identifier" : @"DYYYLongPressPanelDark",
            @"title" : @"长按面板深色模式",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_sun_outlined"},
          @{
              @"identifier" : @"DYYYDefaultEnterWorks",
              @"title" : @"资料默认进入作品",
              @"subTitle" : @"禁止个人资料页自动进入橱窗等页面",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_playsquarestack_outlined_20"
          },
          @{@"identifier" : @"DYYYDisableHomeRefresh",
            @"title" : @"禁用点击首页刷新",
            @"detail" : @"",
            @"cellType" : @6,
            @"imageName" : @"ic_arrowcircle_outlined_20"},
          @{
              @"identifier" : @"DYYYDisableDoubleTapLike",
              @"title" : @"禁用双击视频点赞",
              @"subTitle" : @"同时会禁用官方纯净模式的双击点赞",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_thumbsup_outlined_20"
          },
          @{
              @"identifier" : @"DYYYEnableDoubleOpenComment",
              @"title" : @"启用双击打开评论",
              @"subTitle" : @"与“双击打开菜单”互斥",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_comment_outlined_20"
          },
          @{
              @"identifier" : @"DYYYCommentShowDanmaku",
              @"title" : @"查看评论显示弹幕",
              @"subTitle" : @"打开评论区时保持弹幕可见",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_dansquare_outlined_20"
          },
          @{
              @"identifier" : @"DYYYEnableDoubleTapMenu",
              @"title" : @"启用双击打开菜单",
              @"subTitle" : @"与“双击打开评论”互斥，下方自定义",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_xiaoxihuazhonghua_outlined_20"
          },
          @{
              @"identifier" : @"DYYYDoubleTapMenuSettings",
              @"title" : @"设置双击菜单项目",
              @"subTitle" : @"自定义双击打开菜单需要显示的项目",
              @"detail" : @"",
              @"cellType" : @20,
              @"imageName" : @"ic_squaresplit_outlined_20"
          }
      ];

      for (NSDictionary *dict in interactionSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict];
          if ([item.identifier isEqualToString:@"DYYYDoubleTapMenuSettings"]) {
              __weak AWESettingItemModel *weakItem = item;
              item.cellTappedBlock = ^{
                __strong AWESettingItemModel *strongItem = weakItem;
                if (!strongItem || !strongItem.isEnable)
                    return;
                NSMutableArray<AWESettingItemModel *> *doubleTapItems = [NSMutableArray array];
                NSArray *doubleTapFunctions = @[
                    @{@"identifier" : @"DYYYDoubleTapDownload",
                      @"title" : @"保存视频/图片",
                      @"detail" : @"",
                      @"cellType" : @6,
                      @"imageName" : @"ic_boxarrowdown_outlined"},
                    @{@"identifier" : @"DYYYDoubleTapDownloadAudio",
                      @"title" : @"保存音频",
                      @"detail" : @"",
                      @"cellType" : @6,
                      @"imageName" : @"ic_boxarrowdown_outlined"},
                    @{@"identifier" : @"DYYYDoubleInterfaceDownload",
                      @"title" : @"接口保存",
                      @"subTitle" : @"需先开启并填写「媒体保存 → 接口解析保存媒体」接口地址后才会显示",
                      @"detail" : @"",
                      @"cellType" : @37,
                      @"imageName" : @"ic_cloudarrowdown_outlined_20"},
                    @{@"identifier" : @"DYYYDoubleCreateVideo",
                      @"title" : @"制作视频",
                      @"subTitle" : @"仅在图文/图集作品的双击菜单中显示（将图片合成为视频）",
                      @"detail" : @"",
                      @"cellType" : @37,
                      @"imageName" : @"ic_videosearch_outlined_20"},
                    @{@"identifier" : @"DYYYDoubleTapCopyDesc",
                      @"title" : @"复制文案",
                      @"detail" : @"",
                      @"cellType" : @6,
                      @"imageName" : @"ic_rectangleonrectangleup_outlined_20"},
                    @{@"identifier" : @"DYYYDoubleTapComment",
                      @"title" : @"打开评论",
                      @"detail" : @"",
                      @"cellType" : @6,
                      @"imageName" : @"ic_comment_outlined_20"},
                    @{@"identifier" : @"DYYYDoubleTapLike",
                      @"title" : @"点赞视频",
                      @"detail" : @"",
                      @"cellType" : @6,
                      @"imageName" : @"ic_heart_outlined_20"},
                    @{@"identifier" : @"DYYYDoubleTapshowSharePanel",
                      @"title" : @"分享视频",
                      @"detail" : @"",
                      @"cellType" : @6,
                      @"imageName" : @"ic_share_outlined"},
                ];

                for (NSDictionary *dict in doubleTapFunctions) {
                    AWESettingItemModel *functionItem = [DYYYSettingsHelper createSettingItem:dict];
                    [doubleTapItems addObject:functionItem];
                }
                NSMutableArray *sections = [NSMutableArray array];
                [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"设置双击菜单项目" items:doubleTapItems]];
                AWESettingBaseViewController *subVC = [DYYYSettingsHelper createSubSettingsViewController:@"设置双击菜单项目" sections:sections];
                [rootVC.navigationController pushViewController:(UIViewController *)subVC animated:YES];
              };
          }

          if ([item.identifier isEqualToString:@"DYYYLongPressPanelDark"]) {
              BOOL isDarkPanelEnabled = [DYYYSettingsHelper getUserDefaults:item.identifier];
              item.svgIconImageName = isDarkPanelEnabled ? @"ic_moon_outlined" : @"ic_sun_outlined";

              void (^originalSwitchChangedBlock)(void) = item.switchChangedBlock;

              __weak AWESettingItemModel *weakItem = item;
              item.switchChangedBlock = ^{
                __strong AWESettingItemModel *strongItem = weakItem;
                if (!strongItem)
                    return;

                if (originalSwitchChangedBlock) {
                    originalSwitchChangedBlock();
                }

                if (strongItem.isSwitchOn) {
                    strongItem.svgIconImageName = @"ic_moon_outlined";
                } else {
                    strongItem.svgIconImageName = @"ic_sun_outlined";
                }
                [strongItem refreshCell];
              };
          }

          [interactionItems addObject:item];
      }

      // 创建并组织所有section
      NSMutableArray *sections = [NSMutableArray array];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"长按面板设置" items:longPressItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"媒体保存" items:downloadItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"交互增强" items:interactionItems]];
      return sections;
    };
    [searchableCategoryBuilders addObject:@{@"title" : @"增强设置", @"builder" : buildEnhanceSections}];
    enhanceSettingItem.cellTappedBlock = ^{
      AWESettingBaseViewController *subVC = [DYYYSettingsHelper createSubSettingsViewController:@"增强设置" sections:buildEnhanceSections()];
      [rootVC.navigationController pushViewController:(UIViewController *)subVC animated:YES];
    };

    [mainItems addObject:enhanceSettingItem];

    // 创建悬浮按钮设置分类项
    AWESettingItemModel *floatButtonSettingItem = [[%c(AWESettingItemModel) alloc] init];
    floatButtonSettingItem.identifier = @"DYYYFloatButtonSettings";
    floatButtonSettingItem.title = @"悬浮按钮";
    floatButtonSettingItem.type = 0;
    floatButtonSettingItem.svgIconImageName = @"ic_gongchuang_outlined_20";
    floatButtonSettingItem.cellType = 26;
    floatButtonSettingItem.colorStyle = 0;
    floatButtonSettingItem.isEnable = YES;
    DYYYSectionBuilderBlock buildFloatButtonSections = ^NSArray<AWESettingSectionModel *> * {
      // 创建悬浮按钮设置二级界面的设置项

      // 快捷倍速section
      NSMutableArray<AWESettingItemModel *> *speedButtonItems = [NSMutableArray array];

      // 倍速按钮
      AWESettingItemModel *enableSpeedButton = [DYYYSettingsHelper
          createSettingItem:
              @{@"identifier" : @"DYYYEnableFloatSpeedButton",
                @"title" : @"启用快捷倍速按钮",
                @"detail" : @"",
                @"cellType" : @6,
                @"imageName" : @"ic_xspeed_outlined"}];
      [speedButtonItems addObject:enableSpeedButton];

      // 添加倍速设置项
      AWESettingItemModel *speedSettingsItem = [[%c(AWESettingItemModel) alloc] init];
      speedSettingsItem.identifier = @"DYYYSpeedSettings";
      speedSettingsItem.title = @"快捷倍速数值设置";
      speedSettingsItem.type = 0;
      speedSettingsItem.svgIconImageName = @"ic_speed_outlined_20";
      speedSettingsItem.cellType = 26;
      speedSettingsItem.colorStyle = 0;
      speedSettingsItem.isEnable = YES;

      // 获取已保存的倍速数值设置
      NSString *savedSpeedSettings = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYSpeedSettings"];
      // 如果没有设置过，使用默认值
      if (!savedSpeedSettings || savedSpeedSettings.length == 0) {
          savedSpeedSettings = @"1.0,1.25,1.5,2.0";
      }
      speedSettingsItem.detail = [NSString stringWithFormat:@"%@", savedSpeedSettings];
      speedSettingsItem.cellTappedBlock = ^{
        [DYYYSettingsHelper showTextInputAlert:@"设置快捷倍速数值"
                                   defaultText:speedSettingsItem.detail
                                   placeholder:@"使用半角逗号(,)分隔倍速值"
                                     onConfirm:^(NSString *text) {
                                       // 保存用户输入的倍速值
                                       NSString *trimmedText = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                                       [[NSUserDefaults standardUserDefaults] setObject:trimmedText forKey:@"DYYYSpeedSettings"];
speedSettingsItem.detail = trimmedText;
                                       [speedSettingsItem refreshCell];
                                     }
                                      onCancel:nil];
      };

      // 添加自动恢复倍速设置项
      AWESettingItemModel *autoRestoreSpeedItem = [[%c(AWESettingItemModel) alloc] init];
      autoRestoreSpeedItem.identifier = @"DYYYAutoRestoreSpeed";
      autoRestoreSpeedItem.title = @"自动恢复默认倍速";
      autoRestoreSpeedItem.detail = @"";
      autoRestoreSpeedItem.type = 1000;
      autoRestoreSpeedItem.svgIconImageName = @"ic_switch_outlined";
      autoRestoreSpeedItem.cellType = 6;
      autoRestoreSpeedItem.colorStyle = 0;
      autoRestoreSpeedItem.isEnable = YES;
      autoRestoreSpeedItem.isSwitchOn = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYAutoRestoreSpeed"];
      autoRestoreSpeedItem.switchChangedBlock = ^{
        BOOL newValue = !autoRestoreSpeedItem.isSwitchOn;
        autoRestoreSpeedItem.isSwitchOn = newValue;
        [[NSUserDefaults standardUserDefaults] setBool:newValue forKey:@"DYYYAutoRestoreSpeed"];
};
      [speedButtonItems addObject:autoRestoreSpeedItem];

      AWESettingItemModel *showXItem = [[%c(AWESettingItemModel) alloc] init];
      showXItem.identifier = @"DYYYSpeedButtonShowX";
      showXItem.title = @"倍速按钮显示后缀";
      showXItem.detail = @"";
      showXItem.type = 1000;
      showXItem.svgIconImageName = @"ic_pensketch_outlined_20";
      showXItem.cellType = 6;
      showXItem.colorStyle = 0;
      showXItem.isEnable = YES;
      showXItem.isSwitchOn = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYSpeedButtonShowX"];
      showXItem.switchChangedBlock = ^{
        BOOL newValue = !showXItem.isSwitchOn;
        showXItem.isSwitchOn = newValue;
        [[NSUserDefaults standardUserDefaults] setBool:newValue forKey:@"DYYYSpeedButtonShowX"];
};
      [speedButtonItems addObject:showXItem];
      // 添加按钮大小配置项
      AWESettingItemModel *buttonSizeItem = [[%c(AWESettingItemModel) alloc] init];
      buttonSizeItem.identifier = @"DYYYSpeedButtonSize";
      buttonSizeItem.title = @"快捷倍速按钮大小";
      // 获取当前的按钮大小，如果没有设置则默认为32
      CGFloat currentButtonSize = [[NSUserDefaults standardUserDefaults] floatForKey:@"DYYYSpeedButtonSize"] ?: 32;
      buttonSizeItem.detail = [NSString stringWithFormat:@"%.0f", currentButtonSize];
      buttonSizeItem.type = 0;
      buttonSizeItem.svgIconImageName = @"ic_zoomin_outlined_20";
      buttonSizeItem.cellType = 26;
      buttonSizeItem.colorStyle = 0;
      buttonSizeItem.isEnable = YES;
      buttonSizeItem.cellTappedBlock = ^{
        NSString *currentValue = [NSString stringWithFormat:@"%.0f", currentButtonSize];
        [DYYYSettingsHelper showTextInputAlert:@"设置按钮大小"
                                   defaultText:currentValue
                                   placeholder:@"请输入20-60之间的数值"
                                     onConfirm:^(NSString *text) {
                                       NSInteger size = [text integerValue];
                                       if (size >= 20 && size <= 60) {
                                           [[NSUserDefaults standardUserDefaults] setFloat:size forKey:@"DYYYSpeedButtonSize"];
                                           buttonSizeItem.detail = [NSString stringWithFormat:@"%.0f", (CGFloat)size];
                                           [buttonSizeItem refreshCell];
                                       } else {
                                           [DYYYUtils showToast:@"请输入20-60之间的有效数值"];
                                       }
                                     }
                                      onCancel:nil];
      };

      [speedButtonItems addObject:buttonSizeItem];

      // 新增倍速按钮自定义图片选项
      AWESettingItemModel *speedButtonIcon = [DYYYSettingsHelper createIconCustomizationItemWithIdentifier:@"DYYYSpeedButtonIcon"
                                                                                                     title:@"倍速按钮图标"
                                                                                                   svgIcon:@"ic_roaming_outlined"
                                                                                                  saveFile:@"beisu.gif"];
      [speedButtonItems addObject:speedButtonIcon];

      [speedButtonItems addObject:speedSettingsItem];

      NSMutableArray<AWESettingItemModel *> *speedDependentItems = [NSMutableArray array];
      for (AWESettingItemModel *item in speedButtonItems) {
          if (item != enableSpeedButton) {
              [speedDependentItems addObject:item];
          }
      }
      void (^refreshSpeedDependentItems)(void) = ^{
        for (AWESettingItemModel *item in speedDependentItems) {
            [DYYYSettingsHelper applyDependencyRulesForItem:item];
            [item refreshCell];
        }
      };

      refreshSpeedDependentItems();

      void (^originalSpeedSwitchChangedBlock)(void) = enableSpeedButton.switchChangedBlock;
      enableSpeedButton.switchChangedBlock = ^{
        if (originalSpeedSwitchChangedBlock) {
            originalSpeedSwitchChangedBlock();
        }
        refreshSpeedDependentItems();
      };

      // 一键清屏section
      NSMutableArray<AWESettingItemModel *> *clearButtonItems = [NSMutableArray array];

      // 清屏按钮
      AWESettingItemModel *enableClearButton = [DYYYSettingsHelper
          createSettingItem:
              @{@"identifier" : @"DYYYEnableFloatClearButton",
                @"title" : @"一键清屏按钮",
                @"detail" : @"",
                @"cellType" : @6,
                @"imageName" : @"ic_eyeslash_outlined_16"}];
      [clearButtonItems addObject:enableClearButton];

      // 添加清屏按钮大小配置项
      AWESettingItemModel *clearButtonSizeItem = [[%c(AWESettingItemModel) alloc] init];
      clearButtonSizeItem.identifier = @"DYYYEnableFloatClearButtonSize";
      clearButtonSizeItem.title = @"清屏按钮大小";
      // 获取当前的按钮大小，如果没有设置则默认为40
      CGFloat currentClearButtonSize = [[NSUserDefaults standardUserDefaults] floatForKey:@"DYYYEnableFloatClearButtonSize"] ?: 40;
      clearButtonSizeItem.detail = [NSString stringWithFormat:@"%.0f", currentClearButtonSize];
      clearButtonSizeItem.type = 0;
      clearButtonSizeItem.svgIconImageName = @"ic_zoomin_outlined_20";
      clearButtonSizeItem.cellType = 26;
      clearButtonSizeItem.colorStyle = 0;
      clearButtonSizeItem.isEnable = YES;
      clearButtonSizeItem.cellTappedBlock = ^{
        NSString *currentValue = [NSString stringWithFormat:@"%.0f", currentClearButtonSize];
        [DYYYSettingsHelper showTextInputAlert:@"设置清屏按钮大小"
                                   defaultText:currentValue
                                   placeholder:@"请输入20-60之间的数值"
                                     onConfirm:^(NSString *text) {
                                       NSInteger size = [text integerValue];
                                       // 确保输入值在有效范围内
                                       if (size >= 20 && size <= 60) {
                                           [[NSUserDefaults standardUserDefaults] setFloat:size forKey:@"DYYYEnableFloatClearButtonSize"];
                                           clearButtonSizeItem.detail = [NSString stringWithFormat:@"%.0f", (CGFloat)size];
                                           [clearButtonSizeItem refreshCell];
                                       } else {
                                           [DYYYUtils showToast:@"请输入20-60之间的有效数值"];
                                       }
                                     }
                                      onCancel:nil];
      };
      [clearButtonItems addObject:clearButtonSizeItem];

      // 添加清屏按钮自定义图标选项
      AWESettingItemModel *clearButtonIcon = [DYYYSettingsHelper createIconCustomizationItemWithIdentifier:@"DYYYClearButtonIcon"
                                                                                                     title:@"清屏按钮图标"
                                                                                                   svgIcon:@"ic_roaming_outlined"
                                                                                                  saveFile:@"qingping.gif"];

      [clearButtonItems addObject:clearButtonIcon];
      // 清屏隐藏弹幕
      AWESettingItemModel *hideDanmakuButton = [DYYYSettingsHelper
          createSettingItem:
              @{@"identifier" : @"DYYYHideDanmaku",
                @"title" : @"清屏隐藏弹幕",
                @"detail" : @"",
                @"cellType" : @6,
                @"imageName" : @"ic_eyeslash_outlined_16"}];
      [clearButtonItems addObject:hideDanmakuButton];

      AWESettingItemModel *enableqingButton = [DYYYSettingsHelper createSettingItem:@{
          @"identifier" : @"DYYYRemoveTimeProgress",
          @"title" : @"清屏移除进度",
          @"subTitle" : @"清屏状态下完全移除时间进度条",
          @"detail" : @"",
          @"cellType" : @37,
          @"imageName" : @"ic_eyeslash_outlined_16"
      }];
      [clearButtonItems addObject:enableqingButton];
      // 清屏隐藏时间进度
      AWESettingItemModel *enableqingButton1 = [DYYYSettingsHelper createSettingItem:@{
          @"identifier" : @"DYYYHideTimeProgress",
          @"title" : @"清屏隐藏进度",
          @"subTitle" : @"原始位置可拖动时间进度条",
          @"detail" : @"",
          @"cellType" : @37,
          @"imageName" : @"ic_eyeslash_outlined_16"
      }];
      [clearButtonItems addObject:enableqingButton1];
      AWESettingItemModel *hideSliderButton = [DYYYSettingsHelper createSettingItem:@{
          @"identifier" : @"DYYYHideSlider",
          @"title" : @"清屏隐藏滑条",
          @"subTitle" : @"清屏状态下隐藏多图片下方的滑条",
          @"detail" : @"",
          @"cellType" : @37,
          @"imageName" : @"ic_eyeslash_outlined_16"
      }];
      [clearButtonItems addObject:hideSliderButton];
      AWESettingItemModel *hideChapterButton = [DYYYSettingsHelper createSettingItem:@{
          @"identifier" : @"DYYYHideChapter",
          @"title" : @"清屏隐藏章节",
          @"subTitle" : @"清屏状态下隐藏部分视频出现的章节进度显示",
          @"detail" : @"",
          @"cellType" : @37,
          @"imageName" : @"ic_eyeslash_outlined_16"
      }];
      [clearButtonItems addObject:hideChapterButton];
      AWESettingItemModel *hideTabButton = [DYYYSettingsHelper
          createSettingItem:
              @{@"identifier" : @"DYYYHideTabBar",
                @"title" : @"清屏隐藏底栏",
                @"detail" : @"",
                @"cellType" : @6,
                @"imageName" : @"ic_eyeslash_outlined_16"}];
      [clearButtonItems addObject:hideTabButton];
      AWESettingItemModel *hideSpeedButton = [DYYYSettingsHelper createSettingItem:@{
          @"identifier" : @"DYYYHideSpeed",
          @"title" : @"清屏隐藏倍速",
          @"subTitle" : @"清屏状态下隐藏DYYY的倍速按钮",
          @"detail" : @"",
          @"cellType" : @37,
          @"imageName" : @"ic_eyeslash_outlined_16"
      }];
      [clearButtonItems addObject:hideSpeedButton];
      AWESettingItemModel *hideAutoPlayButton = [DYYYSettingsHelper createSettingItem:@{
          @"identifier" : @"DYYYHideAutoPlay",
          @"title" : @"清屏隐藏连播",
          @"subTitle" : @"清屏状态下隐藏DYYY的悬浮自动连播按钮",
          @"detail" : @"",
          @"cellType" : @37,
          @"imageName" : @"ic_eyeslash_outlined_16"
      }];
      [clearButtonItems addObject:hideAutoPlayButton];
      // 获取清屏按钮的当前开关状态
      BOOL isEnabled = [DYYYSettingsHelper getUserDefaults:@"DYYYEnableFloatClearButton"];
      for (AWESettingItemModel *item in clearButtonItems) {
          if (item == enableClearButton) {
              continue;
          }
          item.isEnable = isEnabled;
      }

      // 自动连播按钮 section（支持自由悬浮或嵌入主页右侧点赞/收藏同一列）
      NSMutableArray<AWESettingItemModel *> *autoPlayButtonItems = [NSMutableArray array];
      AWESettingItemModel *enableAutoPlayButton = [DYYYSettingsHelper createSettingItem:@{
          @"identifier" : @"DYYYEnableFloatAutoPlayButton",
          @"title" : @"启用自动连播按钮",
          @"subTitle" : @"点击实时切换自动连播状态（默认内置经典风格图标，支持自由悬浮或嵌入右侧栏）",
          @"detail" : @"",
          @"cellType" : @37,
          @"imageName" : @"ic_play_outlined_12"
      }];
      void (^origEnableAutoPlaySwitch)(void) = [enableAutoPlayButton.switchChangedBlock copy];
      enableAutoPlayButton.switchChangedBlock = ^{
        if (origEnableAutoPlaySwitch) {
            origEnableAutoPlaySwitch();
        }
        DYYYRefreshAutoPlayButtonState();
      };
      [autoPlayButtonItems addObject:enableAutoPlayButton];

      AWESettingItemModel *autoPlayInRightStackItem = [DYYYSettingsHelper createSettingItem:@{
          @"identifier" : @"DYYYAutoPlayButtonInRightStack",
          @"title" : @"嵌入右侧操作栏",
          @"subTitle" : @"将自动连播按钮放在右侧点赞/收藏/分享同一列，间距与原生一致并跟随「右侧栏缩放度」控制（关闭时为自由悬浮按钮）",
          @"detail" : @"",
          @"cellType" : @37,
          @"imageName" : @"ic_squaresplit_outlined_20"
      }];
      void (^origRightStackSwitch)(void) = [autoPlayInRightStackItem.switchChangedBlock copy];
      autoPlayInRightStackItem.switchChangedBlock = ^{
        if (origRightStackSwitch) {
            origRightStackSwitch();
        }
        DYYYRefreshAutoPlayButtonState();
      };
      [autoPlayButtonItems addObject:autoPlayInRightStackItem];

      AWESettingItemModel *autoPlaySizeItem = [[%c(AWESettingItemModel) alloc] init];
      autoPlaySizeItem.identifier = @"DYYYAutoPlayButtonSize";
      autoPlaySizeItem.title = @"连播按钮大小";
      autoPlaySizeItem.subTitle = @"留空或填 0 默认与右侧点赞/收藏图标一致；嵌入右侧操作栏时会跟随「右侧栏缩放度」缩放";
      CGFloat currentAutoPlaySize = [[NSUserDefaults standardUserDefaults] floatForKey:@"DYYYAutoPlayButtonSize"];
      autoPlaySizeItem.detail = (currentAutoPlaySize >= 20.0 && currentAutoPlaySize <= 60.0) ? [NSString stringWithFormat:@"%.0f", currentAutoPlaySize] : @"默认(同右侧图标)";
      autoPlaySizeItem.type = 0;
      autoPlaySizeItem.svgIconImageName = @"ic_zoomin_outlined_20";
      autoPlaySizeItem.cellType = 20;
      autoPlaySizeItem.colorStyle = 0;
      autoPlaySizeItem.isEnable = [DYYYSettingsHelper getUserDefaults:@"DYYYEnableFloatAutoPlayButton"];
      __weak AWESettingItemModel *weakAutoPlaySizeItem = autoPlaySizeItem;
      autoPlaySizeItem.cellTappedBlock = ^{
        __strong AWESettingItemModel *strongItem = weakAutoPlaySizeItem;
        if (!strongItem || !strongItem.isEnable) return;
        CGFloat saved = [[NSUserDefaults standardUserDefaults] floatForKey:@"DYYYAutoPlayButtonSize"];
        NSString *defaultText = (saved >= 20.0 && saved <= 60.0) ? [NSString stringWithFormat:@"%.0f", saved] : @"";
        [DYYYSettingsHelper showTextInputAlert:@"设置连播按钮大小"
                                   defaultText:defaultText
                                   placeholder:@"输入 20-60，留空恢复默认(同右侧图标)"
                                     onConfirm:^(NSString *text) {
                                       NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                                       if (trimmed.length == 0 || [trimmed floatValue] == 0.0f) {
                                           [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"DYYYAutoPlayButtonSize"];
                                           strongItem.detail = @"默认(同右侧图标)";
                                           [strongItem refreshCell];
                                           DYYYRefreshAutoPlayButtonState();
                                           return;
                                       }
                                       CGFloat size = [trimmed floatValue];
                                       if (size >= 20.0 && size <= 60.0) {
                                           [[NSUserDefaults standardUserDefaults] setFloat:size forKey:@"DYYYAutoPlayButtonSize"];
                                           strongItem.detail = [NSString stringWithFormat:@"%.0f", size];
                                           [strongItem refreshCell];
                                           DYYYRefreshAutoPlayButtonState();
                                       } else {
                                           [DYYYUtils showToast:@"请输入 20-60 之间的数值，或留空恢复默认"];
                                       }
                                     }
                                      onCancel:nil];
      };
      [autoPlayButtonItems addObject:autoPlaySizeItem];

      AWESettingItemModel *autoPlayOffIconItem = [DYYYSettingsHelper createIconCustomizationItemWithIdentifier:@"DYYYAutoPlayButtonIcon"
                                                                                                         title:@"连播关闭态图标"
                                                                                                       svgIcon:@"ic_roaming_outlined"
                                                                                                      saveFile:@"zidonglianbo.gif"];
      autoPlayOffIconItem.subTitle = @"自定义未开启自动连播时的图标（未设置默认使用经典风格图标）";
      autoPlayOffIconItem.cellType = 20;
      [autoPlayButtonItems addObject:autoPlayOffIconItem];

      AWESettingItemModel *autoPlayOnIconItem = [DYYYSettingsHelper createIconCustomizationItemWithIdentifier:@"DYYYAutoPlayButtonOnIcon"
                                                                                                        title:@"连播开启态图标"
                                                                                                      svgIcon:@"ic_roaming_outlined"
                                                                                                     saveFile:@"zidonglianbo_on.gif"];
      autoPlayOnIconItem.subTitle = @"自定义开启自动连播时的图标（可留空，默认使用经典高亮图标）";
      autoPlayOnIconItem.cellType = 20;
      [autoPlayButtonItems addObject:autoPlayOnIconItem];

      BOOL isAutoPlayFloatEnabled = [DYYYSettingsHelper getUserDefaults:@"DYYYEnableFloatAutoPlayButton"];
      for (AWESettingItemModel *item in autoPlayButtonItems) {
          if (item == enableAutoPlayButton) {
              continue;
          }
          item.isEnable = isAutoPlayFloatEnabled;
      }

      // 创建并组织所有section
      NSMutableArray *sections = [NSMutableArray array];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"快捷倍速" items:speedButtonItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"一键清屏" items:clearButtonItems]];
      [sections addObject:[DYYYSettingsHelper createSectionWithTitle:@"自动连播"
                                                         footerTitle:@"自由悬浮模式支持拖动、长按锁定位置；开启「嵌入右侧操作栏」后将直接排列在点赞/收藏/分享下方并保持原生间距"
                                                               items:autoPlayButtonItems]];

      return sections;
    };
    [searchableCategoryBuilders addObject:@{@"title" : @"悬浮按钮", @"builder" : buildFloatButtonSections}];
    floatButtonSettingItem.cellTappedBlock = ^{
      AWESettingBaseViewController *subVC = [DYYYSettingsHelper createSubSettingsViewController:@"悬浮按钮" sections:buildFloatButtonSections()];
      [rootVC.navigationController pushViewController:(UIViewController *)subVC animated:YES];
    };
    [mainItems addObject:floatButtonSettingItem];

    // 创建 ABTest 一级目录分类项（内含总开关与说明备注）
    AWESettingItemModel *abTestSettingItem = [[%c(AWESettingItemModel) alloc] init];
    abTestSettingItem.identifier = @"DYYYABTestSettings";
    abTestSettingItem.title = @"ABTest 配置";
    abTestSettingItem.type = 0;
    abTestSettingItem.svgIconImageName = @"ic_fire_outlined_20";
    abTestSettingItem.cellType = 26;
    abTestSettingItem.colorStyle = 0;
    abTestSettingItem.isEnable = YES;
    DYYYSectionBuilderBlock buildABTestSections = ^NSArray<AWESettingSectionModel *> * {
      NSMutableArray<AWESettingItemModel *> *masterItems = [NSMutableArray array];
      AWESettingItemModel *masterSwitchItem = [DYYYSettingsHelper
          createSettingItem:@{
              @"identifier" : @"DYYYABTestMasterEnabled",
              @"title" : @"启用 ABTest 自定义配置",
              @"subTitle" : @"控制抖音服务端灰度实验参数（如新老界面、实验开关）。默认关闭时不拦截也不拉取远程配置；不影响底栏高度设置。",
              @"detail" : @"",
              @"cellType" : @37,
              @"imageName" : @"ic_fire_outlined_20"
          }];
      [masterItems addObject:masterSwitchItem];

      NSMutableArray<AWESettingItemModel *> *hotUpdateItems = [NSMutableArray array];
      NSArray *hotUpdateSettings = @[
          @{@"identifier" : @"DYYYABTestBlockEnabled",
            @"title" : @"禁止下发配置",
            @"subTitle" : @"阻止抖音从服务端拉取或覆盖新的 ABTest 实验配置",
            @"detail" : @"",
            @"cellType" : @37,
            @"imageName" : @"ic_fire_outlined_20"},
          @{@"identifier" : @"DYYYABTestModeString",
            @"title" : @"配置应用方式",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_enterpriseservice_outlined"},
          @{@"identifier" : @"DYYYRemoteConfigURL",
            @"title" : @"远程配置地址",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_cloudarrowdown_outlined_20"},
          @{@"identifier" : @"DYYYCheckUpdate",
            @"title" : @"检查配置更新",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_cloudarrowdown_outlined_20"},
          @{@"identifier" : @"SaveCurrentABTestData",
            @"title" : @"导出当前配置",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_memorycard_outlined_20"},
          @{@"identifier" : @"SaveABTestConfigFile",
            @"title" : @"导出本地配置",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_memorycard_outlined_20"},
          @{@"identifier" : @"LoadABTestConfigFile",
            @"title" : @"导入本地配置",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_phonearrowup_outlined_20"},
          @{@"identifier" : @"DeleteABTestConfigFile",
            @"title" : @"删除本地配置",
            @"detail" : @"",
            @"cellType" : @26,
            @"imageName" : @"ic_trash_outlined_20"}
      ];

      __block AWESettingItemModel *blockItemRef = nil;
      __block AWESettingItemModel *modeItemRef = nil;
      __block AWESettingItemModel *saveCurrentItemRef = nil;
      __block BOOL saveCurrentDataReady = NO;
      __block AWESettingItemModel *saveABTestConfigFileItemRef = nil;
      __block BOOL saveLocalFileReady = NO;
      __block AWESettingItemModel *remoteURLItemRef = nil;
      __block AWESettingItemModel *checkUpdateItemRef = nil;
      __block AWESettingItemModel *loadConfigItemRef = nil;
      __block AWESettingItemModel *deleteConfigItemRef = nil;

      void (^refreshSaveABTestConfigFileItem)(void) = ^{
        if (!saveABTestConfigFileItemRef)
            return;

        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
          __weak AWESettingItemModel *weakSaveItem = saveABTestConfigFileItemRef;
          __strong AWESettingItemModel *strongSaveItem = weakSaveItem;
          if (!strongSaveItem) {
              return;
          }

          NSFileManager *fileManager = [NSFileManager defaultManager];
          NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
          NSString *documentsDirectory = [paths firstObject];
          NSString *dyyyFolderPath = [documentsDirectory stringByAppendingPathComponent:@"DYYY"];
          NSString *jsonFilePath = [dyyyFolderPath stringByAppendingPathComponent:@"abtest_data_fixed.json"];

          NSString *loadingStatus = [DYYYABTestHook isLocalConfigLoaded] ? @"已加载：" : @"未加载：";
          NSString *detailText = nil;
          BOOL isItemEnable = NO;

          if (![fileManager fileExistsAtPath:jsonFilePath]) {
              detailText = [NSString stringWithFormat:@"%@ (文件不存在)", loadingStatus];
              isItemEnable = NO;
          } else {
              NSError *attributesError = nil;
              NSDictionary *attributes = [fileManager attributesOfItemAtPath:jsonFilePath error:&attributesError];
              if (!attributesError && attributes) {
                  unsigned long long jsonFileSize = [attributes fileSize];
                  detailText = [NSString stringWithFormat:@"%@ %@", loadingStatus, [DYYYUtils formattedSize:jsonFileSize]];
                  isItemEnable = YES;
              } else {
                  detailText = [NSString stringWithFormat:@"%@ (读取失败: %@)", loadingStatus, attributesError.localizedDescription ?: @"未知错误"];
                  isItemEnable = NO;
              }
          }

          dispatch_async(dispatch_get_main_queue(), ^{
            saveLocalFileReady = isItemEnable;
            BOOL masterOn = [DYYYSettingsHelper getUserDefaults:@"DYYYABTestMasterEnabled"];
            __strong AWESettingItemModel *strongSaveItemAgain = weakSaveItem;
            if (strongSaveItemAgain) {
                strongSaveItemAgain.detail = detailText;
                strongSaveItemAgain.isEnable = (masterOn && isItemEnable);
                [strongSaveItemAgain refreshCell];
            }
          });
        });
      };

      void (^refreshConfigConflictState)(void) = ^{
        BOOL masterOn = [DYYYSettingsHelper getUserDefaults:@"DYYYABTestMasterEnabled"];
        if (blockItemRef) {
            blockItemRef.isEnable = masterOn;
            [blockItemRef refreshCell];
        }
        if (modeItemRef) {
            modeItemRef.isEnable = masterOn;
            [modeItemRef refreshCell];
        }
        if (saveCurrentItemRef) {
            saveCurrentItemRef.isEnable = (masterOn && saveCurrentDataReady);
            [saveCurrentItemRef refreshCell];
        }
        if (saveABTestConfigFileItemRef) {
            saveABTestConfigFileItemRef.isEnable = (masterOn && saveLocalFileReady);
            [saveABTestConfigFileItemRef refreshCell];
        }

        if (!masterOn) {
            if (loadConfigItemRef) { loadConfigItemRef.isEnable = NO; [loadConfigItemRef refreshCell]; }
            if (deleteConfigItemRef) { deleteConfigItemRef.isEnable = NO; [deleteConfigItemRef refreshCell]; }
            if (remoteURLItemRef) { remoteURLItemRef.isEnable = NO; [remoteURLItemRef refreshCell]; }
            if (checkUpdateItemRef) { checkUpdateItemRef.isEnable = NO; [checkUpdateItemRef refreshCell]; }
            return;
        }

        BOOL remoteMode = [DYYYABTestHook isRemoteMode];
        BOOL localLoaded = [DYYYABTestHook isLocalConfigLoaded];
        if (remoteMode) {
            if (loadConfigItemRef) { loadConfigItemRef.isEnable = NO; [loadConfigItemRef refreshCell]; }
            if (deleteConfigItemRef) { deleteConfigItemRef.isEnable = NO; [deleteConfigItemRef refreshCell]; }
            if (remoteURLItemRef) { remoteURLItemRef.isEnable = YES; [remoteURLItemRef refreshCell]; }
            if (checkUpdateItemRef) { checkUpdateItemRef.isEnable = YES; [checkUpdateItemRef refreshCell]; }
        } else if (localLoaded) {
            if (remoteURLItemRef) { remoteURLItemRef.isEnable = NO; [remoteURLItemRef refreshCell]; }
            if (checkUpdateItemRef) { checkUpdateItemRef.isEnable = NO; [checkUpdateItemRef refreshCell]; }
            if (loadConfigItemRef) { loadConfigItemRef.isEnable = YES; [loadConfigItemRef refreshCell]; }
            if (deleteConfigItemRef) { deleteConfigItemRef.isEnable = YES; [deleteConfigItemRef refreshCell]; }
        } else {
            if (remoteURLItemRef) { remoteURLItemRef.isEnable = YES; [remoteURLItemRef refreshCell]; }
            if (checkUpdateItemRef) { checkUpdateItemRef.isEnable = YES; [checkUpdateItemRef refreshCell]; }
            if (loadConfigItemRef) { loadConfigItemRef.isEnable = YES; [loadConfigItemRef refreshCell]; }
            if (deleteConfigItemRef) { deleteConfigItemRef.isEnable = YES; [deleteConfigItemRef refreshCell]; }
        }
      };

      __weak AWESettingItemModel *weakMasterItem = masterSwitchItem;
      masterSwitchItem.switchChangedBlock = ^{
        __strong AWESettingItemModel *strongMaster = weakMasterItem;
        if (!strongMaster) {
            return;
        }
        BOOL newVal = !strongMaster.isSwitchOn;
        strongMaster.isSwitchOn = newVal;
        [DYYYSettingsHelper setUserDefaults:@(newVal) forKey:@"DYYYABTestMasterEnabled"];
        if (newVal) {
            BOOL blockOn = [DYYYSettingsHelper getUserDefaults:@"DYYYABTestBlockEnabled"];
            [DYYYABTestHook setABTestBlockEnabled:blockOn];
            [DYYYABTestHook loadLocalABTestConfig];
            [DYYYABTestHook applyFixedABTestData];
        } else {
            [DYYYABTestHook setABTestBlockEnabled:NO];
            [DYYYUtils showToast:@"已关闭 ABTest 自定义配置，重启后完全恢复默认"];
        }
        [strongMaster refreshCell];
        refreshConfigConflictState();
      };

      [[NSNotificationCenter defaultCenter] addObserverForName:DYYY_REMOTE_CONFIG_CHANGED_NOTIFICATION
                                                        object:nil
                                                         queue:[NSOperationQueue mainQueue]
                                                    usingBlock:^(NSNotification *_Nonnull note) {
                                                      refreshConfigConflictState();
                                                    }];

      for (NSDictionary *dict in hotUpdateSettings) {
          AWESettingItemModel *item = [DYYYSettingsHelper createSettingItem:dict];

          if ([item.identifier isEqualToString:@"DYYYABTestBlockEnabled"]) {
              blockItemRef = item;
              item.switchChangedBlock = ^{
                if (!item.isEnable)
                    return;
                BOOL newValue = !item.isSwitchOn;

                if (newValue) {
                    [DYYYBottomAlertView showAlertWithTitle:@"禁止 ABTest 下发配置"
                        message:@"这将暂停接收测试新功能的推送。确定要继续吗？"
                        avatarURL:nil
                        cancelButtonText:@"取消"
                        confirmButtonText:@"确定"
                        cancelAction:^{
                          item.isSwitchOn = !newValue;
                          [item refreshCell];
                        }
                        closeAction:nil
                        confirmAction:^{
                          item.isSwitchOn = newValue;
                          [DYYYSettingsHelper setUserDefaults:@(newValue) forKey:@"DYYYABTestBlockEnabled"];
                          [DYYYABTestHook setABTestBlockEnabled:newValue];
                        }];
                } else {
                    item.isSwitchOn = newValue;
                    [DYYYSettingsHelper setUserDefaults:@(newValue) forKey:@"DYYYABTestBlockEnabled"];
                    [DYYYABTestHook setABTestBlockEnabled:NO];
                    [DYYYUtils showToast:@"已允许 ABTest 下发配置，重启后生效。"];
                }
              };
          } else if ([item.identifier isEqualToString:@"DYYYABTestModeString"]) {
              modeItemRef = item;
              BOOL isPatchMode = [DYYYABTestHook isPatchMode];
              if ([DYYYABTestHook isRemoteMode]) {
                  item.detail = isPatchMode ? @"远程模式(覆写)" : @"远程模式(替换)";
              } else {
                  item.detail = isPatchMode ? @"覆写模式" : @"替换模式";
              }

              item.cellTappedBlock = ^{
                if (!item.isEnable)
                    return;
                NSString *currentMode = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYABTestModeString"] ?: @"替换模式：忽略原配置，使用新数据";
                NSArray *modeOptions = @[ @"覆写模式：保留原设置，覆盖同名项", @"替换模式：忽略原配置，使用新数据", DYYY_REMOTE_MODE_STRING ];

                [DYYYOptionsSelectionView showWithPreferenceKey:@"DYYYABTestModeString"
                                                   optionsArray:modeOptions
                                                     headerText:@"选择本地配置的应用方式"
                                                 onPresentingVC:topView()
                                               selectionChanged:^(NSString *selectedValue) {
                                                 BOOL isPatchMode = [DYYYABTestHook isPatchMode];
                                                 if ([DYYYABTestHook isRemoteMode]) {
                                                     item.detail = isPatchMode ? @"远程模式(覆写)" : @"远程模式(替换)";
                                                 } else {
                                                     item.detail = isPatchMode ? @"覆写模式" : @"替换模式";
                                                 }

                                                 BOOL wasRemote = [[NSUserDefaults standardUserDefaults] boolForKey:DYYY_REMOTE_CONFIG_FLAG_KEY];
                                                 if ([selectedValue isEqualToString:DYYY_REMOTE_MODE_STRING]) {
                                                     [[NSUserDefaults standardUserDefaults] setBool:YES forKey:DYYY_REMOTE_CONFIG_FLAG_KEY];
                                                     refreshConfigConflictState();
                                                 } else if (wasRemote) {
                                                     [[NSUserDefaults standardUserDefaults] setBool:NO forKey:DYYY_REMOTE_CONFIG_FLAG_KEY];
                                                     refreshConfigConflictState();
                                                 }

                                                 if (![selectedValue isEqualToString:currentMode]) {
                                                     [DYYYABTestHook applyFixedABTestData];
                                                 }
                                                 [item refreshCell];
                                               }];
              };
          } else if ([item.identifier isEqualToString:@"DYYYRemoteConfigURL"]) {
              remoteURLItemRef = item;
              NSString *savedURL = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYRemoteConfigURL"];
              item.detail = savedURL.length > 0 ? savedURL : DYYY_DEFAULT_ABTEST_URL;
              item.cellTappedBlock = ^{
                if (!item.isEnable)
                    return;
                NSString *defaultText = item.detail;
                [DYYYSettingsHelper showTextInputAlert:@"设置远程配置地址"
                                           defaultText:defaultText
                                           placeholder:@"JSON URL"
                                             onConfirm:^(NSString *text) {
                                               NSString *trimmedText = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                                               [DYYYSettingsHelper setUserDefaults:trimmedText forKey:@"DYYYRemoteConfigURL"];
                                               item.detail = trimmedText.length > 0 ? trimmedText : DYYY_DEFAULT_ABTEST_URL;
                                               [item refreshCell];
                                             }
                                              onCancel:nil];
              };
          } else if ([item.identifier isEqualToString:@"DYYYCheckUpdate"]) {
              checkUpdateItemRef = item;
              item.cellTappedBlock = ^{
                if (!item.isEnable)
                    return;
                [DYYYUtils showToast:@"正在检查更新..."];
                [DYYYABTestHook checkForRemoteConfigUpdate:YES];
              };
          } else if ([item.identifier isEqualToString:@"SaveCurrentABTestData"]) {
              saveCurrentItemRef = item;
              item.detail = @"(获取中...)";
              item.isEnable = NO;

              dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                __weak AWESettingItemModel *weakItem = item;
                __strong AWESettingItemModel *strongItem = weakItem;
                if (!strongItem) {
                    return;
                }

                NSDictionary *currentData = [DYYYABTestHook getCurrentABTestData];
                NSString *detailText = nil;
                BOOL isItemEnable = NO;

                if (!currentData) {
                    detailText = @"(获取失败)";
                } else {
                    NSError *serializationError = nil;
                    NSData *jsonDataForSize = [NSJSONSerialization dataWithJSONObject:currentData options:NSJSONWritingPrettyPrinted error:&serializationError];
                    if (!serializationError && jsonDataForSize) {
                        detailText = [DYYYUtils formattedSize:jsonDataForSize.length];
                        isItemEnable = YES;
                    } else {
                        detailText = [NSString stringWithFormat:@"(序列化失败: %@)", serializationError.localizedDescription ?: @"未知错误"];
                    }
                }

                dispatch_async(dispatch_get_main_queue(), ^{
                  saveCurrentDataReady = isItemEnable;
                  BOOL masterOn = [DYYYSettingsHelper getUserDefaults:@"DYYYABTestMasterEnabled"];
                  __strong AWESettingItemModel *strongItemAgain = weakItem;
                  if (strongItemAgain) {
                      strongItemAgain.detail = detailText;
                      strongItemAgain.isEnable = (masterOn && isItemEnable);
                      [strongItemAgain refreshCell];
                  }
                });
              });

              item.cellTappedBlock = ^{
                if (!item.isEnable)
                    return;
                NSDictionary *currentData = [DYYYABTestHook getCurrentABTestData];
                if (!currentData) {
                    [DYYYUtils showToast:@"ABTest 配置获取失败"];
                    return;
                }

                NSError *error;
                NSData *sortedJsonData = [NSJSONSerialization dataWithJSONObject:currentData options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:&error];
                if (error) {
                    [DYYYUtils showToast:@"ABTest 配置序列化失败"];
                    return;
                }

                NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
                [formatter setDateFormat:@"yyyyMMdd_HHmmss"];
                NSString *tempFile = [NSString stringWithFormat:@"ABTest_Config_%@.json", [formatter stringFromDate:[NSDate date]]];
                NSString *tempFilePath = [DYYYUtils cachePathForFilename:tempFile];

                if (![sortedJsonData writeToFile:tempFilePath atomically:YES]) {
                    [DYYYUtils showToast:@"临时文件创建失败"];
                    return;
                }

                UIDocumentPickerViewController *documentPicker = [[UIDocumentPickerViewController alloc] initWithURLs:@[ [NSURL fileURLWithPath:tempFilePath] ] inMode:UIDocumentPickerModeExportToService];
                DYYYBackupPickerDelegate *pickerDelegate = [[DYYYBackupPickerDelegate alloc] init];
                pickerDelegate.tempFilePath = tempFilePath;
                pickerDelegate.completionBlock = ^(NSURL *url) {
                  [DYYYUtils showToast:@"ABTest 配置已保存"];
                };

                static char kABTestPickerDelegateKey;
                documentPicker.delegate = pickerDelegate;
                objc_setAssociatedObject(documentPicker, &kABTestPickerDelegateKey, pickerDelegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [topView() presentViewController:documentPicker animated:YES completion:nil];
              };
          } else if ([item.identifier isEqualToString:@"SaveABTestConfigFile"]) {
              item.detail = @"(获取中...)";
              saveABTestConfigFileItemRef = item;
              refreshSaveABTestConfigFileItem();

              item.cellTappedBlock = ^{
                if (!item.isEnable)
                    return;
                NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
                NSString *jsonFilePath = [[paths.firstObject stringByAppendingPathComponent:@"DYYY"] stringByAppendingPathComponent:@"abtest_data_fixed.json"];

                NSData *jsonData = [NSData dataWithContentsOfFile:jsonFilePath];
                if (!jsonData) {
                    [DYYYUtils showToast:@"本地配置获取失败"];
                    return;
                }

                NSError *error;
                NSDictionary *originalData = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:&error];
                if (error || ![originalData isKindOfClass:[NSDictionary class]]) {
                    [DYYYUtils showToast:@"本地配置序列化失败"];
                    return;
                }

                NSData *sortedJsonData = [NSJSONSerialization dataWithJSONObject:originalData options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:&error];
                if (error || !sortedJsonData) {
                    [DYYYUtils showToast:@"排序数据序列化失败"];
                    return;
                }

                NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
                [formatter setDateFormat:@"yyyyMMdd_HHmmss"];
                NSString *tempFile = [NSString stringWithFormat:@"abtest_data_fixed_%@.json", [formatter stringFromDate:[NSDate date]]];
                NSString *tempFilePath = [DYYYUtils cachePathForFilename:tempFile];

                if (![sortedJsonData writeToFile:tempFilePath atomically:YES]) {
                    [DYYYUtils showToast:@"临时文件创建失败"];
                    return;
                }

                UIDocumentPickerViewController *documentPicker = [[UIDocumentPickerViewController alloc] initWithURLs:@[ [NSURL fileURLWithPath:tempFilePath] ] inMode:UIDocumentPickerModeExportToService];
                DYYYBackupPickerDelegate *pickerDelegate = [[DYYYBackupPickerDelegate alloc] init];
                pickerDelegate.tempFilePath = tempFilePath;
                pickerDelegate.completionBlock = ^(NSURL *url) {
                  [DYYYUtils showToast:@"本地配置已保存"];
                };

                static char kABTestConfigPickerDelegateKey;
                documentPicker.delegate = pickerDelegate;
                objc_setAssociatedObject(documentPicker, &kABTestConfigPickerDelegateKey, pickerDelegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [topView() presentViewController:documentPicker animated:YES completion:nil];
              };
          } else if ([item.identifier isEqualToString:@"LoadABTestConfigFile"]) {
              loadConfigItemRef = item;
              item.cellTappedBlock = ^{
                if (!item.isEnable)
                    return;
                BOOL isPatchMode = [DYYYABTestHook isPatchMode];
                NSString *confirmTitle = isPatchMode ? @"覆写模式" : @"替换模式";
                NSString *confirmMessage = isPatchMode ? @"\n导入后将保留原设置并覆盖同名项，\n\n点击确定后继续操作。\n" : @"\n导入后将忽略原设置并使用新数据，\n\n点击确定后继续操作。\n";
                DYYYAboutDialogView *confirmDialog = [[DYYYAboutDialogView alloc] initWithTitle:confirmTitle message:confirmMessage];
                confirmDialog.onConfirm = ^{
                  UIDocumentPickerViewController *documentPicker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[ @"public.json" ] inMode:UIDocumentPickerModeImport];
                  DYYYBackupPickerDelegate *pickerDelegate = [[DYYYBackupPickerDelegate alloc] init];
                  pickerDelegate.completionBlock = ^(NSURL *url) {
                    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                      __weak AWESettingItemModel *weakSaveItem = saveABTestConfigFileItemRef;
                      NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
                      NSString *dyyyFolderPath = [paths.firstObject stringByAppendingPathComponent:@"DYYY"];
                      NSURL *destinationURL = [NSURL fileURLWithPath:[dyyyFolderPath stringByAppendingPathComponent:@"abtest_data_fixed.json"]];

                      NSFileManager *fileManager = [NSFileManager defaultManager];
                      NSError *error = nil;
                      BOOL success = NO;

                      if (![fileManager fileExistsAtPath:dyyyFolderPath]) {
                          [fileManager createDirectoryAtPath:dyyyFolderPath withIntermediateDirectories:YES attributes:nil error:&error];
                      }

                      if (!error) {
                          NSURL *temporaryURL = [NSURL fileURLWithPath:[dyyyFolderPath stringByAppendingPathComponent:[NSUUID UUID].UUIDString]];
                          if ([fileManager copyItemAtURL:url toURL:temporaryURL error:&error]) {
                              if ([fileManager replaceItemAtURL:destinationURL withItemAtURL:temporaryURL backupItemName:nil options:0 resultingItemURL:nil error:&error]) {
                                  [DYYYABTestHook cleanLocalABTestData];
                                  [DYYYABTestHook loadLocalABTestConfig];
                                  [DYYYABTestHook applyFixedABTestData];
                                  [[NSUserDefaults standardUserDefaults] setBool:NO forKey:DYYY_REMOTE_CONFIG_FLAG_KEY];
                                  [[NSNotificationCenter defaultCenter] postNotificationName:DYYY_REMOTE_CONFIG_CHANGED_NOTIFICATION object:nil];
                                  success = YES;
                              } else {
                                  [fileManager removeItemAtURL:temporaryURL error:nil];
                              }
                          }
                      }

                      dispatch_async(dispatch_get_main_queue(), ^{
                        __strong AWESettingItemModel *strongSaveItemAgain = weakSaveItem;
                        NSString *toastMsg = success ? @"配置已导入，部分设置需重启应用后生效" : [NSString stringWithFormat:@"导入失败: %@", error.localizedDescription ?: @"未知错误"];
                        [DYYYUtils showToast:toastMsg];
                        if (success && strongSaveItemAgain) {
                            refreshSaveABTestConfigFileItem();
                            refreshConfigConflictState();
                        }
                      });
                    });
                  };

                  static char kPickerDelegateKey;
                  documentPicker.delegate = pickerDelegate;
                  objc_setAssociatedObject(documentPicker, &kPickerDelegateKey, pickerDelegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                  [topView() presentViewController:documentPicker animated:YES completion:nil];
                };
                [confirmDialog show];
              };
          } else if ([item.identifier isEqualToString:@"DeleteABTestConfigFile"]) {
              deleteConfigItemRef = item;
              item.cellTappedBlock = ^{
                if (!item.isEnable)
                    return;
                NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
                NSString *configPath = [[paths.firstObject stringByAppendingPathComponent:@"DYYY"] stringByAppendingPathComponent:@"abtest_data_fixed.json"];

                if ([[NSFileManager defaultManager] fileExistsAtPath:configPath]) {
                    NSError *error = nil;
                    BOOL success = [[NSFileManager defaultManager] removeItemAtPath:configPath error:&error];
                    [DYYYUtils showToast:success ? @"本地配置已删除成功" : [NSString stringWithFormat:@"删除失败: %@", error.localizedDescription]];

                    if (success) {
                        [DYYYABTestHook cleanLocalABTestData];
                        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:DYYY_REMOTE_CONFIG_FLAG_KEY];
                        [[NSNotificationCenter defaultCenter] postNotificationName:DYYY_REMOTE_CONFIG_CHANGED_NOTIFICATION object:nil];
                        saveLocalFileReady = NO;
                        saveABTestConfigFileItemRef.detail = @"(文件已删除)";
                        saveABTestConfigFileItemRef.isEnable = NO;
                        [saveABTestConfigFileItemRef refreshCell];
                        refreshConfigConflictState();
                    }
                } else {
                    [DYYYUtils showToast:@"本地配置不存在"];
                }
              };
          }

          [hotUpdateItems addObject:item];
      }
      refreshConfigConflictState();

      NSMutableArray *abSections = [NSMutableArray array];
      [abSections addObject:[DYYYSettingsHelper createSectionWithTitle:@"总开关" items:masterItems]];
      [abSections addObject:[DYYYSettingsHelper createSectionWithTitle:@"ABTest 配置项"
                                                           footerTitle:@"用于锁定、导出或导入抖音的 ABTest 灰度实验配置。旧版远程补丁在新版抖音上可能引发界面异常，日常使用建议保持总开关关闭；修改后部分选项需重启生效。"
                                                                 items:hotUpdateItems]];

      return abSections;
    };
    [searchableCategoryBuilders addObject:@{@"title" : @"ABTest 配置", @"builder" : buildABTestSections}];
    abTestSettingItem.cellTappedBlock = ^{
      AWESettingBaseViewController *abSubVC = [DYYYSettingsHelper createSubSettingsViewController:@"ABTest 配置" sections:buildABTestSections()];
      [rootVC.navigationController pushViewController:(UIViewController *)abSubVC animated:YES];
    };
    [mainItems addObject:abTestSettingItem];

    // 创建备份设置分类
    AWESettingSectionModel *backupSection = [[%c(AWESettingSectionModel) alloc] init];
    backupSection.sectionHeaderTitle = @"备份";
    backupSection.sectionHeaderHeight = 40;
    backupSection.type = 0;
    NSMutableArray<AWESettingItemModel *> *backupItems = [NSMutableArray array];

    AWESettingItemModel *backupItem = [[%c(AWESettingItemModel) alloc] init];
    backupItem.identifier = @"DYYYBackupSettings";
    backupItem.title = @"备份设置";
    backupItem.detail = @"";
    backupItem.type = 0;
    backupItem.svgIconImageName = @"ic_memorycard_outlined_20";
    backupItem.cellType = 26;
    backupItem.colorStyle = 0;
    backupItem.isEnable = YES;
    backupItem.cellTappedBlock = ^{
      // 获取所有以DYYY开头的NSUserDefaults键值
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
      NSDictionary *allDefaults = [defaults dictionaryRepresentation];
      NSMutableDictionary *dyyySettings = [NSMutableDictionary dictionary];

      for (NSString *key in allDefaults.allKeys) {
          if ([key hasPrefix:@"DYYY"]) {
              dyyySettings[key] = [defaults objectForKey:key];
          }
      }

      // 查找并添加图标文件
      NSString *documentsPath = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
      NSString *dyyyFolderPath = [documentsPath stringByAppendingPathComponent:@"DYYY"];

      NSArray *iconFileNames = @[ @"like_before.png", @"like_after.png", @"comment.png", @"unfavorite.png", @"favorite.png", @"share.png", @"tab_plus.png", @"qingping.gif" ];

      NSMutableDictionary *iconBase64Dict = [NSMutableDictionary dictionary];

      for (NSString *iconFileName in iconFileNames) {
          NSString *iconPath = [dyyyFolderPath stringByAppendingPathComponent:iconFileName];
          if ([[NSFileManager defaultManager] fileExistsAtPath:iconPath]) {
              // 读取图片数据并转换为Base64
              NSData *imageData = [NSData dataWithContentsOfFile:iconPath];
              if (imageData) {
                  NSString *base64String = [imageData base64EncodedStringWithOptions:0];
                  iconBase64Dict[iconFileName] = base64String;
              }
          }
      }

      // 将图标Base64数据添加到备份设置中
      if (iconBase64Dict.count > 0) {
          dyyySettings[@"DYYYIconsBase64"] = iconBase64Dict;
      }

      // 转换为JSON数据
      NSError *error;
      id jsonObject = DYYYJSONSafeObject(dyyySettings);
      NSData *sortedJsonData = [NSJSONSerialization dataWithJSONObject:jsonObject options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:&error];

      if (error) {
          [DYYYUtils showToast:@"备份失败：无法序列化设置数据"];
          return;
      }

      NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
      [formatter setDateFormat:@"yyyyMMdd_HHmmss"];
      NSString *timestamp = [formatter stringFromDate:[NSDate date]];
      NSString *backupFileName = [NSString stringWithFormat:@"DYYY_Backup_%@.json", timestamp];
      NSString *tempFilePath = [DYYYUtils cachePathForFilename:backupFileName];

      BOOL success = [sortedJsonData writeToFile:tempFilePath atomically:YES];

      if (!success) {
          [DYYYUtils showToast:@"备份失败：无法创建临时文件"];
          return;
      }

      // 创建文档选择器让用户选择保存位置
      NSURL *tempFileURL = [NSURL fileURLWithPath:tempFilePath];
      UIDocumentPickerViewController *documentPicker = [[UIDocumentPickerViewController alloc] initWithURLs:@[ tempFileURL ] inMode:UIDocumentPickerModeExportToService];

      DYYYBackupPickerDelegate *pickerDelegate = [[DYYYBackupPickerDelegate alloc] init];
      pickerDelegate.tempFilePath = tempFilePath; // 设置临时文件路径
      pickerDelegate.completionBlock = ^(NSURL *url) {
        // 备份成功
        [DYYYUtils showToast:@"备份成功"];
      };

      static char kDYYYBackupPickerDelegateKey;
      documentPicker.delegate = pickerDelegate;
      objc_setAssociatedObject(documentPicker, &kDYYYBackupPickerDelegateKey, pickerDelegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

      UIViewController *topVC = topView();
      [topVC presentViewController:documentPicker animated:YES completion:nil];
    };
    [backupItems addObject:backupItem];

    // 添加恢复设置
    AWESettingItemModel *restoreItem = [[%c(AWESettingItemModel) alloc] init];
    restoreItem.identifier = @"DYYYRestoreSettings";
    restoreItem.title = @"恢复设置";
    restoreItem.detail = @"";
    restoreItem.type = 0;
    restoreItem.svgIconImageName = @"ic_phonearrowup_outlined_20";
    restoreItem.cellType = 26;
    restoreItem.colorStyle = 0;
    restoreItem.isEnable = YES;
    restoreItem.cellTappedBlock = ^{
      UIDocumentPickerViewController *documentPicker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[ @"public.json", @"public.text" ] inMode:UIDocumentPickerModeImport];
      documentPicker.allowsMultipleSelection = NO;

      // 设置委托
      DYYYBackupPickerDelegate *pickerDelegate = [[DYYYBackupPickerDelegate alloc] init];
      pickerDelegate.completionBlock = ^(NSURL *url) {
        if (!url) {
            dispatch_async(dispatch_get_main_queue(), ^{
              [DYYYUtils showToast:@"未选择备份文件"];
            });
            return;
        }

        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
          NSData *jsonData = [NSData dataWithContentsOfURL:url];

          if (!jsonData) {
              dispatch_async(dispatch_get_main_queue(), ^{
                [DYYYUtils showToast:@"无法读取备份文件"];
              });
              return;
          }

          NSError *jsonError;
          NSDictionary *dyyySettings = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:&jsonError];

          if (jsonError || ![dyyySettings isKindOfClass:[NSDictionary class]]) {
              dispatch_async(dispatch_get_main_queue(), ^{
                [DYYYUtils showToast:@"备份文件格式错误"];
              });
              return;
          }

          NSDictionary *iconBase64Dict = dyyySettings[@"DYYYIconsBase64"];
          if (iconBase64Dict && [iconBase64Dict isKindOfClass:[NSDictionary class]]) {
              NSString *documentsPath = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
              NSString *dyyyFolderPath = [documentsPath stringByAppendingPathComponent:@"DYYY"];
              NSFileManager *fileManager = [NSFileManager defaultManager];

              if (![fileManager fileExistsAtPath:dyyyFolderPath]) {
                  [fileManager createDirectoryAtPath:dyyyFolderPath withIntermediateDirectories:YES attributes:nil error:nil];
              }

              for (NSString *iconFileName in iconBase64Dict) {
                  NSString *base64String = iconBase64Dict[iconFileName];
                  if (![base64String isKindOfClass:[NSString class]]) {
                      continue;
                  }
                  NSData *imageData = [[NSData alloc] initWithBase64EncodedString:base64String options:0];
                  if (imageData) {
                      NSString *iconPath = [dyyyFolderPath stringByAppendingPathComponent:iconFileName];
                      [imageData writeToFile:iconPath atomically:YES];
                  }
              }

              NSMutableDictionary *cleanSettings = [dyyySettings mutableCopy];
              [cleanSettings removeObjectForKey:@"DYYYIconsBase64"];
              dyyySettings = cleanSettings;
          }

          NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
          BOOL wasAgreed = [defaults boolForKey:@"DYYYUserAgreementAccepted"];
          for (NSString *key in dyyySettings) {
              [defaults setObject:dyyySettings[key] forKey:key];
          }
          if (wasAgreed) {
              [defaults setBool:YES forKey:@"DYYYUserAgreementAccepted"];
          }
          [defaults synchronize];

          dispatch_async(dispatch_get_main_queue(), ^{
            [DYYYUtils showToast:@"设置已恢复，请重启应用以应用所有更改"];
            [restoreItem refreshCell];
          });
        });
      };

      static char kDYYYRestorePickerDelegateKey;
      documentPicker.delegate = pickerDelegate;
      objc_setAssociatedObject(documentPicker, &kDYYYRestorePickerDelegateKey, pickerDelegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

      UIViewController *topVC = topView();
      [topVC presentViewController:documentPicker animated:YES completion:nil];
    };
    [backupItems addObject:restoreItem];
    backupSection.itemArray = backupItems;

    // 创建清理section
    AWESettingSectionModel *cleanupSection = [[%c(AWESettingSectionModel) alloc] init];
    cleanupSection.sectionHeaderTitle = @"清理";
    cleanupSection.sectionHeaderHeight = 40;
    cleanupSection.type = 0;
    NSMutableArray<AWESettingItemModel *> *cleanupItems = [NSMutableArray array];
    AWESettingItemModel *cleanSettingsItem = [[%c(AWESettingItemModel) alloc] init];
    cleanSettingsItem.identifier = @"DYYYCleanSettings";
    cleanSettingsItem.title = @"清除设置";
    cleanSettingsItem.detail = @"";
    cleanSettingsItem.type = 0;
    cleanSettingsItem.svgIconImageName = @"ic_trash_outlined_20";
    cleanSettingsItem.cellType = 26;
    cleanSettingsItem.colorStyle = 0;
    cleanSettingsItem.isEnable = YES;
    cleanSettingsItem.cellTappedBlock = ^{
      [DYYYBottomAlertView showAlertWithTitle:@"清除设置"
          message:@"请选择要清除的设置类型"
          avatarURL:nil
          cancelButtonText:@"清除抖音设置"
          confirmButtonText:@"清除插件设置"
          cancelAction:^{
            // 清除抖音设置的确认对话框
            [DYYYBottomAlertView showAlertWithTitle:@"清除抖音设置"
                                            message:@"确定要清除抖音所有设置吗？\n这将无法恢复，应用会自动退出！"
                                          avatarURL:nil
                                   cancelButtonText:@"取消"
                                  confirmButtonText:@"确定"
                                       cancelAction:nil
                                        closeAction:nil
                                      confirmAction:^{
                                        NSArray *paths = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES);
                                        if (paths.count > 0) {
                                            BOOL wasAgreed = [[NSUserDefaults standardUserDefaults] boolForKey:@"DYYYUserAgreementAccepted"];
                                            NSString *preferencesPath = [paths.firstObject stringByAppendingPathComponent:@"Preferences"];
                                            NSString *bundleIdentifier = [[NSBundle mainBundle] bundleIdentifier];
                                            NSString *plistPath = [preferencesPath stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.plist", bundleIdentifier]];

                                            NSError *error = nil;
                                            [[NSFileManager defaultManager] removeItemAtPath:plistPath error:&error];

                                            if (!error) {
                                                // 保留用户已同意协议状态，避免重启后重新弹出承诺框
                                                if (wasAgreed) {
                                                    NSDictionary *preserved = @{@"DYYYUserAgreementAccepted" : @YES};
                                                    [preserved writeToFile:plistPath atomically:YES];
                                                    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"DYYYUserAgreementAccepted"];
                                                    [[NSUserDefaults standardUserDefaults] synchronize];
                                                }
                                                [DYYYUtils showToast:@"抖音设置已清除，应用即将退出"];

                                                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                                  exit(0);
                                                });
                                            } else {
                                                [DYYYUtils showToast:[NSString stringWithFormat:@"清除失败: %@", error.localizedDescription]];
                                            }
                                        }
                                      }];
          }
          closeAction:^{
          }
          confirmAction:^{
            // 清除插件设置的确认对话框
            [DYYYBottomAlertView showAlertWithTitle:@"清除插件设置"
                                            message:@"确定要清除所有插件设置吗？\n这将无法恢复！（已同意的用户协议将自动保留，无需重新承诺）"
                                          avatarURL:nil
                                   cancelButtonText:@"取消"
                                  confirmButtonText:@"确定"
                                       cancelAction:nil
                                        closeAction:nil
                                      confirmAction:^{
                                        // 获取所有以DYYY开头的NSUserDefaults键值并清除，保留用户协议同意状态
                                        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
                                        NSDictionary *allDefaults = [defaults dictionaryRepresentation];

                                        for (NSString *key in allDefaults.allKeys) {
                                            if ([key hasPrefix:@"DYYY"] && ![key isEqualToString:@"DYYYUserAgreementAccepted"]) {
                                                [defaults removeObjectForKey:key];
                                            }
                                        }
                                        [defaults synchronize];
                                        [DYYYUtils showToast:@"插件设置已清除（已保留用户协议），请重启应用"];
                                      }];
          }];
    };
    [cleanupItems addObject:cleanSettingsItem];

    NSArray<NSString *> *customDirs = @[ @"Application Support/gurd_cache", @"Caches", @"BDByteCast", @"kitelog" ];
    NSMutableSet<NSString *> *uniquePaths = [NSMutableSet set];
    [uniquePaths addObject:NSTemporaryDirectory()];
    [uniquePaths addObject:NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject];
    NSString *libraryDir = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject;
    for (NSString *sub in customDirs) {
        NSString *fullPath = [libraryDir stringByAppendingPathComponent:sub];
        if ([[NSFileManager defaultManager] fileExistsAtPath:fullPath]) {
            [uniquePaths addObject:fullPath];
        }
    }
    NSArray<NSString *> *allPaths = [uniquePaths allObjects];

    AWESettingItemModel *cleanCacheItem = [[%c(AWESettingItemModel) alloc] init];
    __weak AWESettingItemModel *weakCleanCacheItem = cleanCacheItem;
    cleanCacheItem.identifier = @"DYYYCleanCache";
    cleanCacheItem.title = @"清理缓存";
    cleanCacheItem.type = 0;
    cleanCacheItem.svgIconImageName = @"ic_broom_outlined";
    cleanCacheItem.cellType = 26;
    cleanCacheItem.colorStyle = 0;
    cleanCacheItem.isEnable = NO;
    cleanCacheItem.detail = @"计算中...";
    __block unsigned long long initialSize = 0;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      for (NSString *basePath in allPaths) {
          initialSize += [DYYYUtils directorySizeAtPath:basePath];
      }
      dispatch_async(dispatch_get_main_queue(), ^{
        __strong AWESettingItemModel *strongCleanCacheItem = weakCleanCacheItem;
        if (strongCleanCacheItem) {
            strongCleanCacheItem.detail = [DYYYUtils formattedSize:initialSize];
            strongCleanCacheItem.isEnable = YES;
            [strongCleanCacheItem refreshCell];
        }
      });
    });
    cleanCacheItem.cellTappedBlock = ^{
      __strong AWESettingItemModel *strongCleanCacheItem = weakCleanCacheItem;
      if (!strongCleanCacheItem || !strongCleanCacheItem.isEnable) {
          return;
      }
      // Disable the button to prevent multiple triggers
      strongCleanCacheItem.isEnable = NO;
      strongCleanCacheItem.detail = @"清理中...";
      [strongCleanCacheItem refreshCell];

      dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        for (NSString *basePath in allPaths) {
            [DYYYUtils removeAllContentsAtPath:basePath];
        }

        // 修复搜索界面的猜你想搜和猜你想看
        NSFileManager *fileManager = [NSFileManager defaultManager];
        NSString *activeMetadataFilePath = [libraryDir stringByAppendingPathComponent:@"Application Support/gurd_cache/.active_metadata"];
        if ([fileManager fileExistsAtPath:activeMetadataFilePath]) {
            [fileManager removeItemAtPath:activeMetadataFilePath error:nil];
        }

        unsigned long long afterSize = 0;
        for (NSString *basePath in allPaths) {
            afterSize += [DYYYUtils directorySizeAtPath:basePath];
        }

        unsigned long long clearedSize = (initialSize > afterSize) ? (initialSize - afterSize) : 0;

        dispatch_async(dispatch_get_main_queue(), ^{
          [DYYYUtils showToast:[NSString stringWithFormat:@"已清理 %@ 缓存", [DYYYUtils formattedSize:clearedSize]]];

          strongCleanCacheItem.detail = [DYYYUtils formattedSize:afterSize];
          // Re-enable the button after cleaning is done
          strongCleanCacheItem.isEnable = YES;
          [strongCleanCacheItem refreshCell];
        });
      });
    };
    [cleanupItems addObject:cleanCacheItem];

    cleanupSection.itemArray = cleanupItems;

    // 创建关于分类
    AWESettingSectionModel *aboutSection = [[%c(AWESettingSectionModel) alloc] init];
    aboutSection.sectionHeaderTitle = @"关于";
    aboutSection.sectionHeaderHeight = 40;
    aboutSection.type = 0;
    NSMutableArray<AWESettingItemModel *> *aboutItems = [NSMutableArray array];

    // 添加关于
    AWESettingItemModel *aboutItem = [[%c(AWESettingItemModel) alloc] init];
    aboutItem.identifier = @"DYYYAbout";
    aboutItem.title = @"关于插件";
    aboutItem.detail = DYYY_VERSION;
    aboutItem.type = 0;
    aboutItem.iconImageName = @"awe-settings-icon-about";
    aboutItem.cellType = 26;
    aboutItem.colorStyle = 0;
    aboutItem.isEnable = YES;
    aboutItem.cellTappedBlock = ^{
      [DYYYSettingsHelper showAboutDialog:@"关于 " DYYY_NAME
                                  message:@"版本: " DYYY_VERSION @"\n\n"
                                          @"感谢使用 " DYYY_NAME @"\n\n"
                                          @"感谢huami开源\n\n"
                                          @"@维他入我心 基于DYYY二次开发\n\n"
                                          @"感谢huami group中群友的支持赞助\n\n"
                                          @"适配发布频道 @Zanedev_1\n\n"
                                          @"Telegram @huamidev\n\n"
                                          @"Telegram @vita_app\n\n"
                                          @"开源地址 huami1314/DYYY\n\n"
                                          @"仓库地址 Wtrwx/DYYY\n\n"
                                onConfirm:nil];
    };
    [aboutItems addObject:aboutItem];

    AWESettingItemModel *licenseItem = [[%c(AWESettingItemModel) alloc] init];
    licenseItem.identifier = @"DYYYLicense";
    licenseItem.title = @"开源协议";
    licenseItem.detail = @"MIT License";
    licenseItem.type = 0;
    licenseItem.iconImageName = @"awe-settings-icon-opensource-notice";
    licenseItem.cellType = 26;
    licenseItem.colorStyle = 0;
    licenseItem.isEnable = YES;
    licenseItem.cellTappedBlock = ^{
      [DYYYSettingsHelper showAboutDialog:@"MIT License"
                                  message:@"Copyright (c) 2024 huami.\n\n"
                                          @"Permission is hereby granted, free of charge, to any person obtaining a copy "
                                          @"of this software and associated documentation files (the \"Software\"), to deal "
                                          @"in the Software without restriction, including without limitation the rights "
                                          @"to use, copy, modify, merge, publish, distribute, sublicense, and/or sell "
                                          @"copies of the Software, and to permit persons to whom the Software is "
                                          @"furnished to do so, subject to the following conditions:\n\n"
                                          @"The above copyright notice and this permission notice shall be included in all "
                                          @"copies or substantial portions of the Software.\n\n"
                                          @"THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR "
                                          @"IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, "
                                          @"FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE "
                                          @"AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER "
                                          @"LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, "
                                          @"OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE "
                                          @"SOFTWARE."
                                onConfirm:nil];
    };
    [aboutItems addObject:licenseItem];
    mainSection.itemArray = mainItems;
    aboutSection.itemArray = aboutItems;

    NSArray<AWESettingSectionModel *> *defaultSections = @[ mainSection, cleanupSection, backupSection, aboutSection ];
    viewModel.sectionDataArray = defaultSections;
    objc_setAssociatedObject(settingsVC, &kViewModelKey, viewModel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    // 绑定顶部模糊搜索控制器（支持关键词、备注说明、拼音、拼音首字母及跳字/乱序模糊搜索）
    DYYYSettingsSearchController *searchController = [[DYYYSettingsSearchController alloc] init];
    searchController.settingsVC = settingsVC;
    searchController.viewModel = viewModel;
    searchController.defaultSections = defaultSections;
    searchController.categoryBuilders = searchableCategoryBuilders;
    searchController.extraRootSections = @[ cleanupSection, backupSection, aboutSection ];
    objc_setAssociatedObject(settingsVC, &kDYYYSearchControllerKey, searchController, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    [rootVC.navigationController pushViewController:(UIViewController *)settingsVC animated:YES];
    dispatch_async(dispatch_get_main_queue(), ^{
      [searchController attachToSettingsVCIfNeeded];
    });
}

%hook AWESettingsViewModel
- (NSArray *)sectionDataArray {
    NSArray *originalSections = %orig;
    BOOL sectionExists = NO;
    BOOL isMainSettingsPage = NO;

    // 遍历检查是否已存在DYYY部分
    for (AWESettingSectionModel *section in originalSections) {
        if ([section.sectionHeaderTitle isEqualToString:DYYY_NAME]) {
            sectionExists = YES;
        }
        if ([section.sectionHeaderTitle isEqualToString:@"账号"]) {
            isMainSettingsPage = YES;
        }
    }

    if (isMainSettingsPage && !sectionExists) {
        AWESettingItemModel *dyyyItem = [[%c(AWESettingItemModel) alloc] init];
        dyyyItem.identifier = DYYY_NAME;
        dyyyItem.title = DYYY_NAME;
        dyyyItem.detail = DYYY_VERSION;
        dyyyItem.type = 0;
        dyyyItem.svgIconImageName = @"ic_sapling_outlined";
        dyyyItem.cellType = 26;
        dyyyItem.colorStyle = 2;
        dyyyItem.isEnable = YES;
        dyyyItem.cellTappedBlock = ^{
          UIViewController *rootVC = self.controllerDelegate;
          BOOL hasAgreed = [DYYYSettingsHelper getUserDefaults:@"DYYYUserAgreementAccepted"];
          showDYYYSettingsVC(rootVC, hasAgreed);
        };

        AWESettingSectionModel *newSection = [[%c(AWESettingSectionModel) alloc] init];
        newSection.itemArray = @[ dyyyItem ];
        newSection.type = 0;
        newSection.sectionHeaderHeight = 40;
        newSection.sectionHeaderTitle = DYYY_NAME;

        NSMutableArray *newSections = [NSMutableArray arrayWithArray:originalSections];
        [newSections insertObject:newSection atIndex:0];
        return newSections;
    }
    return originalSections;
}
%end
