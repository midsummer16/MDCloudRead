import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { L } from './I18n';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadTtsSess';

export interface TtsSessionCallbacks {
  onPlay: () => void;
  onPause: () => void;
  onStop: () => void;
  onNext: () => void;
  onPrev: () => void;
  onSetSpeed?: (speed: number) => void;
}

export class TtsSessionManager {
  private session: avSession.AVSession | undefined = undefined;
  private abilityCtx: common.UIAbilityContext | undefined = undefined;
  private bgActive: boolean = false;
  private opGen: number = 0;

  async startSession(ctx: common.UIAbilityContext, title: string, callbacks: TtsSessionCallbacks): Promise<void> {
    const myGen: number = ++this.opGen;
    await this.teardownSession();
    if (this.opGen !== myGen) {
      return;
    }
    this.abilityCtx = ctx;
    let createdSess: avSession.AVSession | undefined = undefined;
    try {
      const sess: avSession.AVSession = await avSession.createAVSession(ctx, 'CloudReadTts', 'audio');
      createdSess = sess;
      if (this.opGen !== myGen) {
        await this.destroySessionSafe(sess);
        return;
      }
      this.session = sess;
      const meta: avSession.AVMetadata = {
        assetId: 'cloudread_tts',
        title: title.length > 0 ? title : L('MD云阅读'),
        artist: L('MD云阅读 · 离线朗读')
      };
      await sess.setAVMetadata(meta);
      sess.on('play', () => {
        callbacks.onPlay();
      });
      sess.on('pause', () => {
        callbacks.onPause();
      });
      sess.on('stop', () => {
        callbacks.onStop();
      });
      sess.on('playNext', () => {
        callbacks.onNext();
      });
      sess.on('playPrevious', () => {
        callbacks.onPrev();
      });
      if (callbacks.onSetSpeed) {
        sess.on('setSpeed', (speed: number) => {
          callbacks.onSetSpeed?.(speed);
        });
      }
      await sess.activate();
      if (this.opGen !== myGen) {
        await this.teardownSession();
        return;
      }
      if (deviceInfo.apiAvailable('26.0.0')) {
        try {
          sess.setSupportedPlaySpeeds([0.75, 1.0, 1.25, 1.5, 2.0]).catch(() => {
            // ignore unsupported play speeds error
          });
        } catch {
          // ignore
        }
      }
      await sess.setAVPlaybackState({
        state: avSession.PlaybackState.PLAYBACK_STATE_PLAY,
        speed: 1.0
      });
    } catch (err) {
      if (createdSess && this.session === createdSess) {
        this.session = undefined;
      }
      if (createdSess) {
        await this.destroySessionSafe(createdSess);
      }
      hilog.warn(DOMAIN, TAG, 'start AVSession failed: %{public}s', JSON.stringify(err));
    }

    if (this.opGen !== myGen) {
      return;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: ctx.abilityInfo.bundleName,
            abilityName: ctx.abilityInfo.name
          }
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      if (this.opGen !== myGen) {
        return;
      }
      await backgroundTaskManager.startBackgroundRunning(
        ctx,
        backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK,
        agent
      );
      this.bgActive = true;
      if (this.opGen !== myGen) {
        this.bgActive = false;
        try {
          await backgroundTaskManager.stopBackgroundRunning(ctx);
        } catch {
          // ignore superseded stop error
        }
      }
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'startBackgroundRunning failed: %{public}s', JSON.stringify(err));
    }
  }

  updatePlaybackState(isPlaying: boolean, isPaused: boolean, speed: number): void {
    if (!this.session) {
      return;
    }
    const state: avSession.PlaybackState = isPlaying
      ? avSession.PlaybackState.PLAYBACK_STATE_PLAY
      : (isPaused ? avSession.PlaybackState.PLAYBACK_STATE_PAUSE : avSession.PlaybackState.PLAYBACK_STATE_STOP);
    this.session.setAVPlaybackState({
      state: state,
      speed: speed
    }).catch(() => {
      // ignore transient state update failures
    });
  }

  async stopSession(): Promise<void> {
    this.opGen += 1;
    await this.teardownSession();
  }

  private async destroySessionSafe(sess: avSession.AVSession): Promise<void> {
    try {
      await sess.setAVPlaybackState({
        state: avSession.PlaybackState.PLAYBACK_STATE_STOP
      });
    } catch {
      // ignore
    }
    try {
      sess.off('play');
      sess.off('pause');
      sess.off('stop');
      sess.off('playNext');
      sess.off('playPrevious');
      sess.off('setSpeed');
    } catch {
      // ignore
    }
    try {
      await sess.deactivate();
    } catch {
      // ignore
    }
    try {
      await sess.destroy();
    } catch {
      // ignore
    }
  }

  private async teardownSession(): Promise<void> {
    const sess: avSession.AVSession | undefined = this.session;
    this.session = undefined;
    if (sess) {
      await this.destroySessionSafe(sess);
    }

    if (this.bgActive && this.abilityCtx) {
      const ctx: common.UIAbilityContext = this.abilityCtx;
      this.bgActive = false;
      try {
        await backgroundTaskManager.stopBackgroundRunning(ctx);
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'stopBackgroundRunning failed: %{public}s', JSON.stringify(err));
      }
    }
  }
}
