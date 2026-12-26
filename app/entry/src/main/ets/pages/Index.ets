import { common } from '@kit.AbilityKit';
import { CustomTheme } from '@kit.ArkUI';
import {
  BlurStrategy,
  hdsMaterial,
  HdsNavigation,
  HdsNavigationMenuItemOptions,
  HdsNavigationTitleMode,
  HdsTabs,
  HdsTabsController,
  ScrollEffectType
} from '@kit.UIDesignKit';
import { AppAccentColor, DocItem, ReaderNavParam, RepoConfig, ResolvedLanguage, WebDavConfig } from '../models/Models';
import { AppLockService } from '../services/AppLockService';
import { resolveDocFormat } from '../services/FileFormatUtil';
import { GitHubSyncService } from '../services/GitHubSyncService';
import { L, Lf } from '../services/I18n';
import { ImportService } from '../services/ImportService';
import { StorageService } from '../services/StorageService';
import { WebDavSyncService } from '../services/WebDavSyncService';
import { BookshelfTab } from '../views/BookshelfTab';
import { GitHubTab } from '../views/GitHubTab';
import { PdfReaderPage } from '../views/PdfReaderPage';
import { ReaderPage } from '../views/ReaderPage';
import { RepoDetailPage } from '../views/RepoDetailPage';
import { RepoFormSheet } from '../views/RepoFormSheet';
import { SettingsTab } from '../views/SettingsTab';
import { buildCustomTheme, showToastMsg } from '../views/ThemeHelper';
import { WebDavFormSheet } from '../views/WebDavFormSheet';

@Entry
@Component
struct Index {
  private navPathStack: NavPathStack = new NavPathStack();
  private tabsController: HdsTabsController = new HdsTabsController();
  private bookshelfScroller: Scroller = new Scroller();
  private githubScroller: Scroller = new Scroller();
  private settingsScroller: Scroller = new Scroller();

  @StorageProp('dataRevision') @Watch('syncBadges') dataRevision: number = 0;
  @StorageProp('bottomAvoidVp') bottomAvoidVp: number = 28;
  @StorageProp('isLandscape') isLandscape: boolean = false;
  @StorageProp('widthBp') widthBp: string = 'sm';
  @StorageProp('pendingOpenDocSeq') @Watch('consumePendingOpenDoc') pendingOpenDocSeq: number = 0;
  @StorageProp('pendingToastSeq') @Watch('consumePendingToast') pendingToastSeq: number = 0;
  @StorageProp('openAddRepoSeq') @Watch('onExternalAddRepoTrigger') openAddRepoSeq: number = 0;
  @StorageProp('isAppLocked') @Watch('onLockChanged') isAppLocked: boolean = false;
  @StorageProp('appLang') appLang: ResolvedLanguage = 'zh-Hans';
  @StorageProp('appAccentId') @Watch('onAccentChanged') appAccentId: AppAccentColor = 'blue';
  @StorageProp('appAccent') appAccent: string = '#0A59F7';
  @StorageProp('appAccentText') appAccentText: string = '#0A59F7';
  private lastHandledAddRepoSeq: number = 0;

  @State currentTab: number = 0;
  @State unreadRepoCount: number = 0;
  @State showAddRepoSheet: boolean = false;
  @State showAddWebDavSheet: boolean = false;
  @State prefillRepoUrl: string = '';
  @State unlocking: boolean = false;
  @State appCustomTheme: CustomTheme = buildCustomTheme('blue');

  aboutToAppear(): void {
    this.appCustomTheme = buildCustomTheme(this.appAccentId);
    this.lastHandledAddRepoSeq = this.openAddRepoSeq;
    this.syncBadges();
    this.tabsController.bindScroller(0, this.bookshelfScroller);
    this.tabsController.bindScroller(1, this.githubScroller);
    this.tabsController.bindScroller(2, this.settingsScroller);
    setTimeout(() => {
      this.consumePendingOpenDoc();
      this.consumePendingToast();
    }, 80);
    if (this.isAppLocked) {
      setTimeout(() => {
        this.triggerUnlock();
      }, 180);
    }
  }

  onAccentChanged(): void {
    this.appCustomTheme = buildCustomTheme(this.appAccentId);
  }

  onLockChanged(): void {
    if (this.isAppLocked) {
      this.triggerUnlock();
    }
  }

  private switchTab(index: number): void {
    this.currentTab = index;
    this.tabsController.changeIndex(index);
  }

  onExternalAddRepoTrigger(): void {
    if (this.openAddRepoSeq > this.lastHandledAddRepoSeq) {
      this.lastHandledAddRepoSeq = this.openAddRepoSeq;
      const url: string = AppStorage.get<string>('pendingPrefillRepoUrl') ?? '';
      AppStorage.setOrCreate('pendingPrefillRepoUrl', '');
      this.prefillRepoUrl = url;
      this.switchTab(1);
      this.showAddWebDavSheet = false;
      this.showAddRepoSheet = true;
    }
  }

  private async triggerUnlock(): Promise<void> {
    if (!this.isAppLocked || this.unlocking) {
      return;
    }
    this.unlocking = true;
    AppStorage.setOrCreate('isAppLockPrompting', true);
    try {
      const ok: boolean = await AppLockService.authenticate(L('解锁 MD云阅读', this.appLang));
      if (ok) {
        AppStorage.setOrCreate('isAppLocked', false);
        setTimeout(() => {
          this.consumePendingOpenDoc();
        }, 50);
        GitHubSyncService.autoSyncDueRepos().catch(() => {
          // ignore auto-sync failure
        });
        WebDavSyncService.autoSyncDueWebDavs().catch(() => {
          // ignore auto-sync failure
        });
      }
    } finally {
      AppStorage.setOrCreate('isAppLockPrompting', false);
      this.unlocking = false;
    }
  }

  consumePendingToast(): void {
    const msg: string = AppStorage.get<string>('pendingContinuationMsg') ?? '';
    if (msg.length > 0) {
      AppStorage.setOrCreate('pendingContinuationMsg', '');
      showToastMsg(this.getUIContext(), msg);
    }
  }

  consumePendingOpenDoc(): void {
    if (this.isAppLocked) {
      return;
    }
    const docId: string = AppStorage.get<string>('pendingOpenDocId') ?? '';
    if (docId.length > 0) {
      AppStorage.setOrCreate('pendingOpenDocId', '');
      const doc: DocItem | undefined = StorageService.getInstance().getDocById(docId);
      const param: ReaderNavParam = { docId: docId };
      const targetPage: string = (doc && resolveDocFormat(doc) === 'pdf') ? 'PdfReaderPage' : 'ReaderPage';
      this.navPathStack.pushPathByName(targetPage, param);
    }
  }

  aboutToDisappear(): void {
    this.tabsController.unbindScroller(this.bookshelfScroller);
    this.tabsController.unbindScroller(this.githubScroller);
    this.tabsController.unbindScroller(this.settingsScroller);
  }

  syncBadges(): void {
    const storage: StorageService = StorageService.getInstance();
    const repos: Array<RepoConfig> = storage.getRepos();
    const davs: Array<WebDavConfig> = storage.getWebDavConfigs();
    let count: number = 0;
    for (let i = 0; i < repos.length; i++) {
      if (repos[i].hasUnreadUpdate) {
        count += 1;
      }
    }
    for (let i = 0; i < davs.length; i++) {
      if (davs[i].hasUnreadUpdate) {
        count += 1;
      }
    }
    this.unreadRepoCount = count;
  }

  private getTabTitle(): string {
    if (this.currentTab === 0) {
      return L('书架', this.appLang);
    }
    if (this.currentTab === 1) {
      return L('云端同步', this.appLang);
    }
    return L('设置', this.appLang);
  }

  private getActiveScrollers(): Array<Scroller> {
    if (this.currentTab === 0) {
      return [this.bookshelfScroller];
    }
    if (this.currentTab === 1) {
      return [this.githubScroller];
    }
    return [this.settingsScroller];
  }

  private async triggerImportFromMenu(): Promise<void> {
    try {
      const uiCtx = this.getUIContext();
      const res = await uiCtx.getPromptAction().showActionMenu({
        title: L('导入或剪藏文档', this.appLang),
        buttons: [
          { text: L('导入文档 (.md/.svg/.pdf/.txt/.csv/.html/代码)', this.appLang), color: this.appAccentText },
          { text: L('导入 .zip 整包（含多格式与配图）', this.appLang), color: this.appAccentText },
          { text: L('网页 URL 剪藏为离线 .md', this.appLang), color: this.appAccentText }
        ]
      });
      if (res.index === 2) {
        this.switchTab(0);
        const prevSeq: number = AppStorage.get<number>('openWebClipSeq') ?? 0;
        AppStorage.setOrCreate('openWebClipSeq', prevSeq + 1);
        return;
      }
      const hostCtx: common.UIAbilityContext = uiCtx.getHostContext() as common.UIAbilityContext;
      if (res.index === 0) {
        const added: Array<DocItem> = await ImportService.importSupportedFiles(hostCtx);
        const failedCount: number = ImportService.lastImportFailedCount;
        if (added.length > 0 && failedCount > 0) {
          showToastMsg(uiCtx, Lf('已导入 {0} 份文档（{1} 份失败）', [String(added.length), String(failedCount)], this.appLang));
        } else if (added.length > 0) {
          showToastMsg(uiCtx, Lf('已导入 {0} 份文档', [String(added.length)], this.appLang));
        } else if (failedCount > 0) {
          showToastMsg(uiCtx, L('文件导入失败，请检查文件权限或格式', this.appLang));
        }
      } else if (res.index === 1) {
        const added: Array<DocItem> = await ImportService.importZipPackage(hostCtx);
        if (added.length > 0) {
          showToastMsg(uiCtx, Lf('已解压导入 {0} 份文档', [String(added.length)], this.appLang));
        } else {
          showToastMsg(uiCtx, L('ZIP 包中未发现支持的文档', this.appLang));
        }
      }
    } catch {
      // cancelled action menu
    }
  }

  private getTabMenuItems(): Array<HdsNavigationMenuItemOptions> {
    if (this.currentTab === 0) {
      return [
        {
          content: {
            icon: $r('sys.symbol.square_and_pencil'),
            label: L('新建 .md', this.appLang),
            action: () => {
              this.switchTab(0);
              const prevSeq: number = AppStorage.get<number>('openNewDocSeq') ?? 0;
              AppStorage.setOrCreate('openNewDocSeq', prevSeq + 1);
            }
          }
        },
        {
          content: {
            icon: $r('sys.symbol.plus'),
            label: L('导入文档', this.appLang),
            action: () => {
              this.triggerImportFromMenu();
            }
          }
        }
      ];
    }
    if (this.currentTab === 1) {
      return [
        {
          content: {
            icon: $r('sys.symbol.arrow_clockwise'),
            label: L('全部同步', this.appLang),
            action: async () => {
              showToastMsg(this.getUIContext(), L('开始同步所有云端源...', this.appLang));
              const gitMsg: string = await GitHubSyncService.syncAllManual();
              const davMsg: string = await WebDavSyncService.syncAllManual();
              const msg: string = [gitMsg, davMsg].filter((s: string) => s.length > 0).join('；');
              showToastMsg(this.getUIContext(), msg || L('同步完成', this.appLang));
            }
          }
        },
        {
          content: {
            icon: $r('sys.symbol.plus'),
            label: L('添加云端源', this.appLang),
            action: async () => {
              try {
                const uiCtx = this.getUIContext();
                const res = await uiCtx.getPromptAction().showActionMenu({
                  title: L('添加云端同步源', this.appLang),
                  buttons: [
                    { text: L('Git 仓库 (GitHub/Gitee/GitLab/Gitea)', this.appLang), color: this.appAccentText },
                    { text: L('WebDAV 网盘 (坚果云/Alist/NAS)', this.appLang), color: this.appAccentText }
                  ]
                });
                if (res.index === 0) {
                  this.showAddWebDavSheet = false;
                  this.showAddRepoSheet = true;
                } else if (res.index === 1) {
                  this.showAddRepoSheet = false;
                  this.showAddWebDavSheet = true;
                }
              } catch {
                // cancelled
              }
            }
          }
        }
      ];
    }
    return [];
  }

  @Builder
  private pageMap(name: string) {
    if (name === 'ReaderPage') {
      ReaderPage({ navPathStack: this.navPathStack })
    } else if (name === 'PdfReaderPage') {
      PdfReaderPage({ navPathStack: this.navPathStack })
    } else if (name === 'RepoDetailPage') {
      RepoDetailPage({ navPathStack: this.navPathStack })
    }
  }

  @Builder
  private tabItemBuilder(index: number, titleKey: string, iconRes: Resource, activeIconRes: Resource, hasUnreadBadge: boolean) {
    Column({ space: 3 }) {
      if (hasUnreadBadge && this.unreadRepoCount > 0) {
        Badge({ count: this.unreadRepoCount, style: { badgeSize: 16, badgeColor: $r('sys.color.warning') } }) {
          SymbolGlyph(this.currentTab === index ? activeIconRes : iconRes)
            .fontSize(22)
            .fontColor([this.currentTab === index ? this.appAccentText : $r('sys.color.icon_secondary')])
        }
      } else {
        SymbolGlyph(this.currentTab === index ? activeIconRes : iconRes)
          .fontSize(22)
          .fontColor([this.currentTab === index ? this.appAccentText : $r('sys.color.icon_secondary')])
      }
      Text(L(titleKey, this.appLang))
        .fontSize(10)
        .maxFontScale(1.3)
        .fontWeight(this.currentTab === index ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.currentTab === index ? this.appAccentText : $r('sys.color.font_secondary'))
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private addRepoSheetBuilder() {
    RepoFormSheet({
      initialRepoUrl: this.prefillRepoUrl,
      onSaved: (saved: RepoConfig, isNew: boolean) => {
        this.showAddRepoSheet = false;
        this.prefillRepoUrl = '';
        showToastMsg(this.getUIContext(), L(isNew ? '已添加仓库，正在后台拉取...' : '仓库已更新', this.appLang));
        GitHubSyncService.syncRepo(saved, true).then((res) => {
          showToastMsg(this.getUIContext(), res.message);
        });
      },
      onCancel: () => {
        this.showAddRepoSheet = false;
        this.prefillRepoUrl = '';
      }
    })
  }

  @Builder
  private addWebDavSheetBuilder() {
    WebDavFormSheet({
      onSaved: (saved: WebDavConfig, isNew: boolean) => {
        this.showAddWebDavSheet = false;
        showToastMsg(this.getUIContext(), L(isNew ? '已添加 WebDAV，开始同步...' : 'WebDAV 已更新', this.appLang));
        WebDavSyncService.syncWebDav(saved, true).then((res) => {
          showToastMsg(this.getUIContext(), res.message);
        });
      },
      onCancel: () => {
        this.showAddWebDavSheet = false;
      }
    })
  }

  build() {
    WithTheme({ theme: this.appCustomTheme }) {
    Stack() {
    HdsNavigation(this.navPathStack) {
      Stack() {
      HdsTabs({ barPosition: this.widthBp === 'lg' ? BarPosition.Start : BarPosition.End, controller: this.tabsController }) {
        TabContent() {
          BookshelfTab({ navPathStack: this.navPathStack, scroller: this.bookshelfScroller })
        }
        .tabBar(this.tabItemBuilder(0, '书架', $r('sys.symbol.book_pages'), $r('sys.symbol.book_pages_fill'), false))

        TabContent() {
          GitHubTab({ navPathStack: this.navPathStack, scroller: this.githubScroller })
        }
        .tabBar(this.tabItemBuilder(1, '云同步', $r('sys.symbol.cloud'), $r('sys.symbol.cloud_fill'), true))

        TabContent() {
          SettingsTab({ scroller: this.settingsScroller })
        }
        .tabBar(this.tabItemBuilder(2, '设置', $r('sys.symbol.gearshape'), $r('sys.symbol.gearshape_fill'), false))
      }
      .vertical(this.widthBp === 'lg')
      .barWidth(this.widthBp === 'lg' ? 76 : '100%')
      .barOverlap(this.widthBp !== 'lg')
      .barBackgroundBlurStyle(BlurStyle.COMPONENT_THICK)
      .barFloatingStyle(this.widthBp === 'lg' ? undefined : {
        barWidth: {
          smallWidth: '82%',
          mediumWidth: 320,
          largeWidth: 360
        },
        barBottomMargin: this.isLandscape ? Math.max(8, this.bottomAvoidVp + 4) : Math.max(12, this.bottomAvoidVp + 6),
        systemMaterialEffect: {
          materialType: hdsMaterial.MaterialType.IMMERSIVE,
          materialLevel: hdsMaterial.MaterialLevel.EXQUISITE
        }
      })
      .onChange((index: number) => {
        this.currentTab = index;
      })
      .width('100%')
      .height('100%')
      .bindSheet($$this.showAddRepoSheet, this.addRepoSheetBuilder(), {
        height: SheetSize.LARGE,
        dragBar: true,
        showClose: false,
        backgroundColor: $r('sys.color.background_secondary'),
        onDisappear: () => {
          this.showAddRepoSheet = false;
          this.prefillRepoUrl = '';
        }
      })
      }
      .width('100%')
      .height('100%')
      .bindSheet($$this.showAddWebDavSheet, this.addWebDavSheetBuilder(), {
        height: SheetSize.LARGE,
        dragBar: true,
        showClose: false,
        backgroundColor: $r('sys.color.background_secondary'),
        onDisappear: () => {
          this.showAddWebDavSheet = false;
        }
      })
    }
    .mode(this.widthBp === 'lg' ? NavigationMode.Auto : NavigationMode.Stack)
    .navBarWidth(this.widthBp === 'lg' ? 380 : '100%')
    .titleMode(HdsNavigationTitleMode.MINI)
    .hideBackButton(true)
    .navDestination(this.pageMap)
    .bindToScrollable(this.getActiveScrollers())
    .titleBar({
      avoidLayoutSafeArea: true,
      style: {
        blurStrategy: BlurStrategy.ENABLE,
        scrollEffectOpts: {
          enableScrollEffect: true,
          scrollEffectType: ScrollEffectType.GRADIENT_BLUR
        },
        originalStyle: {
          contentStyle: {
            titleStyle: {
              mainTitleColor: $r('sys.color.font_primary')
            },
            menuStyle: {
              iconColor: $r('sys.color.icon_primary')
            }
          }
        },
        scrollEffectStyle: {
          contentStyle: {
            titleStyle: {
              mainTitleColor: $r('sys.color.font_primary')
            },
            menuStyle: {
              iconColor: $r('sys.color.icon_primary')
            }
          }
        }
      },
      content: {
        title: {
          mainTitle: this.getTabTitle()
        },
        menu: {
          value: this.getTabMenuItems()
        }
      }
    })
    .width('100%')
    .height('100%')

    if (this.isAppLocked) {
      Column({ space: 18 }) {
        SymbolGlyph($r('sys.symbol.lock_fill'))
          .fontSize(48)
          .fontColor([this.appAccent])
        Text(L('MD云阅读已锁定', this.appLang))
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
        Text(L('请验证指纹、人脸或锁屏密码继续阅读', this.appLang))
          .fontSize(13)
          .fontColor($r('sys.color.font_secondary'))
        Button(this.unlocking ? L('正在验证...', this.appLang) : L('点击验证解锁', this.appLang))
          .height(42)
          .padding({ left: 28, right: 28 })
          .backgroundColor(this.appAccent)
          .fontColor($r('sys.color.font_on_primary'))
          .enabled(!this.unlocking)
          .onClick(() => {
            this.triggerUnlock();
          })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .backgroundColor($r('sys.color.background_secondary'))
      .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK)
    }
    }
    .width('100%')
    .height('100%')
    .direction(this.appLang === 'ar' ? Direction.Rtl : Direction.Ltr)
    }
  }
}
