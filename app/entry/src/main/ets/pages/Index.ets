import { common } from '@kit.AbilityKit';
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
import { DocItem, ReaderNavParam, RepoConfig } from '../models/Models';
import { resolveDocFormat } from '../services/FileFormatUtil';
import { GitHubSyncService } from '../services/GitHubSyncService';
import { ImportService } from '../services/ImportService';
import { StorageService } from '../services/StorageService';
import { BookshelfTab } from '../views/BookshelfTab';
import { GitHubTab } from '../views/GitHubTab';
import { PdfReaderPage } from '../views/PdfReaderPage';
import { ReaderPage } from '../views/ReaderPage';
import { RepoDetailPage } from '../views/RepoDetailPage';
import { RepoFormSheet } from '../views/RepoFormSheet';
import { SettingsTab } from '../views/SettingsTab';
import { showToastMsg } from '../views/ThemeHelper';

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
  @StorageProp('pendingOpenDocSeq') @Watch('consumePendingOpenDoc') pendingOpenDocSeq: number = 0;

  @State currentTab: number = 0;
  @State unreadRepoCount: number = 0;
  @State showAddRepoSheet: boolean = false;

  aboutToAppear(): void {
    this.syncBadges();
    this.tabsController.bindScroller(0, this.bookshelfScroller);
    this.tabsController.bindScroller(1, this.githubScroller);
    this.tabsController.bindScroller(2, this.settingsScroller);
    setTimeout(() => {
      this.consumePendingOpenDoc();
    }, 80);
  }

  consumePendingOpenDoc(): void {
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
    const repos: Array<RepoConfig> = StorageService.getInstance().getRepos();
    let count: number = 0;
    for (let i = 0; i < repos.length; i++) {
      if (repos[i].hasUnreadUpdate) {
        count += 1;
      }
    }
    this.unreadRepoCount = count;
  }

  private getTabTitle(): string {
    if (this.currentTab === 0) {
      return '书架';
    }
    if (this.currentTab === 1) {
      return 'GitHub 仓库';
    }
    return '设置';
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
        title: '新建或导入文档',
        buttons: [
          { text: '新建本地 Markdown 文档', color: '#0A59F7' },
          { text: '导入文档 (.md/.svg/.pdf/.txt/.csv/.html/代码)', color: '#0A59F7' },
          { text: '导入 .zip 整包（含多格式与配图）', color: '#0A59F7' }
        ]
      });
      if (res.index === 0) {
        this.currentTab = 0;
        const prevSeq: number = AppStorage.get<number>('openNewDocSeq') ?? 0;
        AppStorage.setOrCreate('openNewDocSeq', prevSeq + 1);
        return;
      }
      const hostCtx: common.UIAbilityContext = uiCtx.getHostContext() as common.UIAbilityContext;
      if (res.index === 1) {
        const added: Array<DocItem> = await ImportService.importSupportedFiles(hostCtx);
        if (added.length > 0) {
          showToastMsg(uiCtx, `已导入 ${added.length} 份文档`);
        }
      } else if (res.index === 2) {
        const added: Array<DocItem> = await ImportService.importZipPackage(hostCtx);
        if (added.length > 0) {
          showToastMsg(uiCtx, `已解压导入 ${added.length} 份文档`);
        } else {
          showToastMsg(uiCtx, 'ZIP 包中未发现支持的文档');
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
            icon: $r('sys.symbol.plus'),
            label: '导入文档',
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
            label: '全部同步',
            action: async () => {
              showToastMsg(this.getUIContext(), '开始同步所有仓库...');
              const msg: string = await GitHubSyncService.syncAllManual();
              showToastMsg(this.getUIContext(), msg);
            }
          }
        },
        {
          content: {
            icon: $r('sys.symbol.plus'),
            label: '添加仓库',
            action: () => {
              this.showAddRepoSheet = true;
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
  private tabItemBuilder(index: number, title: string, iconRes: Resource, activeIconRes: Resource, badgeCount: number) {
    Column({ space: 3 }) {
      if (badgeCount > 0) {
        Badge({ count: badgeCount, style: { badgeSize: 16, badgeColor: $r('sys.color.warning') } }) {
          SymbolGlyph(this.currentTab === index ? activeIconRes : iconRes)
            .fontSize(22)
            .fontColor([this.currentTab === index ? $r('sys.color.icon_emphasize') : $r('sys.color.icon_secondary')])
        }
      } else {
        SymbolGlyph(this.currentTab === index ? activeIconRes : iconRes)
          .fontSize(22)
          .fontColor([this.currentTab === index ? $r('sys.color.icon_emphasize') : $r('sys.color.icon_secondary')])
      }
      Text(title)
        .fontSize(10)
        .fontWeight(this.currentTab === index ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.currentTab === index ? $r('sys.color.font_emphasize') : $r('sys.color.font_secondary'))
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private addRepoSheetBuilder() {
    RepoFormSheet({
      onSaved: (saved: RepoConfig, isNew: boolean) => {
        this.showAddRepoSheet = false;
        showToastMsg(this.getUIContext(), isNew ? '已添加仓库，正在后台拉取...' : '仓库已更新');
        GitHubSyncService.syncRepo(saved, true).then((res) => {
          showToastMsg(this.getUIContext(), res.message);
        });
      },
      onCancel: () => {
        this.showAddRepoSheet = false;
      }
    })
  }

  build() {
    HdsNavigation(this.navPathStack) {
      HdsTabs({ barPosition: BarPosition.End, controller: this.tabsController }) {
        TabContent() {
          BookshelfTab({ navPathStack: this.navPathStack, scroller: this.bookshelfScroller })
        }
        .tabBar(this.tabItemBuilder(0, '书架', $r('sys.symbol.book_pages'), $r('sys.symbol.book_pages_fill'), 0))

        TabContent() {
          GitHubTab({ navPathStack: this.navPathStack, scroller: this.githubScroller })
        }
        .tabBar(this.tabItemBuilder(1, 'GitHub', $r('sys.symbol.cloud'), $r('sys.symbol.cloud_fill'), this.unreadRepoCount))

        TabContent() {
          SettingsTab({ scroller: this.settingsScroller })
        }
        .tabBar(this.tabItemBuilder(2, '设置', $r('sys.symbol.gearshape'), $r('sys.symbol.gearshape_fill'), 0))
      }
      .barOverlap(true)
      .barBackgroundBlurStyle(BlurStyle.COMPONENT_THICK)
      .barFloatingStyle({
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
        backgroundColor: $r('sys.color.background_secondary')
      })
    }
    .mode(NavigationMode.Stack)
    .titleMode(HdsNavigationTitleMode.MINI)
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
  }
}
