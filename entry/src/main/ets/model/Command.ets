// 与 LinuxCommandLibrary 的 Markdown 结构一一对应
export interface TldrItem {
  title: string;
  code: string;
}

export interface CommandParam {
  flag: string;
  description: string;
}

export interface ExitStatus {
  code: string;
  description: string;
}

export interface FileRef {
  path: string;
  description: string;
}

export interface InstallItem {
  manager: string;
  command: string;
}

export interface SeeAlso {
  name: string;
  section: string;
  href: string;
}

export interface Command {
  id: string;
  name: string;
  tagline: string;
  synopsis: string;
  description: string;
  tldr: TldrItem[];
  parameters: CommandParam[];
  exitStatus: ExitStatus[];
  files: FileRef[];
  caveats: string;
  history: string;
  install: InstallItem[];
  seeAlso: SeeAlso[];
  packagesUpdated: string;
  category: string;
  categoryL2: string;
  categoryL3: string;
  hasChinese: boolean;
}

// 从 JSON 导入时用的原始结构（无 hasChinese，该字段运行时判断）
export interface RawCommand {
  id: string;
  name: string;
  tagline: string;
  synopsis: string;
  description: string;
  tldr: TldrItem[];
  parameters: CommandParam[];
  exitStatus: ExitStatus[];
  files: FileRef[];
  caveats: string;
  history: string;
  install: InstallItem[];
  seeAlso: SeeAlso[];
  packagesUpdated: string;
  category: string;
  category_l2: string;
  category_l3: string;
}

// 空命令，作为 @Provide/@Consume 的默认值
export function emptyCommand(): Command {
  return {
    id: '', name: '', tagline: '', synopsis: '', description: '',
    tldr: [], parameters: [], exitStatus: [], files: [], caveats: '',
    history: '', install: [], seeAlso: [], packagesUpdated: '',
    category: '', categoryL2: '', categoryL3: '', hasChinese: true
  };
}