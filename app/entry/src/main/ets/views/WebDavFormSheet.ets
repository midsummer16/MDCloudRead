import { RepoIndexMode, ResolvedLanguage, SyncResult, WebDavConfig } from '../models/Models';
import { L } from '../services/I18n';
import { StorageService } from '../services/StorageService';
import { TokenVaultService } from '../services/TokenVaultService';
import { WebDavSyncService } from '../services/WebDavSyncService';
import { confirmActionDialog, showToastMsg } from './ThemeHelper';

@Component
export struct WebDavFormSheet {
  editConfig?: WebDavConfig;
  onSaved: (cfg: WebDavConfig, isNew: boolean) => void = () => {};
  onCancel: () => void = () => {};

  @State nameInput: string = '';
  @State serverUrlInput: string = '';
  @State remotePathInput: string = '/';
  @State usernameInput: string = '';
  @State passwordInput: string = '';
  @State indexMode: RepoIndexMode = 'docs';
  @State autoSync: boolean = true;
  @State intervalMinutes: number = 120;
  @State wifiOnly: boolean = true;
  @State testing: boolean = false;
  @State saving: boolean = false;
  @State testResultMsg: string = '';
  @State testOk: boolean = false;

  @StorageProp('leftAvoidVp') leftAvoidVp: number = 0;
  @StorageProp('rightAvoidVp') rightAvoidVp: number = 0;
  @StorageProp('appLang') appLang: ResolvedLanguage = 'zh-Hans';
  @StorageProp('appAccent') appAccent: string = '#0A59F7';
  @StorageProp('appAccentText') appAccentText: string = '#0A59F7';

  aboutToAppear(): void {
    if (this.editConfig) {
      this.nameInput = this.editConfig.name;
      this.serverUrlInput = this.editConfig.serverUrl;
      this.remotePathInput = this.editConfig.remotePath || '/';
      this.usernameInput = this.editConfig.username;
      this.indexMode = this.editConfig.indexMode ?? 'docs';
      this.autoSync = this.editConfig.autoSync;
      this.intervalMinutes = this.editConfig.syncIntervalMinutes;
      this.wifiOnly = this.editConfig.wifiOnly;
    }
  }

  private buildDraftConfig(id: string): WebDavConfig {
    const cleanServer: string = this.serverUrlInput.trim().replace(/\/+$/, '');
    const cleanPathRaw: string = this.remotePathInput.trim();
    const cleanPath: string = cleanPathRaw.length === 0 ? '/' : (cleanPathRaw.startsWith('/') ? cleanPathRaw : `/${cleanPathRaw}`);
    const fallbackName: string = cleanServer.replace(/^https?:\/\//i, '').split('/')[0] || L('WebDAV 网盘', this.appLang);
    const latest: WebDavConfig | undefined = this.editConfig
      ? (StorageService.getInstance().getWebDavById(this.editConfig.id) ?? this.editConfig)
      : undefined;
    return {
      id: id,
      name: this.nameInput.trim().length > 0 ? this.nameInput.trim() : fallbackName,
      serverUrl: cleanServer,
      remotePath: cleanPath,
      username: this.usernameInput.trim(),
      autoSync: this.autoSync,
      syncIntervalMinutes: this.intervalMinutes,
      wifiOnly: this.wifiOnly,
      indexMode: this.indexMode,
      lastSyncAt: latest ? latest.lastSyncAt : 0,
      docCount: latest ? latest.docCount : 0,
      hasUnreadUpdate: latest ? latest.hasUnreadUpdate : false,
      lastError: ''
    };
  }

  private async handleTest(): Promise<void> {
    if (!this.serverUrlInput.trim()) {
      showToastMsg(this.getUIContext(), L('请先输入服务器地址', this.appLang));
      return;
    }
    const cleanServer: string = this.serverUrlInput.trim();
    if (/^http:\/\//i.test(cleanServer)) {
      const proceed: boolean = await confirmActionDialog(
        this.getUIContext(),
        L('明文 HTTP 安全风险提示', this.appLang),
        L('WebDAV 使用 Basic 认证，HTTP 连接会以明文传输用户名和密码（可被同网络窃听）。建议改用 https://，仅在可信局域网 NAS 环境下继续。', this.appLang),
        L('仍要连接', this.appLang),
        L('取消', this.appLang),
        '#E84026'
      );
      if (!proceed) {
        return;
      }
    }
    this.testing = true;
    this.testResultMsg = '';
    try {
      const draft: WebDavConfig = this.buildDraftConfig(this.editConfig ? this.editConfig.id : 'test_tmp');
      let pwd: string = this.passwordInput;
      if (pwd.length === 0 && this.editConfig) {
        pwd = await TokenVaultService.getWebDavPassword(this.editConfig.id);
      }
      const res: SyncResult = await WebDavSyncService.testConnection(draft, pwd);
      this.testOk = res.success;
      this.testResultMsg = res.message;
    } finally {
      this.testing = false;
    }
  }

  private async handleSave(): Promise<void> {
    const cleanServer: string = this.serverUrlInput.trim();
    if (!/^https?:\/\//i.test(cleanServer)) {
      showToastMsg(this.getUIContext(), L('请输入完整的 http:// 或 https:// 服务器地址', this.appLang));
      return;
    }
    if (/^http:\/\//i.test(cleanServer)) {
      const proceed: boolean = await confirmActionDialog(
        this.getUIContext(),
        L('明文 HTTP 安全风险提示', this.appLang),
        L('WebDAV 使用 Basic 认证，HTTP 连接会以明文传输用户名和密码（可被同网络窃听）。建议改用 https://，仅在可信局域网 NAS 环境下继续。', this.appLang),
        L('仍要保存', this.appLang),
        L('取消', this.appLang),
        '#E84026'
      );
      if (!proceed) {
        return;
      }
    }
    this.saving = true;
    try {
      const isNew: boolean = this.editConfig === undefined;
      const cfgId: string = this.editConfig ? this.editConfig.id : `dav_${Date.now()}`;
      const nextCfg: WebDavConfig = this.buildDraftConfig(cfgId);
      if (this.passwordInput.length > 0) {
        await TokenVaultService.saveWebDavPassword(cfgId, this.passwordInput);
      }
      StorageService.getInstance().saveWebDavConfig(nextCfg);
      this.onSaved(nextCfg, isNew);
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : L('保存失败', this.appLang);
      showToastMsg(this.getUIContext(), msg);
    } finally {
      this.saving = false;
    }
  }

  @Builder
  private presetChip(labelKey: string, url: string, path: string) {
    Text(L(labelKey, this.appLang))
      .fontSize(12)
      .fontColor(this.serverUrlInput === url ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.serverUrlInput === url ? this.appAccent : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(12)
      .onClick(() => {
        this.serverUrlInput = url;
        if (path.length > 0) {
          this.remotePathInput = path;
        }
      })
  }

  @Builder
  private indexModeChip(labelKey: string, mode: RepoIndexMode) {
    Text(L(labelKey, this.appLang))
      .fontSize(12)
      .fontWeight(this.indexMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.indexMode === mode ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.indexMode === mode ? this.appAccent : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .borderRadius(12)
      .onClick(() => {
        this.indexMode = mode;
      })
  }

  @Builder
  private intervalChip(labelKey: string, mins: number) {
    Text(L(labelKey, this.appLang))
      .fontSize(13)
      .fontWeight(this.intervalMinutes === mins ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.intervalMinutes === mins ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.intervalMinutes === mins ? this.appAccent : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(14)
      .onClick(() => {
        this.intervalMinutes = mins;
      })
  }

  build() {
    Column() {
      Row() {
        Button(L('取消', this.appLang))
          .buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontColor($r('sys.color.font_secondary'))
          .onClick(() => {
            this.onCancel();
          })
        Text(L(this.editConfig ? '编辑 WebDAV 网盘' : '添加 WebDAV 网盘', this.appLang))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('sys.color.font_primary'))
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
        Button(L(this.saving ? '保存中' : '保存', this.appLang))
          .buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontColor(this.appAccentText)
          .enabled(!this.saving)
          .onClick(() => {
            this.handleSave();
          })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })

      Scroll() {
        Column() {
          Column({ space: 14 }) {
            Column({ space: 8 }) {
              Text(L('服务器地址 *（支持坚果云 / Alist / NAS / Nextcloud）', this.appLang))
                .fontSize(13)
                .fontColor($r('sys.color.font_secondary'))
              TextInput({ placeholder: L('例如: https://dav.jianguoyun.com/dav/', this.appLang), text: this.serverUrlInput })
                .onChange((val: string) => {
                  this.serverUrlInput = val;
                })
              Row({ space: 8 }) {
                this.presetChip('坚果云', 'https://dav.jianguoyun.com/dav/', '/notes')
                this.presetChip('Alist 示例', 'http://192.168.1.2:5244/dav/', '/')
              }

              Row({ space: 10 }) {
                Column({ space: 6 }) {
                  Text(L('远端目录', this.appLang))
                    .fontSize(13)
                    .fontColor($r('sys.color.font_secondary'))
                  TextInput({ placeholder: '/notes', text: this.remotePathInput })
                    .onChange((val: string) => {
                      this.remotePathInput = val;
                    })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Column({ space: 6 }) {
                  Text(L('展示名称', this.appLang))
                    .fontSize(13)
                    .fontColor($r('sys.color.font_secondary'))
                  TextInput({ placeholder: L('如 我的坚果云', this.appLang), text: this.nameInput })
                    .onChange((val: string) => {
                      this.nameInput = val;
                    })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(16)
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .borderRadius(20)

            Column({ space: 10 }) {
              Text(L('账号与密码（AssetStore 硬件加密托管）', this.appLang))
                .fontSize(13)
                .fontColor($r('sys.color.font_secondary'))
              TextInput({ placeholder: L('用户名 / 邮箱', this.appLang), text: this.usernameInput })
                .onChange((val: string) => {
                  this.usernameInput = val;
                })
              TextInput({
                placeholder: this.editConfig ? L('已加密保存，留空则保持原密码', this.appLang) : L('应用专用密码（坚果云请在安全选项生成）', this.appLang),
                text: this.passwordInput
              })
                .type(InputType.Password)
                .onChange((val: string) => {
                  this.passwordInput = val;
                })

              Row({ space: 10 }) {
                Button(L(this.testing ? '测试中...' : '测试连接', this.appLang))
                  .height(34)
                  .fontSize(13)
                  .backgroundColor($r('sys.color.comp_background_tertiary'))
                  .fontColor(this.appAccentText)
                  .enabled(!this.testing)
                  .onClick(() => {
                    this.handleTest();
                  })
                if (this.testResultMsg.length > 0) {
                  Text(this.testResultMsg)
                    .fontSize(12)
                    .fontColor(this.testOk ? $r('sys.color.confirm') : $r('sys.color.alert'))
                    .layoutWeight(1)
                }
              }
              .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(16)
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .borderRadius(20)

            Column({ space: 10 }) {
              Text(L('索引范围', this.appLang))
                .fontSize(13)
                .fontColor($r('sys.color.font_secondary'))
              Row({ space: 8 }) {
                this.indexModeChip('文档与图纸', 'docs')
                this.indexModeChip('含源代码与配置', 'all')
              }

              Divider().color($r('sys.color.comp_divider'))

              Row() {
                Column({ space: 2 }) {
                  Text(L('双向自动同步', this.appLang))
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_primary'))
                  Text(L('拉取远端更新，并自动推送手机端编辑内容', this.appLang))
                    .fontSize(12)
                    .fontColor($r('sys.color.font_tertiary'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Toggle({ type: ToggleType.Switch, isOn: this.autoSync })
                  .selectedColor(this.appAccent)
                  .onChange((val: boolean) => {
                    this.autoSync = val;
                  })
              }
              .width('100%')

              if (this.autoSync) {
                Row({ space: 8 }) {
                  this.intervalChip('30分钟', 30)
                  this.intervalChip('2小时', 120)
                  this.intervalChip('6小时', 360)
                  this.intervalChip('24小时', 1440)
                }

                Row() {
                  Text(L('仅在 Wi-Fi 下自动同步', this.appLang))
                    .fontSize(14)
                    .fontColor($r('sys.color.font_primary'))
                    .layoutWeight(1)
                  Toggle({ type: ToggleType.Switch, isOn: this.wifiOnly })
                    .selectedColor(this.appAccent)
                    .onChange((val: boolean) => {
                      this.wifiOnly = val;
                    })
                }
                .width('100%')
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(16)
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .borderRadius(20)
          }
          .width('100%')
          .constraintSize({ maxWidth: 680 })
          .padding({
            left: Math.max(16, this.leftAvoidVp + 12),
            right: Math.max(16, this.rightAvoidVp + 12),
            bottom: 28
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .layoutWeight(1)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    .direction(this.appLang === 'ar' ? Direction.Rtl : Direction.Ltr)
    .backgroundColor($r('sys.color.background_secondary'))
  }
}
