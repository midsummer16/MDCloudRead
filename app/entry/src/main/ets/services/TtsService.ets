import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { textToSpeech } from '@kit.CoreSpeechKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { L, Lf } from './I18n';
import { TtsSessionManager } from './TtsSessionManager';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadTts';
const SPEED_OPTIONS: Array<number> = [1.0, 1.25, 1.5, 2.0, 0.75];

export interface TtsStatus {
  isPlaying: boolean;
  isPaused: boolean;
  currentIndex: number;
  totalChunks: number;
  speed: number;
}

export class TtsService {
  private engine: textToSpeech.TextToSpeechEngine | undefined = undefined;
  private chunks: Array<string> = [];
  private currentIndex: number = 0;
  private isPlaying: boolean = false;
  private isPaused: boolean = false;
  private nativePaused: boolean = false;
  private speed: number = 1.0;
  private speakToken: number = 0;
  private activeRequestId: string = '';
  private lastError: string = '';
  private statusListener: ((status: TtsStatus) => void) | undefined = undefined;
  private errorListener: ((msg: string) => void) | undefined = undefined;
  private stopListener: (() => void) | undefined = undefined;
  private sessionMgr: TtsSessionManager = new TtsSessionManager();

  setStatusListener(listener: (status: TtsStatus) => void): void {
    this.statusListener = listener;
  }

  setErrorListener(listener: (msg: string) => void): void {
    this.errorListener = listener;
  }

  setStopListener(listener: () => void): void {
    this.stopListener = listener;
  }

  getLastError(): string {
    return this.lastError;
  }

  private notifyStatus(): void {
    this.sessionMgr.updatePlaybackState(this.isPlaying, this.isPaused, this.speed);
    if (this.statusListener) {
      this.statusListener({
        isPlaying: this.isPlaying,
        isPaused: this.isPaused,
        currentIndex: this.currentIndex,
        totalChunks: this.chunks.length,
        speed: this.speed
      });
    }
  }

  static splitToChunks(paragraphs: Array<string>, maxLen: number = 260): Array<string> {
    const out: Array<string> = [];
    for (let i = 0; i < paragraphs.length; i++) {
      const cleaned: string = paragraphs[i].replace(/\s+/g, ' ').trim();
      if (cleaned.length === 0) {
        continue;
      }
      if (cleaned.length <= maxLen) {
        out.push(cleaned);
        continue;
      }
      const sentences: Array<string> = cleaned.split(/(?<=[。！？；.!?;])\s*/);
      let buffer: string = '';
      for (let j = 0; j < sentences.length; j++) {
        const piece: string = sentences[j].trim();
        if (piece.length === 0) {
          continue;
        }
        if (piece.length > maxLen) {
          if (buffer.length > 0) {
            out.push(buffer);
            buffer = '';
          }
          let pos: number = 0;
          while (pos < piece.length) {
            out.push(piece.slice(pos, pos + maxLen));
            pos += maxLen;
          }
        } else if (buffer.length === 0) {
          buffer = piece;
        } else if (buffer.length + 1 + piece.length <= maxLen) {
          buffer = `${buffer} ${piece}`;
        } else {
          out.push(buffer);
          buffer = piece;
        }
      }
      if (buffer.length > 0) {
        out.push(buffer);
      }
    }
    return out;
  }

  static extractPlainParagraphsFromMarkdown(md: string): Array<string> {
    const stripped: string = md
      .replace(/^---[\s\S]*?\n---\s*\n?/, '')
      .replace(/```[\s\S]*?```/g, ' ')
      .replace(/!\[[^\]]*\]\([^)]*\)/g, '')
      .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
      .replace(/[`*_>#~]/g, '');
    const lines: Array<string> = stripped.split(/\r?\n/);
    const out: Array<string> = [];
    for (let i = 0; i < lines.length; i++) {
      const trimmed: string = lines[i].trim();
      if (trimmed.length > 0) {
        out.push(trimmed);
      }
    }
    return out;
  }

  private async ensureEngine(): Promise<textToSpeech.TextToSpeechEngine> {
    if (this.engine) {
      return this.engine;
    }
    const extra: Record<string, Object> = {
      'style': 'interaction-broadcast',
      'locate': 'CN',
      'name': 'CloudReadTts'
    };
    let created: textToSpeech.TextToSpeechEngine | undefined = undefined;
    try {
      const paramsPrimary: textToSpeech.CreateEngineParams = {
        language: 'zh-CN',
        person: 13,
        online: 1,
        extraParams: extra
      };
      created = await textToSpeech.createEngine(paramsPrimary);
    } catch (firstErr) {
      hilog.warn(DOMAIN, TAG, 'createEngine person=13 failed, fallback person=0: %{public}s', JSON.stringify(firstErr));
      const paramsFallback: textToSpeech.CreateEngineParams = {
        language: 'zh-CN',
        person: 0,
        online: 1,
        extraParams: extra
      };
      created = await textToSpeech.createEngine(paramsFallback);
    }

    const listener: textToSpeech.SpeakListener = {
      onStart: (requestId: string, response: textToSpeech.StartResponse) => {
        hilog.debug(DOMAIN, TAG, 'TTS start id=%{public}s rate=%{public}d', requestId, response.sampleRate);
      },
      onComplete: (requestId: string, response: textToSpeech.CompleteResponse) => {
        if (requestId !== this.activeRequestId || !this.isPlaying) {
          return;
        }
        if (response.type !== 1) {
          return;
        }
        if (this.currentIndex + 1 < this.chunks.length) {
          this.currentIndex += 1;
          this.notifyStatus();
          this.speakCurrentChunk();
        } else {
          this.isPlaying = false;
          this.isPaused = false;
          this.nativePaused = false;
          this.currentIndex = 0;
          this.sessionMgr.stopSession().catch(() => {
            // ignore session cleanup error
          });
          this.notifyStatus();
        }
      },
      onStop: (requestId: string, response: textToSpeech.StopResponse) => {
        hilog.debug(DOMAIN, TAG, 'TTS stop id=%{public}s type=%{public}d', requestId, response.type);
      },
      onError: (requestId: string, errorCode: number, errorMessage: string) => {
        hilog.warn(DOMAIN, TAG, 'TTS onError id=%{public}s code=%{public}d msg=%{public}s',
          requestId, errorCode, errorMessage);
        if (requestId === this.activeRequestId) {
          this.isPlaying = false;
          this.isPaused = false;
          this.nativePaused = false;
          this.lastError = `${errorCode}: ${errorMessage}`;
          this.notifyStatus();
          if (this.errorListener) {
            this.errorListener(Lf('语音朗读异常 ({0}): {1}', [String(errorCode), errorMessage]));
          }
        }
      }
    };
    created.setListener(listener);
    this.engine = created;
    return created;
  }

  private speakCurrentChunk(): void {
    if (!this.engine || !this.isPlaying) {
      return;
    }
    if (this.currentIndex < 0 || this.currentIndex >= this.chunks.length) {
      this.isPlaying = false;
      this.isPaused = false;
      this.notifyStatus();
      return;
    }
    this.speakToken += 1;
    const reqId: string = `cr${this.speakToken}`;
    this.activeRequestId = reqId;
    const textChunk: string = this.chunks[this.currentIndex];
    const speakExtra: Record<string, Object> = {
      'queueMode': 0,
      'speed': this.speed,
      'volume': 1,
      'pitch': 1.0,
      'languageContext': 'zh-CN',
      'audioType': 'pcm',
      'soundChannel': 1,
      'playType': 1
    };
    const speakParams: textToSpeech.SpeakParams = {
      requestId: reqId,
      extraParams: speakExtra
    };
    try {
      this.engine.speak(textChunk, speakParams);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'engine.speak failed: %{public}s', JSON.stringify(err));
      this.isPlaying = false;
      this.isPaused = false;
      this.lastError = err instanceof Error ? err.message : 'TTS speak failed';
      this.notifyStatus();
      if (this.errorListener) {
        this.errorListener(L('离线语音播报调用失败'));
      }
    }
  }

  async startParagraphs(paragraphs: Array<string>, ctx?: common.UIAbilityContext, title?: string): Promise<boolean> {
    this.lastError = '';
    const builtChunks: Array<string> = TtsService.splitToChunks(paragraphs);
    if (builtChunks.length === 0) {
      this.lastError = L('当前文档没有可朗读的正文文本');
      return false;
    }
    const myToken: number = ++this.speakToken;
    try {
      const eng: textToSpeech.TextToSpeechEngine = await this.ensureEngine();
      if (this.speakToken !== myToken) {
        return false;
      }
      try {
        eng.stop();
      } catch {
        // ignore stop when idle
      }
      this.chunks = builtChunks;
      this.currentIndex = 0;
      this.isPlaying = true;
      this.isPaused = false;
      this.nativePaused = false;
      this.notifyStatus();
      this.speakCurrentChunk();
      if (ctx) {
        this.sessionMgr.startSession(ctx, title ?? L('MD云阅读'), {
          onPlay: () => {
            this.resume().catch(() => {
              // ignore resume error
            });
          },
          onPause: () => {
            this.pause();
          },
          onStop: () => {
            this.stopAndRelease();
            if (this.stopListener) {
              this.stopListener();
            }
          },
          onNext: () => {
            this.jumpDelta(1).catch(() => {
              // ignore jump error
            });
          },
          onPrev: () => {
            this.jumpDelta(-1).catch(() => {
              // ignore jump error
            });
          },
          onSetSpeed: (speed: number) => {
            this.setSpeed(speed);
          }
        }).catch(() => {
          // ignore session start error
        });
      }
      return true;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'startParagraphs failed: %{public}s', JSON.stringify(err));
      this.engine = undefined;
      this.isPlaying = false;
      this.isPaused = false;
      this.lastError = L('当前设备离线语音引擎暂不可用');
      this.notifyStatus();
      return false;
    }
  }

  pause(): void {
    if (!this.isPlaying) {
      return;
    }
    this.isPlaying = false;
    this.isPaused = true;
    let pausedNatively: boolean = false;
    if (this.engine) {
      if (deviceInfo.apiAvailable('26.0.1')) {
        try {
          this.engine.pause();
          pausedNatively = true;
        } catch {
          pausedNatively = false;
        }
      }
      if (!pausedNatively) {
        this.speakToken += 1;
        this.activeRequestId = '';
        try {
          this.engine.stop();
        } catch {
          // ignore stop failure
        }
      }
    }
    this.nativePaused = pausedNatively;
    this.notifyStatus();
  }

  async resume(): Promise<void> {
    if (this.chunks.length === 0 || this.isPlaying) {
      return;
    }
    if (this.nativePaused && this.engine) {
      let resumedNatively: boolean = false;
      if (deviceInfo.apiAvailable('26.0.1')) {
        try {
          this.engine.resume();
          resumedNatively = true;
        } catch {
          resumedNatively = false;
        }
      }
      this.nativePaused = false;
      if (resumedNatively) {
        this.isPlaying = true;
        this.isPaused = false;
        this.notifyStatus();
        return;
      }
    }
    this.nativePaused = false;
    const myToken: number = ++this.speakToken;
    this.activeRequestId = '';
    try {
      if (this.engine) {
        try {
          this.engine.stop();
        } catch {
          // ignore stop failure
        }
      }
      await this.ensureEngine();
      if (this.speakToken !== myToken || this.chunks.length === 0) {
        return;
      }
      this.isPlaying = true;
      this.isPaused = false;
      this.notifyStatus();
      this.speakCurrentChunk();
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'resume failed: %{public}s', JSON.stringify(err));
      this.isPlaying = false;
      this.isPaused = true;
      this.notifyStatus();
    }
  }

  async jumpDelta(delta: number): Promise<void> {
    if (this.chunks.length === 0) {
      return;
    }
    const target: number = Math.max(0, Math.min(this.chunks.length - 1, this.currentIndex + delta));
    const wasPlaying: boolean = this.isPlaying;
    this.nativePaused = false;
    this.speakToken += 1;
    this.activeRequestId = '';
    try {
      if (this.engine) {
        this.engine.stop();
      }
    } catch {
      // ignore stop failure
    }
    this.currentIndex = target;
    this.notifyStatus();
    if (wasPlaying) {
      this.isPlaying = true;
      this.isPaused = false;
      this.speakCurrentChunk();
    }
  }

  setSpeed(targetSpeed: number): void {
    let best: number = SPEED_OPTIONS[0];
    let bestDiff: number = Math.abs(targetSpeed - best);
    for (let i = 1; i < SPEED_OPTIONS.length; i++) {
      const diff: number = Math.abs(targetSpeed - SPEED_OPTIONS[i]);
      if (diff < bestDiff) {
        best = SPEED_OPTIONS[i];
        bestDiff = diff;
      }
    }
    this.speed = best;
    this.nativePaused = false;
    if (this.isPlaying && this.engine) {
      this.speakToken += 1;
      this.activeRequestId = '';
      try {
        this.engine.stop();
      } catch {
        // ignore stop failure
      }
      this.notifyStatus();
      this.speakCurrentChunk();
    } else {
      this.notifyStatus();
    }
  }

  async cycleSpeed(): Promise<number> {
    const idx: number = SPEED_OPTIONS.indexOf(this.speed);
    this.setSpeed(SPEED_OPTIONS[(idx + 1) % SPEED_OPTIONS.length]);
    return this.speed;
  }

  stopAndRelease(): void {
    this.speakToken += 1;
    this.activeRequestId = '';
    this.isPlaying = false;
    this.isPaused = false;
    this.nativePaused = false;
    this.chunks = [];
    this.currentIndex = 0;
    if (this.engine) {
      try {
        this.engine.stop();
      } catch {
        // ignore stop error
      }
      try {
        this.engine.shutdown();
      } catch {
        // ignore shutdown error
      }
      this.engine = undefined;
    }
    this.sessionMgr.stopSession().catch(() => {
      // ignore session stop error
    });
    this.notifyStatus();
  }
}
