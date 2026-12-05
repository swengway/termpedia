import { AppTheme, ThemeColors, Lang } from '../common/Theme';
import { Ui } from '../common/Ui';
import { Haptic } from '../common/Haptic';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { buffer } from '@kit.ArkTS';
import { picker, fileIo } from '@kit.CoreFileKit';
import { pasteboard } from '@kit.BasicServicesKit';

interface HashAlgDef {
  key: string;
  label: string;
}

interface HashProgItem {
  key: string;
  percent: number;
  state: number; // 1 计算中 / 2 完成 / 3 失败
}

interface HashResult {
  key: string;
  label: string;
  hash: string;
}

interface HashBatchItem {
  uri: string;
  name: string;
  size: number;
  progress: number;
  results: HashResult[];
}

interface HashCmpItem {
  key: string;
  label: string;
  hashA: string;
  hashB: string;
  equal: boolean;
}

@Component
export struct HashToolPage {
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('lang') lang: Lang = Lang.ZH;
  @Consume('pathStack') pathStack: NavPathStack = new NavPathStack();
  @StorageProp('topInset') topInset: number = 0;
  // 底部导航条安全区：内容滚到底预留
  @StorageProp('safeBottom') safeBottom: number = 28;

  @State private mode: number = 0; // 0 文本 / 1 文件 / 2 批量 / 3 对比
  @State private textInput: string = '';
  @State private expected: string = '';
  @State private cmpA: string = '';
  @State private cmpB: string = '';
  @State private selectedKeys: string[] = ['SHA-256'];
  @State private progress: HashProgItem[] = [];
  @State private results: HashResult[] = [];
  @State private batchItems: HashBatchItem[] = [];
  @State private cmpItems: HashCmpItem[] = [];
  @State private computing: boolean = false;
  @State private fileName: string = '';
  @State private fileSize: number = 0;
  @State private elapsedMs: number = 0;

  @State private fileUri: string = '';

  private algs: HashAlgDef[] = [
    { key: 'MD5', label: 'MD5' },
    { key: 'SHA-1', label: 'SHA-1' },
    { key: 'SHA-256', label: 'SHA-256' },
    { key: 'SHA-384', label: 'SHA-384' },
    { key: 'SHA-512', label: 'SHA-512' }
  ];

  private modes: HashAlgDef[] = [
    { key: '0', label: '' },
    { key: '1', label: '' },
    { key: '2', label: '' },
    { key: '3', label: '' }
  ];

  private colors(): ThemeColors {
    return this.isDark ? AppTheme.dark : AppTheme.light;
  }

  private t(zh: string, en: string): string {
    return this.lang === Lang.ZH ? zh : en;
  }

  private modeLabel(m: number): string {
    if (m === 0) {
      return this.t('文本', 'Text');
    }
    if (m === 1) {
      return this.t('文件', 'File');
    }
    if (m === 2) {
      return this.t('批量', 'Batch');
    }
    return this.t('对比', 'Compare');
  }

  private cryptoName(key: string): string {
    if (key === 'MD5') {
      return 'MD5';
    }
    if (key === 'SHA-1') {
      return 'SHA1';
    }
    if (key === 'SHA-256') {
      return 'SHA256';
    }
    if (key === 'SHA-384') {
      return 'SHA384';
    }
    return 'SHA512';
  }

  private isAll(): boolean {
    return this.selectedKeys.length === this.algs.length;
  }

  private canCompute(): boolean {
    if (this.computing || this.selectedKeys.length === 0) {
      return false;
    }
    if (this.mode === 0) {
      return this.textInput.trim() !== '';
    }
    if (this.mode === 1) {
      return this.fileUri !== '';
    }
    if (this.mode === 2) {
      return this.batchItems.length > 0;
    }
    return this.cmpA.trim() !== '' && this.cmpB.trim() !== '';
  }

  private fmtSize(n: number): string {
    if (n < 1024) {
      return `${n} B`;
    }
    if (n < 1024 * 1024) {
      return `${(n / 1024).toFixed(1)} KB`;
    }
    if (n < 1024 * 1024 * 1024) {
      return `${(n / 1024 / 1024).toFixed(2)} MB`;
    }
    return `${(n / 1024 / 1024 / 1024).toFixed(2)} GB`;
  }

  private matchOk(hash: string): number {
    const e = this.expected.trim();
    if (e === '') {
      return -1;
    }
    return e.toLowerCase() === hash.toLowerCase() ? 1 : 0;
  }

  private toHex(data: Uint8Array): string {
    let s = '';
    for (let i = 0; i < data.length; i++) {
      const h = data[i].toString(16);
      s += h.length === 1 ? `0${h}` : h;
    }
    return s;
  }

  private bytesOf(text: string): Uint8Array {
    const src = buffer.from(text, 'utf-8');
    const out = new Uint8Array(src.length);
    for (let i = 0; i < src.length; i++) {
      out[i] = src[i];
    }
    return out;
  }

  private makeResult(key: string, hash: string): HashResult {
    return { key: key, label: key, hash: hash };
  }

  private toast(msg: string): void {
    this.getUIContext().getPromptAction().showToast({ message: msg });
  }

  // ---------- 状态操作 ----------

  private setMode(m: number): void {
    if (this.mode === m || this.computing) {
      return;
    }
    Haptic.tap();
    this.mode = m;
    this.clearComputed();
  }

  private clearComputed(): void {
    this.results = [];
    this.cmpItems = [];
    this.progress = [];
  }

  private resetAll(): void {
    Haptic.tap();
    this.textInput = '';
    this.expected = '';
    this.cmpA = '';
    this.cmpB = '';
    this.fileUri = '';
    this.fileName = '';
    this.fileSize = 0;
    this.batchItems = [];
    this.clearComputed();
  }

  private toggleAlg(key: string): void {
    if (this.computing) {
      return;
    }
    Haptic.tap();
    const next: string[] = [];
    let found = false;
    for (let i = 0; i < this.selectedKeys.length; i++) {
      if (this.selectedKeys[i] === key) {
        found = true;
      } else {
        next.push(this.selectedKeys[i]);
      }
    }
    if (!found) {
      next.push(key);
    }
    const sorted: string[] = [];
    for (let i = 0; i < this.algs.length; i++) {
      if (next.includes(this.algs[i].key)) {
        sorted.push(this.algs[i].key);
      }
    }
    this.selectedKeys = sorted;
    this.clearComputed();
  }

  private toggleAll(): void {
    if (this.computing) {
      return;
    }
    Haptic.tap();
    if (this.isAll()) {
      this.selectedKeys = ['SHA-256'];
    } else {
      const all: string[] = [];
      for (let i = 0; i < this.algs.length; i++) {
        all.push(this.algs[i].key);
      }
      this.selectedKeys = all;
    }
    this.clearComputed();
  }

  private makeProgress(keys: string[]): HashProgItem[] {
    const out: HashProgItem[] = [];
    for (let i = 0; i < this.algs.length; i++) {
      const a = this.algs[i];
      if (keys.includes(a.key)) {
        out.push({ key: a.key, percent: 0, state: 1 });
      }
    }
    return out;
  }

  private setAllPercent(p: number): void {
    const next: HashProgItem[] = [];
    for (let i = 0; i < this.progress.length; i++) {
      const it = this.progress[i];
      next.push({ key: it.key, percent: p, state: it.state });
    }
    this.progress = next;
  }

  private markDone(): void {
    const next: HashProgItem[] = [];
    for (let i = 0; i < this.progress.length; i++) {
      const it = this.progress[i];
      next.push({ key: it.key, percent: 100, state: 2 });
    }
    this.progress = next;
  }

  private markError(): void {
    const next: HashProgItem[] = [];
    for (let i = 0; i < this.progress.length; i++) {
      const it = this.progress[i];
      next.push({ key: it.key, percent: it.percent, state: 3 });
    }
    this.progress = next;
  }

  private nameFromUri(uri: string): string {
    const parts = uri.split('/');
    const last = parts[parts.length - 1];
    try {
      return decodeURIComponent(last);
    } catch (err) {
      return last;
    }
  }

  private statSize(uri: string): number {
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      return fileIo.statSync(file.fd).size;
    } catch (err) {
      return 0;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (err) {
        }
      }
    }
  }

  // ---------- 选择器与剪贴板 ----------

  private async pickOne(): Promise<void> {
    Haptic.tap();
    try {
      const ctx = this.getUIContext().getHostContext();
      if (ctx === undefined) {
        return;
      }
      const dp = new picker.DocumentViewPicker(ctx);
      const opt = new picker.DocumentSelectOptions();
      opt.maxSelectNumber = 1;
      const uris = await dp.select(opt);
      if (uris.length === 0) {
        return;
      }
      this.fileUri = uris[0];
      this.fileName = this.nameFromUri(uris[0]);
      this.fileSize = this.statSize(uris[0]);
      this.clearComputed();
    } catch (err) {
      this.toast(this.t('无法打开文件选择器', 'Cannot open file picker'));
    }
  }

  private async pickMany(): Promise<void> {
    Haptic.tap();
    try {
      const ctx = this.getUIContext().getHostContext();
      if (ctx === undefined) {
        return;
      }
      const dp = new picker.DocumentViewPicker(ctx);
      const opt = new picker.DocumentSelectOptions();
      opt.maxSelectNumber = 20;
      const uris = await dp.select(opt);
      const items: HashBatchItem[] = [];
      for (let i = 0; i < uris.length; i++) {
        items.push({
          uri: uris[i],
          name: this.nameFromUri(uris[i]),
          size: this.statSize(uris[i]),
          progress: 0,
          results: []
        });
      }
      this.batchItems = items;
      this.clearComputed();
    } catch (err) {
      this.toast(this.t('无法打开文件选择器', 'Cannot open file picker'));
    }
  }

  private async pasteExpected(): Promise<void> {
    Haptic.tap();
    try {
      const data = await pasteboard.getSystemPasteboard().getData();
      this.expected = data.getPrimaryText();
    } catch (err) {
      this.toast(this.t('剪贴板为空', 'Clipboard is empty'));
    }
  }

  private async copyHash(hash: string): Promise<void> {
    Haptic.tap();
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, hash);
      await pasteboard.getSystemPasteboard().setData(data);
      this.toast(this.t('已复制哈希值', 'Hash copied'));
    } catch (err) {
      this.toast(hash);
    }
  }

  // ---------- 计算核心 ----------

  private async updateAll(mds: cryptoFramework.Md[], chunk: Uint8Array): Promise<void> {
    const tasks: Promise<void>[] = [];
    for (let i = 0; i < mds.length; i++) {
      tasks.push(mds[i].update({ data: chunk }));
    }
    await Promise.all(tasks);
  }

  private async digestBytes(bytes: Uint8Array, keys: string[]): Promise<HashResult[]> {
    const mds: cryptoFramework.Md[] = [];
    for (let i = 0; i < keys.length; i++) {
      mds.push(cryptoFramework.createMd(this.cryptoName(keys[i])));
    }
    // 多算法并行 update，让底层密码学实现同时占用多个计算线程
    await this.updateAll(mds, bytes);
    const out: HashResult[] = [];
    for (let i = 0; i < mds.length; i++) {
      const d = await mds[i].digest();
      out.push(this.makeResult(keys[i], this.toHex(d.data)));
    }
    return out;
  }

  private async digestFile(uri: string, keys: string[],
    onProgress: (p: number) => void): Promise<HashResult[]> {
    let file: fileIo.File | undefined = undefined;
    try {
      const mds: cryptoFramework.Md[] = [];
      for (let i = 0; i < keys.length; i++) {
        mds.push(cryptoFramework.createMd(this.cryptoName(keys[i])));
      }
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      const size = fileIo.statSync(file.fd).size;
      const chunkSize = 2 * 1024 * 1024;
      const buf = new ArrayBuffer(chunkSize);
      let processed = 0;
      let lastPct = -1;
      while (processed < size) {
        const n = fileIo.readSync(file.fd, buf);
        if (n <= 0) {
          break;
        }
        const chunk = new Uint8Array(buf, 0, n);
        await this.updateAll(mds, chunk);
        processed += n;
        const pct = size > 0 ? Math.min(99, Math.floor(processed * 100 / size)) : 99;
        if (pct !== lastPct) {
          lastPct = pct;
          onProgress(pct);
        }
      }
      const out: HashResult[] = [];
      for (let i = 0; i < mds.length; i++) {
        const d = await mds[i].digest();
        out.push(this.makeResult(keys[i], this.toHex(d.data)));
      }
      onProgress(100);
      return out;
    } catch (err) {
      return [];
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (err) {
        }
      }
    }
  }

  private setBatchProgress(index: number, p: number): void {
    const next: HashBatchItem[] = [];
    for (let i = 0; i < this.batchItems.length; i++) {
      const it = this.batchItems[i];
      if (i === index) {
        next.push({ uri: it.uri, name: it.name, size: it.size, progress: p, results: it.results });
      } else {
        next.push(it);
      }
    }
    this.batchItems = next;
  }

  private setBatchResults(index: number, results: HashResult[]): void {
    const next: HashBatchItem[] = [];
    for (let i = 0; i < this.batchItems.length; i++) {
      const it = this.batchItems[i];
      if (i === index) {
        next.push({ uri: it.uri, name: it.name, size: it.size, progress: 100, results: results });
      } else {
        next.push(it);
      }
    }
    this.batchItems = next;
  }

  private async runText(keys: string[]): Promise<HashResult[]> {
    this.setAllPercent(20);
    return await this.digestBytes(this.bytesOf(this.textInput), keys);
  }

  private async runFile(keys: string[]): Promise<HashResult[]> {
    return await this.digestFile(this.fileUri, keys, (p: number) => {
      this.setAllPercent(p);
    });
  }

  private async runBatch(keys: string[]): Promise<boolean> {
    const total = this.batchItems.length;
    let ok = true;
    for (let i = 0; i < total; i++) {
      const uri = this.batchItems[i].uri;
      const res = await this.digestFile(uri, keys, (p: number) => {
        this.setBatchProgress(i, p);
        this.setAllPercent(Math.floor((i + p / 100) * 100 / total));
      });
      if (res.length === 0) {
        ok = false;
      }
      this.setBatchResults(i, res);
      this.setAllPercent(Math.floor((i + 1) * 100 / total));
    }
    return ok;
  }

  private async runCompare(keys: string[]): Promise<HashCmpItem[]> {
    const bytesA = this.bytesOf(this.cmpA);
    const bytesB = this.bytesOf(this.cmpB);
    this.setAllPercent(15);
    const resA = await this.digestBytes(bytesA, keys);
    this.setAllPercent(65);
    const resB = await this.digestBytes(bytesB, keys);
    const items: HashCmpItem[] = [];
    const n = Math.min(resA.length, resB.length);
    for (let i = 0; i < n; i++) {
      items.push({
        key: resA[i].key,
        label: resA[i].label,
        hashA: resA[i].hash,
        hashB: resB[i].hash,
        equal: resA[i].hash === resB[i].hash
      });
    }
    return items;
  }

  private async run(): Promise<void> {
    if (!this.canCompute()) {
      return;
    }
    Haptic.tap();
    this.computing = true;
    this.elapsedMs = 0;
    this.results = [];
    this.cmpItems = [];
    const keys: string[] = this.selectedKeys.slice();
    this.progress = this.makeProgress(keys);
    const startTime = Date.now();
    try {
      if (this.mode === 2) {
        const ok = await this.runBatch(keys);
        if (ok) {
          this.markDone();
        } else {
          this.markError();
        }
      } else if (this.mode === 3) {
        const items = await this.runCompare(keys);
        if (items.length > 0) {
          this.markDone();
          this.cmpItems = items;
        } else {
          this.markError();
        }
      } else {
        let res: HashResult[] = [];
        if (this.mode === 0) {
          res = await this.runText(keys);
        } else {
          res = await this.runFile(keys);
        }
        if (res.length > 0) {
          // 先把进度条补满，再展示结果，避免“结果已出、进度未满”
          this.markDone();
          this.results = res;
        } else {
          this.markError();
        }
      }
    } catch (err) {
      this.markError();
    }
    this.elapsedMs = Date.now() - startTime;
    this.computing = false;
  }

  // ---------- UI ----------

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 16 }) {
          this.TopBar()
          this.MainCard()
          if (this.progress.length > 0) {
            this.ProgressCard()
          }
          if (this.mode === 2) {
            this.BatchResultCard()
          } else if (this.mode === 3) {
            this.CmpResultCard()
          } else if (this.results.length > 0) {
            this.ResultCard()
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.topInset, bottom: this.safeBottom + 16 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%').height('100%')
      .backgroundColor(this.colors().bg)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)
    }
    .hideTitleBar(true)
    .backgroundColor(this.colors().bg)
  }

  @Builder
  TopBar() {
    Column({ space: 4 }) {
      Row() {
        Stack() {
          SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(20).fontColor([this.colors().text1])
        }
        .width(40).height(40).borderRadius(12)
        .onClick(() => { this.pathStack.pop(); })

        Text(this.t('哈希校验工具', 'Hash checker'))
          .fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.colors().text1)
          .layoutWeight(1).textAlign(TextAlign.Center)
        Stack() {}.width(40).height(40)
      }
      .width('100%')
      .margin({ top: 4 })

      Text(this.t('验证文本或文件的哈希值是否匹配',
        'Verify whether the hash of text or files matches'))
        .fontSize(13).fontColor(this.colors().text3)
        .width('100%').textAlign(TextAlign.Start)
        .padding({ left: 4 })
    }
    .width('100%')
  }

  @Builder
  MainCard() {
    Column({ space: 18 }) {
      this.ModeTabs()

      if (this.mode === 0) {
        this.TextInputArea()
      } else if (this.mode === 1) {
        this.FilePicker()
      } else if (this.mode === 2) {
        this.BatchPicker()
      } else {
        this.CompareInputs()
      }

      this.AlgSection()

      if (this.mode !== 3) {
        this.ExpectedSection()
      }

      this.Actions()
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.colors().surface)
    .borderRadius(20)
    .border({ width: 1, color: this.colors().border })
    .shadow({ radius: 14, color: Ui.a('#000000', this.isDark ? 0.45 : 0.06), offsetX: 0, offsetY: 6 })
  }

  @Builder
  ModeTabs() {
    Row() {
      ForEach(this.modes, (m: HashAlgDef, index: number) => {
        Text(this.modeLabel(index))
          .fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor(this.mode === index ? this.colors().bg : this.colors().text2)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ top: 9, bottom: 9 })
          .backgroundColor(this.mode === index ? this.colors().text1 : Color.Transparent)
          .borderRadius(11)
          .onClick(() => { this.setMode(index); })
      }, (m: HashAlgDef) => m.key)
    }
    .width('100%')
    .padding(4)
    .backgroundColor(this.colors().surface2)
    .borderRadius(14)
  }

  @Builder
  SectionLabel(label: string) {
    Text(label)
      .fontSize(12).fontColor(this.colors().text3)
      .width('100%')
  }

  @Builder
  TextInputArea() {
    Column({ space: 8 }) {
      this.SectionLabel(this.t('输入', 'Input'))
      TextArea({
        text: this.textInput,
        placeholder: this.t('输入文本…', 'Enter text…')
      })
        .width('100%').height(120)
        .fontSize(14).fontColor(this.colors().text1)
        .placeholderColor(this.colors().text3)
        .backgroundColor(this.colors().surface2)
        .borderRadius(12)
        .padding(12)
        .onChange((v: string) => { this.textInput = v; })
    }
    .width('100%')
  }

  @Builder
  FilePicker() {
    Column({ space: 8 }) {
      this.SectionLabel(this.t('文件', 'File'))
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(this.fileName === '' ? this.t('未选择文件', 'No file selected') : this.fileName)
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.colors().text1)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.fileName === '' ? this.t('支持任意类型的文件', 'Any file type supported') : this.fmtSize(this.fileSize))
            .fontSize(12).fontColor(this.colors().text3)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.fileName === '' ? this.t('选择', 'Pick') : this.t('更换', 'Change'))
          .fontSize(13).fontColor(this.colors().accent)
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .backgroundColor(this.colors().accentSoft)
          .borderRadius(10)
      }
      .width('100%').padding(14)
      .backgroundColor(this.colors().surface2)
      .borderRadius(12)
      .border({ width: 1, color: this.colors().border })
      .onClick(() => { this.pickOne(); })
    }
    .width('100%')
  }

  @Builder
  BatchPicker() {
    Column({ space: 8 }) {
      this.SectionLabel(this.t('批量文件', 'Batch files'))
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(this.batchItems.length === 0
            ? this.t('未选择文件', 'No files selected')
            : this.t(`已选择 ${this.batchItems.length} 个文件`, `${this.batchItems.length} file(s) selected`))
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.colors().text1)
          Text(this.t('一次最多选择 20 个文件', 'Up to 20 files at a time'))
            .fontSize(12).fontColor(this.colors().text3)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.t('选择', 'Pick'))
          .fontSize(13).fontColor(this.colors().accent)
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .backgroundColor(this.colors().accentSoft)
          .borderRadius(10)
      }
      .width('100%').padding(14)
      .backgroundColor(this.colors().surface2)
      .borderRadius(12)
      .border({ width: 1, color: this.colors().border })
      .onClick(() => { this.pickMany(); })
    }
    .width('100%')
  }

  @Builder
  CompareInputs() {
    Column({ space: 10 }) {
      this.SectionLabel(this.t('文本 A', 'Text A'))
      TextArea({
        text: this.cmpA,
        placeholder: this.t('第一段文本…', 'First text…')
      })
        .width('100%').height(84)
        .fontSize(14).fontColor(this.colors().text1)
        .placeholderColor(this.colors().text3)
        .backgroundColor(this.colors().surface2)
        .borderRadius(12)
        .padding(12)
        .onChange((v: string) => { this.cmpA = v; })

      this.SectionLabel(this.t('文本 B', 'Text B'))
      TextArea({
        text: this.cmpB,
        placeholder: this.t('第二段文本…', 'Second text…')
      })
        .width('100%').height(84)
        .fontSize(14).fontColor(this.colors().text1)
        .placeholderColor(this.colors().text3)
        .backgroundColor(this.colors().surface2)
        .borderRadius(12)
        .padding(12)
        .onChange((v: string) => { this.cmpB = v; })
    }
    .width('100%')
  }

  @Builder
  AlgSection() {
    Column({ space: 10 }) {
      this.SectionLabel(this.t('算法', 'Algorithms'))
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.algs, (a: HashAlgDef) => {
          Text(a.label)
            .fontSize(13).fontWeight(FontWeight.Medium)
            .fontColor(this.selectedKeys.includes(a.key) ? this.colors().bg : this.colors().text2)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .backgroundColor(this.selectedKeys.includes(a.key) ? this.colors().text1 : this.colors().surface2)
            .borderRadius(10)
            .border({
              width: 1,
              color: this.selectedKeys.includes(a.key) ? this.colors().text1 : this.colors().border
            })
            .margin({ right: 8, bottom: 8 })
            .onClick(() => { this.toggleAlg(a.key); })
        }, (a: HashAlgDef) => a.key)
      }
      .width('100%')

      Row({ space: 10 }) {
        Stack() {
          if (this.isAll()) {
            Text('✓').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors().bg)
          }
        }
        .width(22).height(22).borderRadius(6)
        .backgroundColor(this.isAll() ? this.colors().text1 : Color.Transparent)
        .border({ width: 1.5, color: this.isAll() ? this.colors().text1 : this.colors().border })

        Column({ space: 3 }) {
          Text(this.t('全部算法', 'All algorithms'))
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.colors().text1)
          Text(this.t('一次性计算 MD5、SHA-1、SHA-256、SHA-384 和 SHA-512。',
            'Compute MD5, SHA-1, SHA-256, SHA-384 and SHA-512 at once.'))
            .fontSize(12).fontColor(this.colors().text3)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .onClick(() => { this.toggleAll(); })
    }
    .width('100%')
  }

  @Builder
  ExpectedSection() {
    Column({ space: 8 }) {
      this.SectionLabel(this.t('预期哈希值（可选）', 'Expected hash (optional)'))
      Row({ space: 8 }) {
        TextInput({
          text: this.expected,
          placeholder: this.t('a1b2c3d4e5f6…', 'a1b2c3d4e5f6…')
        })
          .layoutWeight(1).height(44)
          .fontSize(13).fontColor(this.colors().text1).fontFamily('monospace')
          .placeholderColor(this.colors().text3)
          .backgroundColor(this.colors().surface2)
          .borderRadius(12)
          .onChange((v: string) => { this.expected = v; })

        Text(this.t('粘贴', 'Paste'))
          .fontSize(13).fontColor(this.colors().accent)
          .height(44)
          .padding({ left: 14, right: 14 })
          .backgroundColor(this.colors().surface2)
          .borderRadius(12)
          .border({ width: 1, color: this.colors().border })
          .textAlign(TextAlign.Center)
          .onClick(() => { this.pasteExpected(); })
      }
      .width('100%')

      Text(this.t('留空即只计算哈希值，不做比对。',
        'Leave empty to only compute hashes without comparing.'))
        .fontSize(11.5).fontColor(this.colors().text3)
        .width('100%')
    }
    .width('100%')
  }

  @Builder
  Actions() {
    Row({ space: 10 }) {
      Button() {
        Row({ space: 8 }) {
          if (this.computing) {
            LoadingProgress().width(18).height(18).color('#FFFFFF')
          }
          Text(this.computing
            ? this.t('计算中…', 'Computing…')
            : (this.mode === 3 ? this.t('开始对比', 'Compare') : this.t('计算哈希值', 'Compute hash')))
            .fontSize(15).fontWeight(FontWeight.Medium)
            .fontColor(this.canCompute() ? '#FFFFFF' : this.colors().text3)
        }
      }
      .type(ButtonType.Normal)
      .height(48)
      .layoutWeight(1)
      .borderRadius(14)
      .backgroundColor(this.canCompute() ? this.colors().accent : this.colors().surface2)
      .enabled(this.canCompute())
      .onClick(() => { this.run(); })

      Button(this.t('重置', 'Reset'))
        .type(ButtonType.Normal)
        .height(48)
        .fontSize(15)
        .fontColor(this.colors().text2)
        .backgroundColor(this.colors().surface2)
        .borderRadius(14)
        .enabled(!this.computing)
        .onClick(() => { this.resetAll(); })
    }
    .width('100%')
  }

  @Builder
  ProgressCard() {
    Column({ space: 14 }) {
      Row() {
        Text(this.t('计算进度', 'Progress'))
          .fontSize(13).fontColor(this.colors().text3)
        Blank()
        Text(this.t('多算法并行计算', 'Algorithms run in parallel'))
          .fontSize(11.5).fontColor(this.colors().text3)
      }.width('100%')

      ForEach(this.progress, (p: HashProgItem) => {
        Column({ space: 6 }) {
          Row() {
            Text(this.algLabel(p.key))
              .fontSize(12.5).fontWeight(FontWeight.Medium)
              .fontColor(p.state === 3 ? '#EF4444' : this.colors().text1)
            Blank()
            Text(p.state === 3 ? this.t('失败', 'Failed')
              : (p.state === 2 ? this.t('完成', 'Done') : `${Math.round(p.percent)}%`))
              .fontSize(12)
              .fontColor(p.state === 3 ? '#EF4444'
                : (p.state === 2 ? '#22C55E' : this.colors().text3))
          }.width('100%')

          Progress({
            value: Math.max(0, Math.min(100, p.percent)),
            total: 100,
            type: ProgressType.Linear
          })
            .width('100%')
            .height(8)
            .color(p.state === 3 ? '#EF4444' : this.colors().accent)
            .backgroundColor(this.colors().surface2)
            .style({ strokeWidth: 8, enableSmoothEffect: false })
        }
        .width('100%')
      }, (p: HashProgItem) => `${p.key}_${p.state}_${p.percent}`)
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.colors().surface)
    .borderRadius(20)
    .border({ width: 1, color: this.colors().border })
  }

  private algLabel(key: string): string {
    for (let i = 0; i < this.algs.length; i++) {
      if (this.algs[i].key === key) {
        return this.algs[i].label;
      }
    }
    return key;
  }

  @Builder
  ResultCard() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text(this.t('计算结果', 'Results'))
          .fontSize(13).fontColor(this.colors().text3)
        Blank()
        if (this.elapsedMs > 0) {
          Text(this.mode === 1
            ? `${this.fmtSize(this.fileSize)} · ${(this.elapsedMs / 1000).toFixed(2)}s`
            : `${(this.elapsedMs / 1000).toFixed(2)}s`)
            .fontSize(11.5).fontColor(this.colors().text3)
        }
        Text(this.t('点击复制', 'Tap to copy'))
          .fontSize(11.5).fontColor(this.colors().text3)
      }.width('100%')

      ForEach(this.results, (r: HashResult) => {
        this.HashRow(r)
      }, (r: HashResult) => r.key)
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.colors().surface)
    .borderRadius(20)
    .border({ width: 1, color: this.colors().border })
  }

  @Builder
  HashRow(r: HashResult) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(r.label)
          .fontSize(12).fontWeight(FontWeight.Medium)
          .fontColor(this.colors().accent)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(this.colors().accentSoft)
          .borderRadius(6)
        if (this.matchOk(r.hash) === 1) {
          this.Badge(this.t('匹配', 'Match'), '#22C55E')
        } else if (this.matchOk(r.hash) === 0) {
          this.Badge(this.t('不匹配', 'Mismatch'), '#EF4444')
        }
        Blank()
        Text(this.t('复制', 'Copy'))
          .fontSize(12).fontColor(this.colors().accent)
      }
      .width('100%')

      Text(r.hash)
        .fontSize(12.5).fontColor(this.colors().text1)
        .fontFamily('monospace')
        .wordBreak(WordBreak.BREAK_ALL)
        .width('100%')
    }
    .width('100%')
    .padding(12)
    .backgroundColor(this.colors().surface2)
    .borderRadius(12)
    .onClick(() => { this.copyHash(r.hash); })
  }

  @Builder
  Badge(text: string, color: string) {
    Text(text)
      .fontSize(11).fontWeight(FontWeight.Medium)
      .fontColor(color)
      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
      .backgroundColor(Ui.a(color, 0.14))
      .borderRadius(6)
  }

  @Builder
  BatchResultCard() {
    Column({ space: 12 }) {
      Row() {
        Text(this.t('文件结果', 'File results'))
          .fontSize(13).fontColor(this.colors().text3)
        Blank()
        Text(this.t('按选择顺序依次计算', 'Files are processed in order'))
          .fontSize(11.5).fontColor(this.colors().text3)
      }.width('100%')

      ForEach(this.batchItems, (it: HashBatchItem) => {
        Column({ space: 10 }) {
          Row({ space: 8 }) {
            Column({ space: 3 }) {
              Text(it.name)
                .fontSize(13.5).fontWeight(FontWeight.Medium).fontColor(this.colors().text1)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.fmtSize(it.size))
                .fontSize(11.5).fontColor(this.colors().text3)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Text(this.computing && it.results.length === 0
              ? `${Math.round(it.progress)}%`
              : (it.results.length === 0 ? this.t('失败', 'Failed') : this.t('完成', 'Done')))
              .fontSize(11.5)
              .fontColor(it.results.length === 0 && !this.computing ? '#EF4444' : this.colors().text3)
          }.width('100%')

          Progress({
            value: Math.max(0, Math.min(100, it.progress)),
            total: 100,
            type: ProgressType.Linear
          })
            .width('100%')
            .height(6)
            .color(this.colors().accent)
            .backgroundColor(this.colors().surface2)
            .style({ strokeWidth: 6, enableSmoothEffect: false })

          if (it.results.length > 0) {
            ForEach(it.results, (r: HashResult) => {
              this.HashRow(r)
            }, (r: HashResult) => `${it.uri}-${r.key}`)
          }
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.colors().surface2)
        .borderRadius(14)
      }, (it: HashBatchItem) => `${it.uri}_${it.progress}_${it.results.length}_${this.computing}`)
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.colors().surface)
    .borderRadius(20)
    .border({ width: 1, color: this.colors().border })
  }

  @Builder
  CmpResultCard() {
    Column({ space: 12 }) {
      Row() {
        Text(this.t('对比结果', 'Comparison'))
          .fontSize(13).fontColor(this.colors().text3)
        Blank()
        Text(this.t('同文本同算法必然一致', 'Same text + same algorithm must match'))
          .fontSize(11.5).fontColor(this.colors().text3)
      }.width('100%')

      ForEach(this.cmpItems, (c: HashCmpItem) => {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            Text(c.label)
              .fontSize(12).fontWeight(FontWeight.Medium)
              .fontColor(this.colors().accent)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .backgroundColor(this.colors().accentSoft)
              .borderRadius(6)
            Blank()
            this.Badge(c.equal ? this.t('一致', 'Identical') : this.t('不同', 'Different'),
              c.equal ? '#22C55E' : '#EF4444')
          }.width('100%')

          Text(`A · ${c.hashA}`)
            .fontSize(12).fontColor(this.colors().text2).fontFamily('monospace')
            .wordBreak(WordBreak.BREAK_ALL).width('100%')
          Text(`B · ${c.hashB}`)
            .fontSize(12).fontColor(this.colors().text2).fontFamily('monospace')
            .wordBreak(WordBreak.BREAK_ALL).width('100%')
        }
        .width('100%')
        .padding(12)
        .backgroundColor(this.colors().surface2)
        .borderRadius(12)
      }, (c: HashCmpItem) => c.key)
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.colors().surface)
    .borderRadius(20)
    .border({ width: 1, color: this.colors().border })
  }
}
