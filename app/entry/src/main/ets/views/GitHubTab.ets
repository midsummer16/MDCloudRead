import { RepoConfig, RepoNavParam, SyncResult } from '../models/Models';
import { GitHubSyncService } from '../services/GitHubSyncService';
import { StorageService } from '../services/StorageService';
import { TokenVaultService } from '../services/TokenVaultService';
import { RepoFormSheet } from './RepoFormSheet';
import { formatRelativeTime, HDS_TAB_BAR_HEIGHT_VP, HDS_TITLE_BAR_HEIGHT_VP, showToastMsg } from './ThemeHelper';

@Component
export struct GitHubTab {
  navPathStack: NavPathStack = new NavPathStack();
  scroller: Scroller = new Scroller();

  @StorageProp('dataRevision') @Watch('reloadRepos') dataRevision: number = 0;
  @StorageProp('topAvoidVp') topAvoidVp: number = 36;
  @StorageProp('bottomAvoidVp') bottomAvoidVp: number = 28;
  @StorageProp('leftAvoidVp') leftAvoidVp: number = 0;
  @StorageProp('rightAvoidVp') rightAvoidVp: number = 0;
  @StorageProp('isLandscape') isLandscape: boolean = false;

  @State repos: Array<RepoConfig> = [];
  @State syncingIds: Array<string> = [];
  @State showFormSheet: boolean = false;
  @State editingRepo: RepoConfig | undefined = undefined;

  aboutToAppear(): void {
    this.reloadRepos();
  }

  reloadRepos(): void {
    this.repos = StorageService.getInstance().getRepos();
  }

  openAddSheet(): void {
    this.editingRepo = undefined;
    this.showFormSheet = true;
  }

  private isRepoSyncing(id: string): boolean {
    return this.syncingIds.indexOf(id) >= 0;
  }

  async triggerSyncRepo(repo: RepoConfig): Promise<void> {
    if (this.isRepoSyncing(repo.id)) {
      return;
    }
    this.syncingIds = [...this.syncingIds, repo.id];
    try {
      const res: SyncResult = await GitHubSyncService.syncRepo(repo, true);
      showToastMsg(this.getUIContext(), res.message);
    } finally {
      this.syncingIds = this.syncingIds.filter((id: string) => id !== repo.id);
    }
  }

  private openRepoDetail(repo: RepoConfig): void {
    const param: RepoNavParam = { repoId: repo.id };
    this.navPathStack.pushPathByName('RepoDetailPage', param);
  }

  @Builder
  private formSheetBuilder() {
    RepoFormSheet({
      editRepo: this.editingRepo,
      onSaved: (saved: RepoConfig, isNew: boolean) => {
        this.showFormSheet = false;
        showToastMsg(this.getUIContext(), isNew ? '已添加仓库，开始拉取...' : '仓库配置已更新');
        this.triggerSyncRepo(saved);
      },
      onCancel: () => {
        this.showFormSheet = false;
      }
    })
  }

  @Builder
  private swipeDeleteRepo(repo: RepoConfig) {
    Button() {
      SymbolGlyph($r('sys.symbol.trash'))
        .fontSize(20)
        .fontColor([$r('sys.color.icon_on_primary')])
    }
    .width(64)
    .height('100%')
    .backgroundColor($r('sys.color.alert'))
    .borderRadius(18)
    .margin({ left: 8 })
    .onClick(() => {
      StorageService.getInstance().deleteRepo(repo.id);
      TokenVaultService.removeToken(repo.id);
      showToastMsg(this.getUIContext(), `已移除仓库 ${repo.name}`);
    })
  }

  build() {
    Column() {
      List({ scroller: this.scroller, space: 10 }) {
        ListItem() {
          Row({ space: 10 }) {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(16)
                  .fontColor([$r('sys.color.icon_on_primary')])
                Text('添加 GitHub 仓库')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_on_primary'))
              }
              .padding({ left: 16, right: 16, top: 9, bottom: 9 })
            }
            .backgroundColor($r('sys.color.brand'))
            .borderRadius(18)
            .layoutWeight(1)
            .onClick(() => {
              this.openAddSheet();
            })

            if (this.repos.length > 0) {
              Button({ type: ButtonType.Normal }) {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                    .fontSize(16)
                    .fontColor([$r('sys.color.icon_emphasize')])
                  Text('全部同步')
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_emphasize'))
                }
                .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              }
              .backgroundColor($r('sys.color.comp_background_list_card'))
              .borderRadius(18)
              .onClick(async () => {
                showToastMsg(this.getUIContext(), '开始检查所有仓库...');
                const summary: string = await GitHubSyncService.syncAllManual();
                showToastMsg(this.getUIContext(), summary);
              })
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: 760 })
          .padding({ top: HDS_TITLE_BAR_HEIGHT_VP + this.topAvoidVp + 6, bottom: 4 })
        }

        if (this.repos.length === 0) {
          ListItem() {
            Column({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.cloud'))
                .fontSize(48)
                .fontColor([$r('sys.color.icon_secondary')])
              Text('尚未配置 GitHub 仓库')
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_primary'))
              Text('支持公开库与 PAT 私有库整包拉取，自动过滤保留 Markdown 与配图，并可后台/切前台自动检测更新')
                .fontSize(13)
                .fontColor($r('sys.color.font_tertiary'))
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .constraintSize({ maxWidth: 760 })
            .padding({ top: 56, bottom: 56, left: 24, right: 24 })
            .alignItems(HorizontalAlign.Center)
          }
        } else {
          ForEach(this.repos, (repo: RepoConfig) => {
            ListItem() {
              Column({ space: 10 }) {
                Row({ space: 12 }) {
                  Stack({ alignContent: Alignment.TopEnd }) {
                    Stack() {
                      SymbolGlyph(repo.hasUnreadUpdate ? $r('sys.symbol.cloud_fill') : $r('sys.symbol.cloud'))
                        .fontSize(22)
                        .fontColor([$r('sys.color.icon_emphasize')])
                    }
                    .width(42)
                    .height(42)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .borderRadius(12)

                    if (repo.hasUnreadUpdate) {
                      Row()
                        .width(9)
                        .height(9)
                        .borderRadius(5)
                        .backgroundColor($r('sys.color.warning'))
                        .margin({ top: -2, right: -2 })
                    }
                  }

                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text(repo.name)
                        .fontSize(16)
                        .fontWeight(FontWeight.Bold)
                        .fontColor($r('sys.color.font_primary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)

                      if (repo.isPrivate) {
                        Text('私有')
                          .fontSize(11)
                          .fontColor($r('sys.color.font_emphasize'))
                          .backgroundColor($r('sys.color.comp_background_tertiary'))
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(6)
                      }
                    }

                    Text(`${repo.owner}/${repo.repo} · ${repo.branch}${repo.subPath ? ` / ${repo.subPath}` : ''}`)
                      .fontSize(12)
                      .fontColor($r('sys.color.font_secondary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })

                    Row({ space: 10 }) {
                      Text(`${repo.docCount} 篇文档`)
                        .fontSize(12)
                        .fontColor($r('sys.color.font_tertiary'))
                      Text(formatRelativeTime(repo.lastSyncAt))
                        .fontSize(12)
                        .fontColor($r('sys.color.font_tertiary'))
                      if (repo.autoSync) {
                        Text(repo.wifiOnly ? 'Wi-Fi 自动' : '自动同步')
                          .fontSize(11)
                          .fontColor($r('sys.color.confirm'))
                      }
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Row({ space: 4 }) {
                    Button({ type: ButtonType.Circle }) {
                      if (this.isRepoSyncing(repo.id)) {
                        LoadingProgress()
                          .width(18)
                          .height(18)
                          .color($r('sys.color.icon_emphasize'))
                      } else {
                        SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                          .fontSize(18)
                          .fontColor([$r('sys.color.icon_emphasize')])
                      }
                    }
                    .width(34)
                    .height(34)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .onClick(() => {
                      this.triggerSyncRepo(repo);
                    })

                    Button({ type: ButtonType.Circle }) {
                      SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
                        .fontSize(17)
                        .fontColor([$r('sys.color.icon_secondary')])
                    }
                    .width(34)
                    .height(34)
                    .backgroundColor(Color.Transparent)
                    .onClick(() => {
                      this.editingRepo = repo;
                      this.showFormSheet = true;
                    })
                  }
                }
                .width('100%')

                if (repo.lastError.length > 0) {
                  Text(`最近异常: ${repo.lastError}`)
                    .fontSize(12)
                    .fontColor($r('sys.color.warning'))
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
              }
              .width('100%')
              .constraintSize({ maxWidth: 760 })
              .padding(14)
              .backgroundColor($r('sys.color.comp_background_list_card'))
              .borderRadius(20)
              .onClick(() => {
                this.openRepoDetail(repo);
              })
            }
            .swipeAction({ end: { builder: () => { this.swipeDeleteRepo(repo); } } })
          }, (repo: RepoConfig) => `${repo.id}_${repo.lastSyncAt}_${repo.docCount}_${repo.hasUnreadUpdate}_${repo.lastError}`)
        }

        ListItem() {
          Row().height(HDS_TAB_BAR_HEIGHT_VP + this.bottomAvoidVp + 36)
        }
      }
      .width('100%')
      .height('100%')
      .alignListItem(ListItemAlign.Center)
      .padding({
        left: Math.max(16, this.leftAvoidVp + 12),
        right: Math.max(16, this.rightAvoidVp + 12)
      })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('sys.color.background_secondary'))
    .bindSheet($$this.showFormSheet, this.formSheetBuilder(), {
      height: SheetSize.LARGE,
      dragBar: true,
      showClose: false,
      backgroundColor: $r('sys.color.background_secondary')
    })
  }
}
