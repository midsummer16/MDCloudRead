import { common } from '@kit.AbilityKit';
import { OrientationModeSetting, ReaderSettings, StorageStats, ThemeModeSetting } from '../models/Models';
import { BackupService } from '../services/BackupService';
import { StorageService } from '../services/StorageService';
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

  @State settings: ReaderSettings = StorageService.getInstance().getSettings();
  @State stats: StorageStats = StorageService.getInstance().getStorageStats();
  @State mirrorDraft: string = '';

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
        this.updateSettings({
          themeMode: mode,
          readerTheme: this.settings.readerTheme,
          fontSize: this.settings.fontSize,
          lineHeight: this.settings.lineHeight,
          marginX: this.settings.marginX,
          globalWifiOnly: this.settings.globalWifiOnly,
          defaultMirrorPrefix: this.settings.defaultMirrorPrefix,
          keepScreenOn: this.settings.keepScreenOn,
          orientationMode: this.settings.orientationMode
        });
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
        this.updateSettings({
          themeMode: this.settings.themeMode,
          readerTheme: this.settings.readerTheme,
          fontSize: this.settings.fontSize,
          lineHeight: this.settings.lineHeight,
          marginX: this.settings.marginX,
          globalWifiOnly: this.settings.globalWifiOnly,
          defaultMirrorPrefix: this.settings.defaultMirrorPrefix,
          keepScreenOn: this.settings.keepScreenOn,
          orientationMode: mode
        });
      })
  }

  build() {
    List({ scroller: this.scroller, space: 14 }) {
      ListItem() {
        Column({ space: 12 }) {
          Text('外观与阅读主题')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_secondary'))
            .width('100%')

          Column({ space: 14 }) {
            Column({ space: 8 }) {
              Text('应用主题模式')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_primary'))
              Row({ space: 8 }) {
                this.themeChip('跟随系统', 'system')
                this.themeChip('浅色模式', 'light')
                this.themeChip('深色模式', 'dark')
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)

            Divider().color($r('sys.color.comp_divider'))

            Column({ space: 8 }) {
              Text('屏幕旋转模式')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_primary'))
              Text('开启「陀螺仪自动」后，无论控制中心是否锁定竖屏都会随握持方向旋转')
                .fontSize(12)
                .fontColor($r('sys.color.font_tertiary'))
              Row({ space: 8 }) {
                this.orientationChip('陀螺仪自动', 'sensor')
                this.orientationChip('跟随系统', 'system')
                this.orientationChip('锁定竖屏', 'portrait')
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)

            Divider().color($r('sys.color.comp_divider'))

            Row() {
              Column({ space: 2 }) {
                Text('默认使用护眼纸感阅读背景')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Text('开启后阅读器优先采用暖色纸感底色')
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.settings.readerTheme === 'paper' })
                .onChange((val: boolean) => {
                  this.updateSettings({
                    themeMode: this.settings.themeMode,
                    readerTheme: val ? 'paper' : 'auto',
                    fontSize: this.settings.fontSize,
                    lineHeight: this.settings.lineHeight,
                    marginX: this.settings.marginX,
                    globalWifiOnly: this.settings.globalWifiOnly,
                    defaultMirrorPrefix: this.settings.defaultMirrorPrefix,
                    keepScreenOn: this.settings.keepScreenOn,
                    orientationMode: this.settings.orientationMode
                  });
                })
            }
            .width('100%')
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
          Text('GitHub 同步默认策略')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_secondary'))
            .width('100%')

          Column({ space: 14 }) {
            Row() {
              Column({ space: 2 }) {
                Text('全局仅 Wi-Fi 自动同步')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Text('移动数据下自动跳过后台/前台定期检测')
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.settings.globalWifiOnly })
                .onChange((val: boolean) => {
                  this.updateSettings({
                    themeMode: this.settings.themeMode,
                    readerTheme: this.settings.readerTheme,
                    fontSize: this.settings.fontSize,
                    lineHeight: this.settings.lineHeight,
                    marginX: this.settings.marginX,
                    globalWifiOnly: val,
                    defaultMirrorPrefix: this.settings.defaultMirrorPrefix,
                    keepScreenOn: this.settings.keepScreenOn,
                    orientationMode: this.settings.orientationMode
                  });
                })
            }
            .width('100%')

            Divider().color($r('sys.color.comp_divider'))

            Column({ space: 8 }) {
              Text('默认下载加速镜像前缀 (公开库)')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_primary'))
              Row({ space: 8 }) {
                TextInput({ placeholder: '留空直连 GitHub，如 https://ghfast.top/', text: this.mirrorDraft })
                  .layoutWeight(1)
                  .onChange((val: string) => {
                    this.mirrorDraft = val;
                  })
                Button('应用')
                  .height(38)
                  .backgroundColor($r('sys.color.brand'))
                  .fontColor($r('sys.color.font_on_primary'))
                  .onClick(() => {
                    this.updateSettings({
                      themeMode: this.settings.themeMode,
                      readerTheme: this.settings.readerTheme,
                      fontSize: this.settings.fontSize,
                      lineHeight: this.settings.lineHeight,
                      marginX: this.settings.marginX,
                      globalWifiOnly: this.settings.globalWifiOnly,
                      defaultMirrorPrefix: this.mirrorDraft.trim(),
                      keepScreenOn: this.settings.keepScreenOn,
                      orientationMode: this.settings.orientationMode
                    });
                    showToastMsg(this.getUIContext(), '默认镜像已保存');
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
          Text('沙箱存储与缓存')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_secondary'))
            .width('100%')

          Column({ space: 12 }) {
            Row() {
              Text('已托管文档 / GitHub 仓库')
                .fontSize(14)
                .fontColor($r('sys.color.font_primary'))
              Blank()
              Text(`${this.stats.docCount} 篇 / ${this.stats.repoCount} 仓`)
                .fontSize(14)
                .fontColor($r('sys.color.font_secondary'))
            }.width('100%')

            Row() {
              Text('沙箱总占用空间')
                .fontSize(14)
                .fontColor($r('sys.color.font_primary'))
              Blank()
              Text(formatBytes(this.stats.totalBytes))
                .fontSize(14)
                .fontColor($r('sys.color.font_secondary'))
            }.width('100%')

            Divider().color($r('sys.color.comp_divider'))

            Row({ space: 10 }) {
              Button('导出整库备份 (.zip)')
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
                      showToastMsg(this.getUIContext(), '整库备份已导出（不含私有密码）');
                    }
                  } catch (err) {
                    const msg: string = err instanceof Error ? err.message : '备份导出失败';
                    showToastMsg(this.getUIContext(), msg);
                  }
                })

              Button('从备份恢复')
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
                    const msg: string = err instanceof Error ? err.message : '备份恢复失败';
                    showToastMsg(this.getUIContext(), msg);
                  }
                })
            }
            .width('100%')

            Button('清理临时解压缓存')
              .width('100%')
              .height(40)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .fontColor($r('sys.color.font_emphasize'))
              .onClick(() => {
                StorageService.getInstance().clearTempCache();
                showToastMsg(this.getUIContext(), '临时缓存已清理');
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
        Column({ space: 4 }) {
          Text('MD云阅读 · HarmonyOS HDS Markdown 阅读器')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_primary'))
          Text('版本 1.5.0 · 统一书架 / WebDAV 双向 / 多 Git 源 / 网页剪藏 / 整库备份')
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
    .edgeEffect(EdgeEffect.Spring)
  }
}
