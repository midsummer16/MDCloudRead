import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { webview } from '@kit.ArkWeb';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { systemShare } from '@kit.ShareKit';
import { DocItem } from '../models/Models';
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
    saveOptions.fileSuffixChoices = ['PDF 文档 (.pdf)|.pdf'];

    const uris: Array<string> = await savePicker.save(saveOptions);
    if (!uris || uris.length === 0) {
      return false;
    }
    ExportService.writeBytesToPathOrUri(uris[0], bytes);
    return true;
  }

  static async shareMarkdownFile(context: common.UIAbilityContext, doc: DocItem): Promise<void> {
    const shareUri: string = fileUri.getUriFromPath(doc.filePath);
    const record: systemShare.SharedRecord = {
      utd: uniformTypeDescriptor.UniformDataType.MARKDOWN,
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
      description: `${doc.title} · MD云阅读导出`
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
