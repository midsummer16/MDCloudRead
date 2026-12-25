import { common } from '@kit.AbilityKit';
import {
  AppLanguageMode,
  OrientationModeSetting,
  ReaderSettings,
  ReaderThemeMode,
  ResolvedLanguage,
  StorageStats,
  ThemeModeSetting
} from '../models/Models';
import { AppLockService } from '../services/AppLockService';
import { BackupService } from '../services/BackupService';
import {
  applyAppLanguage,
  getLanguageNativeName,
  L,
  LANGUAGE_OPTIONS,
  LanguageOption,
  Lf,
  resolveSystemLanguage
} from '../services/I18n';
import { cloneSettings, StorageService } from '../services/StorageService';
import { WidgetRefreshService } from '../services/WidgetRefreshService';
import { applyAppColorMode, applyPreferredOrientation, formatBytes, HDS_TAB_BAR_HEIGHT_VP, HDS_TITLE_BAR_HEIGHT_VP, showToastMsg } from './ThemeHelper';

@Component
export struct SettingsTab {
  scroller: Scroller = new Scroller();

  @StorageProp('dataRevision') @Watch('reload') dataRevision: number = 0;
  @StorageProp('topAvoidVp') topAvoidVp: number = 36;
  @StorageProp('bottomAvoidVp') bottomAvoidVp: number = 28;
  @StorageProp('leftAvoidVp') leftAvoidVp: number = 0;
  @StorageProp('rightAvoidVp') rightAvoidVp: number = 0;
  @StorageProp('isLandscape') isLandscape: boolean = false;
  @StorageProp('appLang') appLang: ResolvedLanguage = 'zh-Hans';

  @State settings: ReaderSettings = StorageService.getInstance().getSettings();
  @State stats: StorageStats = StorageService.getInstance().getStorageStats();
  @State mirrorDraft: string = '';
  @State togglingLock: boolean = false;
  @State showLangSheet: boolean = false;

  aboutToAppear(): void {
    this.reload();
  }

  reload(): void {
    const storage: StorageService = StorageService.getInstance();
    this.settings = storage.getSettings();
    this.mirrorDraft = this.settings.defaultMirrorPrefix;
    this.stats = storage.getStorageStats();
  }

  private updateSettings(next: ReaderSettings): void {
    this.settings = next;
    StorageService.getInstance().saveSettings(next);
  }

  private getCurrentLanguageLabel(): string {
    const mode: AppLanguageMode = this.settings.languageMode ?? 'system';
    if (mode === 'system') {
      const sysName: string = getLanguageNativeName(resolveSystemLanguage());
      return `${L('跟随系统', this.appLang)} · ${sysName}`;
    }
    return getLanguageNativeName(mode);
  }

  private selectLanguage(mode: AppLanguageMode): void {
    const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const next: ReaderSettings = cloneSettings(this.settings);
    next.languageMode = mode;
    this.updateSettings(next);
    const resolved: ResolvedLanguage = applyAppLanguage(ctx, mode, true);
    WidgetRefreshService.refreshAllForms().catch(() => {
      // ignore widget refresh failure
    });
    this.showLangSheet = false;
    showToastMsg(this.getUIContext(), Lf('已切换语言：{0}', [getLanguageNativeName(resolved)], resolved));
  }

  private async handleToggleAppLock(targetVal: boolean): Promise<void> {
    const curVal: boolean = this.settings.appLockEnabled ?? false;
    if (targetVal === curVal || this.togglingLock) {
      return;
    }
    const uiCtx: UIContext = this.getUIContext();
    if (targetVal && !AppLockService.isAuthAvailable()) {
      showToastMsg(uiCtx, L('当前设备未设置锁屏密码或生物识别', this.appLang));
      return;
    }
    this.togglingLock = true;
    AppStorage.setOrCreate('isAppLockPrompting', true);
    try {
      const prompt: string = L(targetVal ? '验证身份以开启应用隐私锁' : '验证身份以关闭应用隐私锁', this.appLang);
      const ok: boolean = await AppLockService.authenticate(prompt);
      if (ok) {
        const next: ReaderSettings = cloneSettings(this.settings);
        next.appLockEnabled = targetVal;
        this.updateSettings(next);
        showToastMsg(uiCtx, L(targetVal ? '已开启应用隐私锁' : '已关闭应用隐私锁', this.appLang));
      } else {
        showToastMsg(uiCtx, L('身份验证未通过', this.appLang));
      }
    } finally {
      AppStorage.setOrCreate('isAppLockPrompting', false);
      this.togglingLock = false;
    }
  }

  @Builder
  private languageRow(label: string, subtitle: string, mode: AppLanguageMode) {
    Row({ space: 10 }) {
      Column({ space: 2 }) {
        Text(label)
          .fontSize(15)
          .fontWeight((this.settings.languageMode ?? 'system') === mode ? FontWeight.Medium : FontWeight.Normal)
          .fontColor((this.settings.languageMode ?? 'system') === mode ? $r('sys.color.brand') : $r('sys.color.font_primary'))
        if (subtitle.length > 0) {
          Text(subtitle)
            .fontSize(12)
            .fontColor($r('sys.color.font_tertiary'))
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if ((this.settings.languageMode ?? 'system') === mode) {
        SymbolGlyph($r('sys.symbol.checkmark'))
          .fontSize(18)
          .fontColor([$r('sys.color.brand')])
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 13, bottom: 13 })
    .backgroundColor($r('sys.color.comp_background_list_card'))
    .borderRadius(14)
    .onClick(() => {
      this.selectLanguage(mode);
    })
  }

  @Builder
  private langSheetBuilder() {
    Column({ space: 10 }) {
      Text(L('应用语言', this.appLang))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('sys.color.font_primary'))
        .width('100%')
        .padding({ left: 16, right: 16, top: 16, bottom: 4 })

      List({ space: 8 }) {
        ListItem() {
          this.languageRow(
            L('跟随系统', this.appLang),
            Lf('当前系统语言：{0}', [getLanguageNativeName(resolveSystemLanguage())], this.appLang),
            'system'
          )
        }
        ForEach(LANGUAGE_OPTIONS, (opt: LanguageOption) => {
          ListItem() {
            this.languageRow(opt.nativeLabel, '', opt.code)
          }
        }, (opt: LanguageOption) => opt.code)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 20 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    .direction(this.appLang === 'ar' ? Direction.Rtl : Direction.Ltr)
    .backgroundColor($r('sys.color.background_secondary'))
  }

  @Builder
  private themeChip(label: string, mode: ThemeModeSetting) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.settings.themeMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.settings.themeMode === mode ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.settings.themeMode === mode ? $r('sys.color.brand') : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .borderRadius(14)
      .onClick(() => {
        const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
        applyAppColorMode(ctx, mode);
        const next: ReaderSettings = cloneSettings(this.settings);
        next.themeMode = mode;
        this.updateSettings(next);
      })
  }

  @Builder
  private orientationChip(label: string, mode: OrientationModeSetting) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.settings.orientationMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.settings.orientationMode === mode ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.settings.orientationMode === mode ? $r('sys.color.brand') : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
      .borderRadius(14)
      .onClick(() => {
        applyPreferredOrientation(mode);
        const next: ReaderSettings = cloneSettings(this.settings);
        next.orientationMode = mode;
        this.updateSettings(next);
      })
  }

  @Builder
  private readerThemeChip(label: string, mode: ReaderThemeMode) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.settings.readerTheme === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.settings.readerTheme === mode ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.settings.readerTheme === mode ? $r('sys.color.brand') : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .borderRadius(12)
      .onClick(() => {
        const next: ReaderSettings = cloneSettings(this.settings);
        next.readerTheme = mode;
        this.updateSettings(next);
      })
  }

  build() {
    Column() {
      List({ scroller: this.scroller, space: 14 }) {
        ListItem() {
          Column({ space: 12 }) {
            Text(L('外观与阅读主题', this.appLang))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_secondary'))
              .width('100%')

            Column({ space: 14 }) {
              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Text(L('应用语言', this.appLang))
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_primary'))
                  Text(L('默认跟随设备系统语言，切换后立即生效', this.appLang))
                    .fontSize(12)
                    .fontColor($r('sys.color.font_tertiary'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Text(this.getCurrentLanguageLabel())
                  .fontSize(13)
                  .fontColor($r('sys.color.font_secondary'))
                  .maxLines(1)

                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(16)
                  .fontColor([$r('sys.color.icon_secondary')])
              }
              .width('100%')
              .onClick(() => {
                this.showLangSheet = true;
              })

              Divider().color($r('sys.color.comp_divider'))

              Column({ space: 8 }) {
                Text(L('应用主题模式', this.appLang))
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Row({ space: 8 }) {
                  this.themeChip(L('跟随系统', this.appLang), 'system')
                  this.themeChip(L('浅色模式', this.appLang), 'light')
                  this.themeChip(L('深色模式', this.appLang), 'dark')
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)

              Divider().color($r('sys.color.comp_divider'))

              Column({ space: 8 }) {
                Text(L('屏幕旋转模式', this.appLang))
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Text(L('开启「陀螺仪自动」后，无论控制中心是否锁定竖屏都会随握持方向旋转', this.appLang))
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
                Row({ space: 8 }) {
                  this.orientationChip(L('陀螺仪自动', this.appLang), 'sensor')
                  this.orientationChip(L('跟随系统', this.appLang), 'system')
                  this.orientationChip(L('锁定竖屏', this.appLang), 'portrait')
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)

              Divider().color($r('sys.color.comp_divider'))

              Column({ space: 8 }) {
                Text(L('默认阅读背景配色', this.appLang))
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Row({ space: 8 }) {
                  this.readerThemeChip(L('跟随系统', this.appLang), 'auto')
                  this.readerThemeChip(L('暖纸感', this.appLang), 'paper')
                  this.readerThemeChip(L('护眼绿', this.appLang), 'green')
                  this.readerThemeChip(L('OLED纯黑', this.appLang), 'oled')
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
            .padding(16)
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .borderRadius(20)
          }
          .width('100%')
          .constraintSize({ maxWidth: 720 })
          .padding({ top: HDS_TITLE_BAR_HEIGHT_VP + this.topAvoidVp + 6 })
        }

        ListItem() {
          Column({ space: 10 }) {
            Text(L('GitHub 同步默认策略', this.appLang))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_secondary'))
              .width('100%')

            Column({ space: 14 }) {
              Row() {
                Column({ space: 2 }) {
                  Text(L('全局仅 Wi-Fi 自动同步', this.appLang))
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_primary'))
                  Text(L('移动数据下自动跳过后台/前台定期检测', this.appLang))
                    .fontSize(12)
                    .fontColor($r('sys.color.font_tertiary'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Toggle({ type: ToggleType.Switch, isOn: this.settings.globalWifiOnly })
                  .onChange((val: boolean) => {
                    const next: ReaderSettings = cloneSettings(this.settings);
                    next.globalWifiOnly = val;
                    this.updateSettings(next);
                  })
              }
              .width('100%')

              Divider().color($r('sys.color.comp_divider'))

              Column({ space: 8 }) {
                Text(L('默认下载加速镜像前缀 (公开库)', this.appLang))
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Row({ space: 8 }) {
                  TextInput({ placeholder: L('留空直连 GitHub，如 https://ghfast.top/', this.appLang), text: this.mirrorDraft })
                    .layoutWeight(1)
                    .onChange((val: string) => {
                      this.mirrorDraft = val;
                    })
                  Button(L('应用', this.appLang))
                    .height(38)
                    .backgroundColor($r('sys.color.brand'))
                    .fontColor($r('sys.color.font_on_primary'))
                    .onClick(() => {
                      const next: ReaderSettings = cloneSettings(this.settings);
                      next.defaultMirrorPrefix = this.mirrorDraft.trim();
                      this.updateSettings(next);
                      showToastMsg(this.getUIContext(), L('默认镜像已保存', this.appLang));
                    })
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
            .padding(16)
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .borderRadius(20)
          }
          .width('100%')
          .constraintSize({ maxWidth: 720 })
        }

        ListItem() {
          Column({ space: 10 }) {
            Text(L('沙箱存储与缓存', this.appLang))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_secondary'))
              .width('100%')

            Column({ space: 12 }) {
              Row() {
                Text(L('已托管文档 / GitHub 仓库', this.appLang))
                  .fontSize(14)
                  .fontColor($r('sys.color.font_primary'))
                Blank()
                Text(Lf('{0} 篇 / {1} 仓', [String(this.stats.docCount), String(this.stats.repoCount)], this.appLang))
                  .fontSize(14)
                  .fontColor($r('sys.color.font_secondary'))
              }.width('100%')

              Row() {
                Text(L('沙箱总占用空间', this.appLang))
                  .fontSize(14)
                  .fontColor($r('sys.color.font_primary'))
                Blank()
                Text(formatBytes(this.stats.totalBytes))
                  .fontSize(14)
                  .fontColor($r('sys.color.font_secondary'))
              }.width('100%')

              Divider().color($r('sys.color.comp_divider'))

              Row({ space: 10 }) {
                Button(L('导出整库备份 (.zip)', this.appLang))
                  .layoutWeight(1)
                  .height(40)
                  .fontSize(13)
                  .backgroundColor($r('sys.color.brand'))
                  .fontColor($r('sys.color.font_on_primary'))
                  .onClick(async () => {
                    try {
                      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
                      const ok: boolean = await BackupService.exportFullBackup(ctx);
                      if (ok) {
                        showToastMsg(this.getUIContext(), L('整库备份已导出（不含私有密码）', this.appLang));
                      }
                    } catch (err) {
                      const msg: string = err instanceof Error ? err.message : L('备份导出失败', this.appLang);
                      showToastMsg(this.getUIContext(), msg);
                    }
                  })

                Button(L('从备份恢复', this.appLang))
                  .layoutWeight(1)
                  .height(40)
                  .fontSize(13)
                  .backgroundColor($r('sys.color.comp_background_tertiary'))
                  .fontColor($r('sys.color.font_emphasize'))
                  .onClick(async () => {
                    try {
                      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
                      const msg: string = await BackupService.importFullBackup(ctx);
                      if (msg.length > 0) {
                        showToastMsg(this.getUIContext(), msg);
                      }
                    } catch (err) {
                      const msg: string = err instanceof Error ? err.message : L('备份恢复失败', this.appLang);
                      showToastMsg(this.getUIContext(), msg);
                    }
                  })
              }
              .width('100%')

              Button(L('清理临时解压缓存', this.appLang))
                .width('100%')
                .height(40)
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .fontColor($r('sys.color.font_emphasize'))
                .onClick(() => {
                  StorageService.getInstance().clearTempCache();
                  showToastMsg(this.getUIContext(), L('临时缓存已清理', this.appLang));
                })
            }
            .padding(16)
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .borderRadius(20)
          }
          .width('100%')
          .constraintSize({ maxWidth: 720 })
        }

        ListItem() {
          Column({ space: 10 }) {
            Text(L('隐私与安全', this.appLang))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_secondary'))
              .width('100%')

            Row() {
              Column({ space: 2 }) {
                Text(L('应用隐私锁（指纹 / 人脸 / 密码）', this.appLang))
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Text(L('冷启动或退至后台超过 15 秒后需验证身份解锁', this.appLang))
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.settings.appLockEnabled ?? false })
                .enabled(!this.togglingLock)
                .onChange((val: boolean) => {
                  this.handleToggleAppLock(val);
                })
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .borderRadius(20)
          }
          .width('100%')
          .constraintSize({ maxWidth: 720 })
        }

        ListItem() {
          Column({ space: 4 }) {
            Text(L('MD云阅读 · HarmonyOS HDS Markdown 阅读器', this.appLang))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_primary'))
            Text(Lf('版本 {0} · 多语言适配、边界回弹动效与划词高亮避让', ['1.9.0'], this.appLang))
              .fontSize(12)
              .fontColor($r('sys.color.font_tertiary'))
          }
          .width('100%')
          .constraintSize({ maxWidth: 720 })
          .padding(16)
          .alignItems(HorizontalAlign.Start)
          .backgroundColor($r('sys.color.comp_background_list_card'))
          .borderRadius(20)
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
      .backgroundColor($r('sys.color.background_secondary'))
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.showLangSheet, this.langSheetBuilder(), {
      height: SheetSize.LARGE,
      dragBar: true,
      showClose: false,
      backgroundColor: $r('sys.color.background_secondary'),
      onDisappear: () => {
        this.showLangSheet = false;
      }
    })
  }
}
