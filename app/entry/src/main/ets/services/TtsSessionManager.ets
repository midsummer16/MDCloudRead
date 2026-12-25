import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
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
}

export class TtsSessionManager {
  private session: avSession.AVSession | undefined = undefined;
  private abilityCtx: common.UIAbilityContext | undefined = undefined;
  private bgActive: boolean = false;

  async startSession(ctx: common.UIAbilityContext, title: string, callbacks: TtsSessionCallbacks): Promise<void> {
    await this.stopSession();
    this.abilityCtx = ctx;
    try {
      const sess: avSession.AVSession = await avSession.createAVSession(ctx, 'CloudReadTts', 'audio');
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
      await sess.activate();
      await sess.setAVPlaybackState({
        state: avSession.PlaybackState.PLAYBACK_STATE_PLAY,
        speed: 1.0
      });
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'start AVSession failed: %{public}s', JSON.stringify(err));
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
      await backgroundTaskManager.startBackgroundRunning(
        ctx,
        backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK,
        agent
      );
      this.bgActive = true;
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
    const sess: avSession.AVSession | undefined = this.session;
    this.session = undefined;
    if (sess) {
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
