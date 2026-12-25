import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { systemShare } from '@kit.ShareKit';
import { DocItem } from '../models/Models';
import { getFileExtension, getShareUtd, resolveDocFormat } from './FileFormatUtil';
import { L, Lf } from './I18n';
import { StorageService } from './StorageService';

export class ExportService {
  static sanitizeFileName(raw: string): string {
    const cleaned: string = raw.replace(/[/\\:*?"<>|\r\n]+/g, '_').trim();
    const fallback: string = cleaned.length > 0 ? cleaned : 'document';
    return fallback.length > 60 ? fallback.slice(0, 60) : fallback;
  }

  static async generatePdfBytes(webController: webview.WebviewController): Promise<Uint8Array> {
    const pdfConfig: webview.PdfConfiguration = {
      width: 8.27,
      height: 11.69,
      marginTop: 0.45,
      marginBottom: 0.45,
      marginLeft: 0.45,
      marginRight: 0.45,
      scale: 1.0,
      shouldPrintBackground: true
    };
    const pdfData: webview.PdfData = await webController.createPdf(pdfConfig);
    return pdfData.pdfArrayBuffer();
  }

  private static writeBytesToPathOrUri(target: string, bytes: Uint8Array): void {
    const exactBuf: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
    const file: fileIo.File = fileIo.openSync(
      target,
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
    );
    try {
      fileIo.writeSync(file.fd, exactBuf);
    } finally {
      fileIo.closeSync(file);
    }
  }

  static async exportPdfWithPicker(
    context: common.UIAbilityContext,
    webController: webview.WebviewController,
    docTitle: string
  ): Promise<boolean> {
    const bytes: Uint8Array = await ExportService.generatePdfBytes(webController);
    const savePicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const saveOptions: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
    saveOptions.newFileNames = [`${ExportService.sanitizeFileName(docTitle)}.pdf`];
    saveOptions.fileSuffixChoices = [`${L('PDF 文档 (.pdf)')}|.pdf`];

    const uris: Array<string> = await savePicker.save(saveOptions);
    if (!uris || uris.length === 0) {
      return false;
    }
    ExportService.writeBytesToPathOrUri(uris[0], bytes);
    return true;
  }

  static async shareOriginalFile(context: common.UIAbilityContext, doc: DocItem): Promise<void> {
    const shareUri: string = fileUri.getUriFromPath(doc.filePath);
    const fmt = resolveDocFormat(doc);
    const record: systemShare.SharedRecord = {
      utd: getShareUtd(fmt, doc.fileName),
      uri: shareUri,
      title: doc.title,
      description: doc.fileName
    };
    const data: systemShare.SharedData = new systemShare.SharedData(record);
    const controller: systemShare.ShareController = new systemShare.ShareController(data);
    const options: systemShare.ShareControllerOptions = {
      previewMode: systemShare.SharePreviewMode.DEFAULT,
      selectionMode: systemShare.SelectionMode.SINGLE
    };
    await controller.show(context, options);
  }

  static async shareMarkdownFile(context: common.UIAbilityContext, doc: DocItem): Promise<void> {
    await ExportService.shareOriginalFile(context, doc);
  }

  static async exportOriginalFileWithPicker(context: common.UIAbilityContext, doc: DocItem): Promise<boolean> {
    const ext: string = getFileExtension(doc.fileName) || '.bin';
    const baseName: string = ExportService.sanitizeFileName(doc.title);
    const finalName: string = baseName.toLowerCase().endsWith(ext) ? baseName : `${baseName}${ext}`;
    const savePicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const saveOptions: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
    saveOptions.newFileNames = [finalName];
    saveOptions.fileSuffixChoices = [`${Lf('文档 ({0})', [ext])}|${ext}`];

    const uris: Array<string> = await savePicker.save(saveOptions);
    if (!uris || uris.length === 0) {
      return false;
    }

    const srcFile: fileIo.File = fileIo.openSync(doc.filePath, fileIo.OpenMode.READ_ONLY);
    const dstFile: fileIo.File = fileIo.openSync(
      uris[0],
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
    );
    try {
      const buf: ArrayBuffer = new ArrayBuffer(65536);
      while (true) {
        const readLen: number = fileIo.readSync(srcFile.fd, buf);
        if (readLen <= 0) {
          break;
        }
        fileIo.writeSync(dstFile.fd, buf, { length: readLen });
      }
    } finally {
      fileIo.closeSync(srcFile);
      fileIo.closeSync(dstFile);
    }
    return true;
  }

  static async exportBase64PngWithPicker(
    context: common.UIAbilityContext,
    base64Png: string,
    docTitle: string
  ): Promise<boolean> {
    const b64: util.Base64Helper = new util.Base64Helper();
    const bytes: Uint8Array = b64.decodeSync(base64Png);
    const savePicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const saveOptions: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
    saveOptions.newFileNames = [`${ExportService.sanitizeFileName(docTitle)}.png`];
    saveOptions.fileSuffixChoices = [`${L('PNG 图片 (.png)')}|.png`];

    const uris: Array<string> = await savePicker.save(saveOptions);
    if (!uris || uris.length === 0) {
      return false;
    }
    ExportService.writeBytesToPathOrUri(uris[0], bytes);
    return true;
  }

  static async shareBase64Png(
    context: common.UIAbilityContext,
    base64Png: string,
    doc: DocItem
  ): Promise<void> {
    const b64: util.Base64Helper = new util.Base64Helper();
    const bytes: Uint8Array = b64.decodeSync(base64Png);
    const storage: StorageService = StorageService.getInstance();
    storage.ensureDir(storage.getTmpDir());
    const tmpPath: string = `${storage.getTmpDir()}/${ExportService.sanitizeFileName(doc.title)}_${Date.now()}.png`;
    ExportService.writeBytesToPathOrUri(tmpPath, bytes);

    const pngUri: string = fileUri.getUriFromPath(tmpPath);
    const record: systemShare.SharedRecord = {
      utd: uniformTypeDescriptor.UniformDataType.PNG,
      uri: pngUri,
      title: `${doc.title}.png`,
      description: Lf('{0} · MD云阅读导出', [doc.title])
    };
    const data: systemShare.SharedData = new systemShare.SharedData(record);
    const controller: systemShare.ShareController = new systemShare.ShareController(data);
    const options: systemShare.ShareControllerOptions = {
      previewMode: systemShare.SharePreviewMode.DEFAULT,
      selectionMode: systemShare.SelectionMode.SINGLE
    };
    await controller.show(context, options);
  }

  static async sharePdfFile(
    context: common.UIAbilityContext,
    webController: webview.WebviewController,
    doc: DocItem
  ): Promise<void> {
    const bytes: Uint8Array = await ExportService.generatePdfBytes(webController);
    const storage: StorageService = StorageService.getInstance();
    storage.ensureDir(storage.getTmpDir());
    const tmpPath: string = `${storage.getTmpDir()}/${ExportService.sanitizeFileName(doc.title)}_${Date.now()}.pdf`;
    ExportService.writeBytesToPathOrUri(tmpPath, bytes);

    const pdfUri: string = fileUri.getUriFromPath(tmpPath);
    const record: systemShare.SharedRecord = {
      utd: uniformTypeDescriptor.UniformDataType.PDF,
      uri: pdfUri,
      title: `${doc.title}.pdf`,
      description: Lf('{0} · MD云阅读导出', [doc.title])
    };
    const data: systemShare.SharedData = new systemShare.SharedData(record);
    const controller: systemShare.ShareController = new systemShare.ShareController(data);
    const options: systemShare.ShareControllerOptions = {
      previewMode: systemShare.SharePreviewMode.DEFAULT,
      selectionMode: systemShare.SelectionMode.SINGLE
    };
    await controller.show(context, options);
  }
}
