import { promptAction } from '@kit.ArkUI';
import { RepoConfig, RepoNavParam, ResolvedLanguage, SyncResult, WebDavConfig } from '../models/Models';
import { GitHubSyncService } from '../services/GitHubSyncService';
import { L, Lf } from '../services/I18n';
import { StorageService } from '../services/StorageService';
import { TokenVaultService } from '../services/TokenVaultService';
import { WebDavSyncService } from '../services/WebDavSyncService';
import { RepoFormSheet } from './RepoFormSheet';
import { copyTextToClipboard, confirmActionDialog, formatRelativeTime, HDS_TAB_BAR_HEIGHT_VP, HDS_TITLE_BAR_HEIGHT_VP, showActionMenuList, showToastMsg } from './ThemeHelper';
import { WebDavFormSheet } from './WebDavFormSheet';

@Component
export struct GitHubTab {
  navPathStack: NavPathStack = new NavPathStack();
  scroller: Scroller = new Scroller();

  @StorageProp('dataRevision') @Watch('reloadAll') dataRevision: number = 0;
  @StorageProp('topAvoidVp') topAvoidVp: number = 36;
  @StorageProp('bottomAvoidVp') bottomAvoidVp: number = 28;
  @StorageProp('leftAvoidVp') leftAvoidVp: number = 0;
  @StorageProp('rightAvoidVp') rightAvoidVp: number = 0;
  @StorageProp('isLandscape') isLandscape: boolean = false;
  @StorageProp('appLang') appLang: ResolvedLanguage = 'zh-Hans';
  @StorageProp('appAccent') appAccent: string = '#0A59F7';
  @StorageProp('appAccentText') appAccentText: string = '#0A59F7';

  @State repos: Array<RepoConfig> = [];
  @State webdavs: Array<WebDavConfig> = [];
  @State syncingIds: Array<string> = [];
  @State showFormSheet: boolean = false;
  @State showWebDavSheet: boolean = false;
  @State editingRepo: RepoConfig | undefined = undefined;
  @State editingWebDav: WebDavConfig | undefined = undefined;

  aboutToAppear(): void {
    this.reloadAll();
  }

  reloadAll(): void {
    const storage: StorageService = StorageService.getInstance();
    this.repos = storage.getRepos();
    this.webdavs = storage.getWebDavConfigs();
  }

  openAddSheet(): void {
    this.editingRepo = undefined;
    this.showWebDavSheet = false;
    this.showFormSheet = true;
  }

  openAddWebDavSheet(): void {
    this.editingWebDav = undefined;
    this.showFormSheet = false;
    this.showWebDavSheet = true;
  }

  private isSyncing(id: string): boolean {
    return this.syncingIds.indexOf(id) >= 0;
  }

  async triggerSyncRepo(repo: RepoConfig): Promise<void> {
    if (this.isSyncing(repo.id)) {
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

  async triggerSyncWebDav(cfg: WebDavConfig): Promise<void> {
    if (this.isSyncing(cfg.id)) {
      return;
    }
    this.syncingIds = [...this.syncingIds, cfg.id];
    try {
      const res: SyncResult = await WebDavSyncService.syncWebDav(cfg, true);
      showToastMsg(this.getUIContext(), res.message);
    } finally {
      this.syncingIds = this.syncingIds.filter((id: string) => id !== cfg.id);
    }
  }

  private openRepoDetail(repo: RepoConfig): void {
    const param: RepoNavParam = { repoId: repo.id };
    this.navPathStack.pushPathByName('RepoDetailPage', param);
  }

  private openWebDavDetail(cfg: WebDavConfig): void {
    const param: RepoNavParam = { webdavId: cfg.id };
    this.navPathStack.pushPathByName('RepoDetailPage', param);
  }

  private buildRepoWebUrl(repo: RepoConfig): string {
    const base: string = (repo.baseUrl ?? '').trim().replace(/\/+$/, '');
    if (base.length > 0) {
      return `${base}/${repo.owner}/${repo.repo}`;
    }
    if (repo.provider === 'gitee') {
      return `https://gitee.com/${repo.owner}/${repo.repo}`;
    }
    if (repo.provider === 'gitlab') {
      return `https://gitlab.com/${repo.owner}/${repo.repo}`;
    }
    if (repo.provider === 'gitea') {
      return `https://gitea.com/${repo.owner}/${repo.repo}`;
    }
    return `https://github.com/${repo.owner}/${repo.repo}`;
  }

  private async openWebDavActionMenu(cfg: WebDavConfig): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    const btns: Array<promptAction.Button> = [
      { text: L('立即同步', this.appLang), color: this.appAccentText },
      { text: L('编辑配置', this.appLang), color: this.appAccentText },
      { text: L('复制服务器地址', this.appLang), color: this.appAccentText }
    ];
    const actions: Array<string> = ['sync', 'edit', 'copy'];
    if (cfg.hasUnreadUpdate) {
      btns.push({ text: L('标记已读', this.appLang), color: this.appAccentText });
      actions.push('read');
    }
    btns.push({ text: L('移除网盘', this.appLang), color: '#E84026' });
    actions.push('remove');

    const idx: number = await showActionMenuList(
      uiCtx,
      Lf('操作「{0}」', [cfg.name.slice(0, 14)], this.appLang),
      btns
    );
    if (idx < 0 || idx >= actions.length) {
      return;
    }
    const action: string = actions[idx];
    if (action === 'sync') {
      this.triggerSyncWebDav(cfg);
    } else if (action === 'edit') {
      this.editingWebDav = cfg;
      this.showFormSheet = false;
      this.showWebDavSheet = true;
    } else if (action === 'copy') {
      if (copyTextToClipboard(`${cfg.serverUrl}${cfg.remotePath}`)) {
        showToastMsg(uiCtx, L('已复制地址', this.appLang));
      }
    } else if (action === 'read') {
      StorageService.getInstance().markWebDavRead(cfg.id);
      showToastMsg(uiCtx, L('已标记已读', this.appLang));
    } else if (action === 'remove') {
      const ok: boolean = await confirmActionDialog(
        uiCtx,
        Lf('移除网盘「{0}」？', [cfg.name], this.appLang),
        L('将删除该同步源配置、本地离线缓存与凭据，不可撤销。', this.appLang),
        L('移除', this.appLang),
        L('取消', this.appLang)
      );
      if (!ok) {
        return;
      }
      StorageService.getInstance().deleteWebDavConfig(cfg.id);
      TokenVaultService.removeWebDavPassword(cfg.id);
      showToastMsg(uiCtx, Lf('已移除网盘 {0}', [cfg.name], this.appLang));
    }
  }

  private async openRepoActionMenu(repo: RepoConfig): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    const btns: Array<promptAction.Button> = [
      { text: L('立即同步', this.appLang), color: this.appAccentText },
      { text: L('编辑配置', this.appLang), color: this.appAccentText },
      { text: L('复制仓库地址', this.appLang), color: this.appAccentText }
    ];
    const actions: Array<string> = ['sync', 'edit', 'copy'];
    if (repo.hasUnreadUpdate) {
      btns.push({ text: L('标记已读', this.appLang), color: this.appAccentText });
      actions.push('read');
    }
    btns.push({ text: L('移除仓库', this.appLang), color: '#E84026' });
    actions.push('remove');

    const idx: number = await showActionMenuList(
      uiCtx,
      Lf('操作「{0}」', [repo.name.slice(0, 14)], this.appLang),
      btns
    );
    if (idx < 0 || idx >= actions.length) {
      return;
    }
    const action: string = actions[idx];
    if (action === 'sync') {
      this.triggerSyncRepo(repo);
    } else if (action === 'edit') {
      this.editingRepo = repo;
      this.showWebDavSheet = false;
      this.showFormSheet = true;
    } else if (action === 'copy') {
      if (copyTextToClipboard(this.buildRepoWebUrl(repo))) {
        showToastMsg(uiCtx, L('已复制地址', this.appLang));
      }
    } else if (action === 'read') {
      StorageService.getInstance().markRepoRead(repo.id);
      showToastMsg(uiCtx, L('已标记已读', this.appLang));
    } else if (action === 'remove') {
      const ok: boolean = await confirmActionDialog(
        uiCtx,
        Lf('移除仓库「{0}」？', [repo.name], this.appLang),
        L('将删除该同步源配置、本地离线缓存与凭据，不可撤销。', this.appLang),
        L('移除', this.appLang),
        L('取消', this.appLang)
      );
      if (!ok) {
        return;
      }
      StorageService.getInstance().deleteRepo(repo.id);
      TokenVaultService.removeToken(repo.id);
      showToastMsg(uiCtx, Lf('已移除仓库 {0}', [repo.name], this.appLang));
    }
  }

  @Builder
  private formSheetBuilder() {
    RepoFormSheet({
      editRepo: this.editingRepo,
      onSaved: (saved: RepoConfig, isNew: boolean) => {
        this.showFormSheet = false;
        showToastMsg(this.getUIContext(), L(isNew ? '已添加仓库，开始拉取...' : '仓库配置已更新', this.appLang));
        this.triggerSyncRepo(saved);
      },
      onCancel: () => {
        this.showFormSheet = false;
      }
    })
  }

  @Builder
  private webDavSheetBuilder() {
    WebDavFormSheet({
      editConfig: this.editingWebDav,
      onSaved: (saved: WebDavConfig, isNew: boolean) => {
        this.showWebDavSheet = false;
        showToastMsg(this.getUIContext(), L(isNew ? '已添加 WebDAV，开始同步...' : 'WebDAV 配置已更新', this.appLang));
        this.triggerSyncWebDav(saved);
      },
      onCancel: () => {
        this.showWebDavSheet = false;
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
    .accessibilityText(L('移除仓库', this.appLang))
    .onClick(async () => {
      const ok: boolean = await confirmActionDialog(
        this.getUIContext(),
        Lf('移除仓库「{0}」？', [repo.name], this.appLang),
        L('将删除该同步源配置、本地离线缓存与凭据，不可撤销。', this.appLang),
        L('移除', this.appLang),
        L('取消', this.appLang)
      );
      if (!ok) {
        return;
      }
      StorageService.getInstance().deleteRepo(repo.id);
      TokenVaultService.removeToken(repo.id);
      showToastMsg(this.getUIContext(), Lf('已移除仓库 {0}', [repo.name], this.appLang));
    })
  }

  @Builder
  private swipeDeleteWebDav(cfg: WebDavConfig) {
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
    .accessibilityText(L('移除网盘', this.appLang))
    .onClick(async () => {
      const ok: boolean = await confirmActionDialog(
        this.getUIContext(),
        Lf('移除网盘「{0}」？', [cfg.name], this.appLang),
        L('将删除该同步源配置、本地离线缓存与凭据，不可撤销。', this.appLang),
        L('移除', this.appLang),
        L('取消', this.appLang)
      );
      if (!ok) {
        return;
      }
      StorageService.getInstance().deleteWebDavConfig(cfg.id);
      TokenVaultService.removeWebDavPassword(cfg.id);
      showToastMsg(this.getUIContext(), Lf('已移除网盘 {0}', [cfg.name], this.appLang));
    })
  }

  build() {
    Stack() {
      Column() {
        List({ scroller: this.scroller, space: 10 }) {
          ListItem() {
            Row({ space: 8 }) {
              Button({ type: ButtonType.Normal }) {
                Row({ space: 5 }) {
                  SymbolGlyph($r('sys.symbol.plus'))
                    .fontSize(15)
                    .fontColor([$r('sys.color.icon_on_primary')])
                  Text(L('Git 仓库', this.appLang))
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_on_primary'))
                }
                .padding({ left: 12, right: 12, top: 9, bottom: 9 })
              }
              .backgroundColor(this.appAccent)
              .borderRadius(16)
              .layoutWeight(1)
              .onClick(() => {
                this.openAddSheet();
              })

              Button({ type: ButtonType.Normal }) {
                Row({ space: 5 }) {
                  SymbolGlyph($r('sys.symbol.externaldrive_fill'))
                    .fontSize(15)
                    .fontColor([this.appAccentText])
                  Text('WebDAV')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.appAccentText)
                }
                .padding({ left: 12, right: 12, top: 9, bottom: 9 })
              }
              .backgroundColor($r('sys.color.comp_background_list_card'))
              .borderRadius(16)
              .layoutWeight(1)
              .onClick(() => {
                this.openAddWebDavSheet();
              })

              if (this.repos.length > 0 || this.webdavs.length > 0) {
                Button({ type: ButtonType.Normal }) {
                  Row({ space: 5 }) {
                    SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                      .fontSize(15)
                      .fontColor([this.appAccentText])
                    Text(L('全同步', this.appLang))
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.appAccentText)
                  }
                  .padding({ left: 12, right: 12, top: 9, bottom: 9 })
                }
                .backgroundColor($r('sys.color.comp_background_list_card'))
                .borderRadius(16)
                .onClick(async () => {
                  showToastMsg(this.getUIContext(), L('开始同步所有云端源...', this.appLang));
                  const gitMsg: string = this.repos.length > 0 ? await GitHubSyncService.syncAllManual() : '';
                  const davMsg: string = this.webdavs.length > 0 ? await WebDavSyncService.syncAllManual() : '';
                  const summary: string = [gitMsg, davMsg].filter((s: string) => s.length > 0).join('；');
                  showToastMsg(this.getUIContext(), summary || L('全部同步完成', this.appLang));
                })
              }
            }
            .width('100%')
            .constraintSize({ maxWidth: 760 })
            .padding({ top: HDS_TITLE_BAR_HEIGHT_VP + this.topAvoidVp + 6, bottom: 4 })
          }

          if (this.repos.length === 0 && this.webdavs.length === 0) {
            ListItem() {
              Column({ space: 10 }) {
                SymbolGlyph($r('sys.symbol.cloud'))
                  .fontSize(48)
                  .fontColor([$r('sys.color.icon_secondary')])
                Text(L('尚未配置云端同步源', this.appLang))
                  .fontSize(16)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Text(L('支持 GitHub / Gitee / GitLab / Gitea 仓库，以及 WebDAV（坚果云 / Alist / NAS / Nextcloud）双向同步；同步后的所有文档也会直接显示在书架中', this.appLang))
                  .fontSize(13)
                  .fontColor($r('sys.color.font_tertiary'))
                  .textAlign(TextAlign.Center)
              }
              .width('100%')
              .constraintSize({ maxWidth: 760 })
              .padding({ top: 56, bottom: 56, left: 24, right: 24 })
              .alignItems(HorizontalAlign.Center)
            }
          }

          if (this.webdavs.length > 0) {
            ListItem() {
              Text(L('WebDAV 网盘（双向同步）', this.appLang))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_secondary'))
                .width('100%')
                .constraintSize({ maxWidth: 760 })
                .padding({ top: 4, left: 4 })
            }

            ForEach(this.webdavs, (cfg: WebDavConfig) => {
              ListItem() {
                Column({ space: 10 }) {
                  Row({ space: 12 }) {
                    Stack({ alignContent: Alignment.TopEnd }) {
                      Stack() {
                        SymbolGlyph($r('sys.symbol.externaldrive_fill'))
                          .fontSize(22)
                          .fontColor([this.appAccentText])
                      }
                      .width(42)
                      .height(42)
                      .backgroundColor($r('sys.color.comp_background_tertiary'))
                      .borderRadius(12)

                      if (cfg.hasUnreadUpdate) {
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
                        Text(cfg.name)
                          .fontSize(16)
                          .fontWeight(FontWeight.Bold)
                          .fontColor($r('sys.color.font_primary'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)

                        Text('WebDAV')
                          .fontSize(10)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.appAccentText)
                          .backgroundColor($r('sys.color.comp_background_tertiary'))
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(5)
                      }

                      Text(`${cfg.serverUrl}${cfg.remotePath}`)
                        .fontSize(12)
                        .fontColor($r('sys.color.font_secondary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })

                      Row({ space: 10 }) {
                        Text(Lf('{0} 份文档', [String(cfg.docCount)], this.appLang))
                          .fontSize(12)
                          .fontColor($r('sys.color.font_tertiary'))
                        Text(formatRelativeTime(cfg.lastSyncAt, this.appLang))
                          .fontSize(12)
                          .fontColor($r('sys.color.font_tertiary'))
                        if (cfg.autoSync) {
                          Text(L(cfg.wifiOnly ? 'Wi-Fi 双向' : '双向自动', this.appLang))
                            .fontSize(11)
                            .fontColor($r('sys.color.confirm'))
                        }
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    Row({ space: 4 }) {
                      Button({ type: ButtonType.Circle }) {
                        if (this.isSyncing(cfg.id)) {
                          LoadingProgress()
                            .width(18)
                            .height(18)
                            .color(this.appAccent)
                        } else {
                          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                            .fontSize(18)
                            .fontColor([this.appAccentText])
                        }
                      }
                      .width(34)
                      .height(34)
                      .responseRegion({ x: -7, y: -7, width: 48, height: 48 })
                      .accessibilityText(L('立即同步', this.appLang))
                      .backgroundColor($r('sys.color.comp_background_tertiary'))
                      .onClick(() => {
                        this.triggerSyncWebDav(cfg);
                      })

                      Button({ type: ButtonType.Circle }) {
                        SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
                          .fontSize(17)
                          .fontColor([$r('sys.color.icon_secondary')])
                      }
                      .width(34)
                      .height(34)
                      .responseRegion({ x: -7, y: -7, width: 48, height: 48 })
                      .accessibilityText(L('编辑配置', this.appLang))
                      .backgroundColor(Color.Transparent)
                      .onClick(() => {
                        this.editingWebDav = cfg;
                        this.showFormSheet = false;
                        this.showWebDavSheet = true;
                      })
                    }
                  }
                  .width('100%')

                  if (cfg.lastError.length > 0) {
                    Text(Lf('最近异常: {0}', [GitHubSyncService.formatSyncError(cfg.lastError)], this.appLang))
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
                .gesture(
                  GestureGroup(GestureMode.Exclusive,
                    LongPressGesture({ repeat: false, duration: 400 })
                      .onAction(() => {
                        this.openWebDavActionMenu(cfg);
                      }),
                    TapGesture({ count: 1 })
                      .onAction(() => {
                        this.openWebDavDetail(cfg);
                      })
                  )
                )
              }
              .swipeAction({ end: { builder: () => { this.swipeDeleteWebDav(cfg); } } })
            }, (cfg: WebDavConfig) => `${cfg.id}_${cfg.name}_${cfg.serverUrl}_${cfg.remotePath}_${cfg.lastSyncAt}_${cfg.docCount}_${cfg.hasUnreadUpdate}_${cfg.lastError}`)
          }

          if (this.repos.length > 0) {
            ListItem() {
              Text(L('Git 仓库（GitHub / Gitee / GitLab / Gitea）', this.appLang))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_secondary'))
                .width('100%')
                .constraintSize({ maxWidth: 760 })
                .padding({ top: 4, left: 4 })
            }

            ForEach(this.repos, (repo: RepoConfig) => {
              ListItem() {
                Column({ space: 10 }) {
                  Row({ space: 12 }) {
                    Stack({ alignContent: Alignment.TopEnd }) {
                      Stack() {
                        SymbolGlyph(repo.hasUnreadUpdate ? $r('sys.symbol.cloud_fill') : $r('sys.symbol.cloud'))
                          .fontSize(22)
                          .fontColor([this.appAccentText])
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

                        Text(GitHubSyncService.getProviderLabel(repo.provider))
                          .fontSize(10)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.appAccentText)
                          .backgroundColor($r('sys.color.comp_background_tertiary'))
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(5)

                        if (repo.isPrivate) {
                          Text(L('私有', this.appLang))
                            .fontSize(10)
                            .fontColor(this.appAccentText)
                            .backgroundColor($r('sys.color.comp_background_tertiary'))
                            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                            .borderRadius(5)
                        }
                      }

                      Text(`${repo.owner}/${repo.repo} · ${repo.branch}${repo.subPath ? ` / ${repo.subPath}` : ''}`)
                        .fontSize(12)
                        .fontColor($r('sys.color.font_secondary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })

                      Row({ space: 10 }) {
                        Text(Lf('{0} 份文档', [String(repo.docCount)], this.appLang))
                          .fontSize(12)
                          .fontColor($r('sys.color.font_tertiary'))
                        Text(formatRelativeTime(repo.lastSyncAt, this.appLang))
                          .fontSize(12)
                          .fontColor($r('sys.color.font_tertiary'))
                        if (repo.autoSync) {
                          Text(L(repo.wifiOnly ? 'Wi-Fi 自动' : '自动同步', this.appLang))
                            .fontSize(11)
                            .fontColor($r('sys.color.confirm'))
                        }
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    Row({ space: 4 }) {
                      Button({ type: ButtonType.Circle }) {
                        if (this.isSyncing(repo.id)) {
                          LoadingProgress()
                            .width(18)
                            .height(18)
                            .color(this.appAccent)
                        } else {
                          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                            .fontSize(18)
                            .fontColor([this.appAccentText])
                        }
                      }
                      .width(34)
                      .height(34)
                      .responseRegion({ x: -7, y: -7, width: 48, height: 48 })
                      .accessibilityText(L('立即同步', this.appLang))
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
                      .responseRegion({ x: -7, y: -7, width: 48, height: 48 })
                      .accessibilityText(L('编辑配置', this.appLang))
                      .backgroundColor(Color.Transparent)
                      .onClick(() => {
                        this.editingRepo = repo;
                        this.showWebDavSheet = false;
                        this.showFormSheet = true;
                      })
                    }
                  }
                  .width('100%')

                  if (repo.lastError.length > 0) {
                    Text(Lf('最近异常: {0}', [GitHubSyncService.formatSyncError(repo.lastError)], this.appLang))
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
                .gesture(
                  GestureGroup(GestureMode.Exclusive,
                    LongPressGesture({ repeat: false, duration: 400 })
                      .onAction(() => {
                        this.openRepoActionMenu(repo);
                      }),
                    TapGesture({ count: 1 })
                      .onAction(() => {
                        this.openRepoDetail(repo);
                      })
                  )
                )
              }
              .swipeAction({ end: { builder: () => { this.swipeDeleteRepo(repo); } } })
            }, (repo: RepoConfig) => `${repo.id}_${repo.name}_${repo.owner}_${repo.repo}_${repo.branch}_${repo.subPath}_${repo.lastSyncAt}_${repo.docCount}_${repo.hasUnreadUpdate}_${repo.lastError}`)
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
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
      .width('100%')
      .height('100%')
      .bindSheet($$this.showFormSheet, this.formSheetBuilder(), {
        height: SheetSize.LARGE,
        dragBar: true,
        showClose: false,
        backgroundColor: $r('sys.color.background_secondary'),
        onDisappear: () => {
          this.showFormSheet = false;
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('sys.color.background_secondary'))
    .bindSheet($$this.showWebDavSheet, this.webDavSheetBuilder(), {
      height: SheetSize.LARGE,
      dragBar: true,
      showClose: false,
      backgroundColor: $r('sys.color.background_secondary'),
      onDisappear: () => {
        this.showWebDavSheet = false;
      }
    })
  }
}
