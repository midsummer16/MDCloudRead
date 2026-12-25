import { GitProviderType, ParsedGitHubRepo, RepoConfig, RepoIndexMode, ResolvedLanguage } from '../models/Models';
import { GitHubSyncService } from '../services/GitHubSyncService';
import { L } from '../services/I18n';
import { normalizeSafeRelPath } from '../services/SecurityUtil';
import { StorageService } from '../services/StorageService';
import { TokenVaultService } from '../services/TokenVaultService';
import { showToastMsg } from './ThemeHelper';

@Component
export struct RepoFormSheet {
  editRepo?: RepoConfig;
  initialRepoUrl?: string;
  onSaved: (repo: RepoConfig, isNew: boolean) => void = () => {};
  onCancel: () => void = () => {};

  @State provider: GitProviderType = 'github';
  @State baseUrlInput: string = '';
  @State repoUrlInput: string = '';
  @State branchInput: string = 'main';
  @State subPathInput: string = '';
  @State displayNameInput: string = '';
  @State isPrivate: boolean = false;
  @State patInput: string = '';
  @State mirrorInput: string = '';
  @State autoSync: boolean = true;
  @State intervalMinutes: number = 120;
  @State wifiOnly: boolean = true;
  @State indexMode: RepoIndexMode = 'docs';
  @State saving: boolean = false;
  @StorageProp('leftAvoidVp') leftAvoidVp: number = 0;
  @StorageProp('rightAvoidVp') rightAvoidVp: number = 0;
  @StorageProp('appLang') appLang: ResolvedLanguage = 'zh-Hans';
  @StorageProp('appAccent') appAccent: string = '#0A59F7';
  @StorageProp('appAccentText') appAccentText: string = '#0A59F7';

  aboutToAppear(): void {
    if (this.editRepo) {
      this.provider = this.editRepo.provider ?? 'github';
      this.baseUrlInput = this.editRepo.baseUrl ?? '';
      this.repoUrlInput = `${this.editRepo.owner}/${this.editRepo.repo}`;
      this.branchInput = this.editRepo.branch;
      this.subPathInput = this.editRepo.subPath;
      this.displayNameInput = this.editRepo.name;
      this.isPrivate = this.editRepo.isPrivate;
      this.mirrorInput = this.editRepo.mirrorPrefix;
      this.autoSync = this.editRepo.autoSync;
      this.intervalMinutes = this.editRepo.syncIntervalMinutes;
      this.wifiOnly = this.editRepo.wifiOnly;
      this.indexMode = this.editRepo.indexMode ?? 'docs';
    } else {
      this.mirrorInput = StorageService.getInstance().getSettings().defaultMirrorPrefix;
      const prefill: string = (this.initialRepoUrl ?? '').trim();
      if (prefill.length > 0) {
        this.repoUrlInput = prefill;
        const parsed: ParsedGitHubRepo | null = GitHubSyncService.parseRepoInput(prefill, this.provider);
        if (parsed && parsed.provider) {
          this.provider = parsed.provider;
        }
      }
    }
  }

  private async handleSave(): Promise<void> {
    const parsed: ParsedGitHubRepo | null = GitHubSyncService.parseRepoInput(this.repoUrlInput, this.provider);
    if (!parsed) {
      showToastMsg(this.getUIContext(), L('请输入有效的仓库地址或 owner/repo', this.appLang));
      return;
    }
    const rawSub: string = this.subPathInput.trim();
    const cleanSub: string = rawSub.length > 0 ? normalizeSafeRelPath(rawSub) : '';
    if (rawSub.length > 0 && cleanSub.length === 0) {
      showToastMsg(this.getUIContext(), L('子目录路径不合法，禁止包含 .. 或绝对路径', this.appLang));
      return;
    }
    const finalProvider: GitProviderType = parsed.provider ?? this.provider;
    const finalBaseUrl: string = this.baseUrlInput.trim().length > 0 ? this.baseUrlInput.trim() : (parsed.baseUrl ?? '');
    this.saving = true;
    try {
      const isNew: boolean = this.editRepo === undefined;
      const latest: RepoConfig | undefined = this.editRepo
        ? (StorageService.getInstance().getRepoById(this.editRepo.id) ?? this.editRepo)
        : undefined;
      const repoId: string = latest ? latest.id : `repo_${Date.now()}`;
      const cleanName: string = this.displayNameInput.trim().length > 0
        ? this.displayNameInput.trim()
        : `${parsed.owner}/${parsed.repo}`;
      const nextBranch: string = this.branchInput.trim() || 'main';
      const syncSourceChanged: boolean = latest !== undefined && (
        latest.owner !== parsed.owner ||
        latest.repo !== parsed.repo ||
        latest.branch !== nextBranch ||
        latest.subPath !== cleanSub ||
        (latest.indexMode ?? 'docs') !== this.indexMode ||
        (latest.provider ?? 'github') !== finalProvider ||
        (latest.baseUrl ?? '') !== finalBaseUrl
      );

      const nextRepo: RepoConfig = {
        id: repoId,
        name: cleanName,
        owner: parsed.owner,
        repo: parsed.repo,
        branch: nextBranch,
        subPath: cleanSub,
        isPrivate: this.isPrivate,
        mirrorPrefix: this.mirrorInput.trim(),
        autoSync: this.autoSync,
        syncIntervalMinutes: this.intervalMinutes,
        wifiOnly: this.wifiOnly,
        lastCommitSha: (latest && !syncSourceChanged) ? latest.lastCommitSha : '',
        lastEtag: (latest && !syncSourceChanged) ? latest.lastEtag : '',
        lastSyncAt: latest ? latest.lastSyncAt : 0,
        docCount: latest ? latest.docCount : 0,
        hasUnreadUpdate: latest ? latest.hasUnreadUpdate : false,
        lastError: '',
        indexMode: this.indexMode,
        provider: finalProvider,
        baseUrl: finalBaseUrl
      };

      if (this.isPrivate) {
        if (this.patInput.trim().length > 0) {
          await TokenVaultService.saveToken(repoId, this.patInput.trim());
        } else if (isNew) {
          showToastMsg(this.getUIContext(), L('私有仓库请填写 GitHub PAT 令牌', this.appLang));
          this.saving = false;
          return;
        }
      } else {
        await TokenVaultService.removeToken(repoId);
      }

      StorageService.getInstance().saveRepo(nextRepo);
      this.onSaved(nextRepo, isNew);
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : L('保存失败', this.appLang);
      showToastMsg(this.getUIContext(), msg);
    } finally {
      this.saving = false;
    }
  }

  @Builder
  private providerChip(label: string, p: GitProviderType) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.provider === p ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.provider === p ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.provider === p ? this.appAccent : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(12)
      .onClick(() => {
        this.provider = p;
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
  private mirrorPresetChip(labelKey: string, prefix: string) {
    Text(prefix.length === 0 ? L(labelKey, this.appLang) : labelKey)
      .fontSize(12)
      .fontColor(this.mirrorInput === prefix ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.mirrorInput === prefix ? this.appAccent : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(12)
      .onClick(() => {
        this.mirrorInput = prefix;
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
        Text(L(this.editRepo ? '编辑 Git 仓库' : '添加 Git 仓库', this.appLang))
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
            Text(L('仓库平台', this.appLang))
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            Row({ space: 8 }) {
              this.providerChip('GitHub', 'github')
              this.providerChip('Gitee', 'gitee')
              this.providerChip('GitLab', 'gitlab')
              this.providerChip('Gitea', 'gitea')
            }

            if (this.provider === 'gitlab' || this.provider === 'gitea') {
              Text(L('实例地址 (可选，自建平台填写)', this.appLang))
                .fontSize(13)
                .fontColor($r('sys.color.font_secondary'))
              TextInput({
                placeholder: this.provider === 'gitlab' ? L('默认 https://gitlab.com', this.appLang) : L('默认 https://gitea.com', this.appLang),
                text: this.baseUrlInput
              })
                .onChange((val: string) => {
                  this.baseUrlInput = val;
                })
            }

            Text(L('仓库地址或 owner/repo *', this.appLang))
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            TextInput({ placeholder: L('例如: https://gitee.com/owner/repo 或 owner/repo', this.appLang), text: this.repoUrlInput })
              .onChange((val: string) => {
                this.repoUrlInput = val;
                const autoParsed: ParsedGitHubRepo | null = GitHubSyncService.parseRepoInput(val, this.provider);
                if (autoParsed && autoParsed.provider) {
                  this.provider = autoParsed.provider;
                }
                if (autoParsed && autoParsed.baseUrl && autoParsed.baseUrl.length > 0 && this.baseUrlInput.length === 0) {
                  this.baseUrlInput = autoParsed.baseUrl;
                }
              })

            Row({ space: 10 }) {
              Column({ space: 6 }) {
                Text(L('分支', this.appLang))
                  .fontSize(13)
                  .fontColor($r('sys.color.font_secondary'))
                TextInput({ placeholder: 'main', text: this.branchInput })
                  .onChange((val: string) => {
                    this.branchInput = val;
                  })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Column({ space: 6 }) {
                Text(L('子目录 (可选)', this.appLang))
                  .fontSize(13)
                  .fontColor($r('sys.color.font_secondary'))
                TextInput({ placeholder: L('如 docs', this.appLang), text: this.subPathInput })
                  .onChange((val: string) => {
                    this.subPathInput = val;
                  })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }

            Text(L('展示名称 (可选)', this.appLang))
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            TextInput({ placeholder: L('默认使用 owner/repo', this.appLang), text: this.displayNameInput })
              .onChange((val: string) => {
                this.displayNameInput = val;
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(16)
          .backgroundColor($r('sys.color.comp_background_list_card'))
          .borderRadius(20)

          Column({ space: 10 }) {
            Row() {
              Column({ space: 2 }) {
                Text(L('私有仓库鉴权 (AssetStore 加密)', this.appLang))
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Text(L('PAT 令牌仅存于鸿蒙系统密钥库，不写入配置文件', this.appLang))
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              Toggle({ type: ToggleType.Switch, isOn: this.isPrivate })
                .selectedColor(this.appAccent)
                .onChange((val: boolean) => {
                  this.isPrivate = val;
                })
            }
            .width('100%')

            if (this.isPrivate) {
              TextInput({
                placeholder: this.editRepo?.isPrivate ? L('已安全托管，留空则保持原 Token', this.appLang) : L('输入 github_pat_... 或 ghp_...', this.appLang),
                text: this.patInput
              })
                .type(InputType.Password)
                .onChange((val: string) => {
                  this.patInput = val;
                })
            }

            if (this.provider === 'github') {
              Divider().color($r('sys.color.comp_divider'))

              Text(L('下载加速镜像前缀 (仅 GitHub 公开库生效)', this.appLang))
                .fontSize(13)
                .fontColor($r('sys.color.font_secondary'))
              TextInput({ placeholder: L('留空直连 GitHub，例如 https://ghfast.top/', this.appLang), text: this.mirrorInput })
                .onChange((val: string) => {
                  this.mirrorInput = val;
                })
              Row({ space: 8 }) {
                this.mirrorPresetChip('直连 GitHub', '')
                this.mirrorPresetChip('ghfast.top', 'https://ghfast.top/')
                this.mirrorPresetChip('gh-proxy.com', 'https://gh-proxy.com/')
              }
            }

            Divider().color($r('sys.color.comp_divider'))

            Text(L('仓库索引范围', this.appLang))
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            Text(L('默认仅索引 MD / SVG / PDF / TXT / CSV / HTML，避免代码库污染书架', this.appLang))
              .fontSize(11)
              .fontColor($r('sys.color.font_tertiary'))
            Row({ space: 8 }) {
              this.indexModeChip('文档与图纸', 'docs')
              this.indexModeChip('含源代码与配置', 'all')
            }
            .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(16)
          .backgroundColor($r('sys.color.comp_background_list_card'))
          .borderRadius(20)

          Column({ space: 10 }) {
            Row() {
              Column({ space: 2 }) {
                Text(L('自动拉取更新', this.appLang))
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Text(L('打开或切回应用时按冷却间隔检测新提交', this.appLang))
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
              Text(L('检测间隔', this.appLang))
                .fontSize(13)
                .fontColor($r('sys.color.font_secondary'))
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
