import { deviceInfo } from '@kit.BasicServicesKit';

export class ListDataSource<T> implements IDataSource {
  private items: Array<T> = [];
  private listeners: Array<DataChangeListener> = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    return this.items[index];
  }

  setData(next: Array<T>): void {
    this.items = next;
    for (let i = 0; i < this.listeners.length; i++) {
      const listener: DataChangeListener = this.listeners[i];
      if (deviceInfo.apiAvailable('26.0.1')) {
        try {
          listener.onDataReloaded(false);
        } catch {
          listener.onDataReloaded();
        }
      } else {
        listener.onDataReloaded();
      }
    }
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx: number = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }
}
