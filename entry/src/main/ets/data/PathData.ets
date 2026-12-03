// Linux 目录结构速查数据：字段设计 path / type / distro / cat / 中英用途 / tags / 示例命令 / danger / intents
// 数据量为百级且完全静态，直接内嵌常量（不进数据库），内存过滤即可达到微秒级检索

export enum PathType {
  FILE = 0,
  DIR = 1,
  VIRTUAL = 2,
  DEV = 3
}

export enum PathDistro {
  BOTH = 0,
  DEBIAN = 1,
  RHEL = 2
}

export enum DangerLevel {
  NORMAL = 0,
  CAUTION = 1,
  HIGH = 2
}

export interface PathEntry {
  path: string;
  type: PathType;
  distro: PathDistro;
  cat: string;
  zh: string;
  en: string;
  tags: string;
  cmd: string;
  danger: DangerLevel;
  intents: string;
}

export interface PathCat {
  key: string;
  zh: string;
  en: string;
  sZh: string;
  sEn: string;
}

export interface PathIntent {
  key: string;
  zh: string;
  en: string;
}

export interface PathGroup {
  cat: PathCat;
  entries: PathEntry[];
}

export class PathStore {
  static readonly cats: PathCat[] = [
    { key: 'fhs', zh: '根目录结构（FHS）', en: 'Root layout (FHS)', sZh: '根目录', sEn: 'FHS' },
    { key: 'etc', zh: '系统配置 /etc', en: 'System config /etc', sZh: '配置 /etc', sEn: '/etc' },
    { key: 'var', zh: '日志与可变数据 /var', en: 'Logs & data /var', sZh: '日志 /var', sEn: '/var' },
    { key: 'proc', zh: '进程与内核 /proc', en: 'Process & kernel /proc', sZh: '进程 /proc', sEn: '/proc' },
    { key: 'sys', zh: '设备与内核对象 /sys', en: 'Devices & kernel /sys', sZh: '对象 /sys', sEn: '/sys' },
    { key: 'dev', zh: '设备文件 /dev', en: 'Device files /dev', sZh: '设备 /dev', sEn: '/dev' },
    { key: 'home', zh: '用户家目录 ~', en: 'Home directory ~', sZh: '家目录', sEn: '~ Home' }
  ];

  static readonly intents: PathIntent[] = [
    { key: 'config', zh: '改配置', en: 'Edit config' },
    { key: 'logs', zh: '看日志', en: 'View logs' },
    { key: 'process', zh: '查进程/CPU/内存', en: 'Processes & memory' },
    { key: 'hardware', zh: '磁盘/网卡', en: 'Disks & NICs' },
    { key: 'network', zh: '网络不通', en: 'Network issues' },
    { key: 'boot', zh: '开机/挂载', en: 'Boot & mounts' },
    { key: 'cron', zh: '定时任务', en: 'Cron jobs' },
    { key: 'servicedata', zh: '服务数据', en: 'Service data' },
    { key: 'userfile', zh: '家目录', en: 'Home files' }
  ];

  private static readonly entries: PathEntry[] = [
    // ===== 根目录一级目录（FHS） =====
    { path: '/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '根目录，所有路径的起点', en: 'Root of the filesystem, start of every path',
      tags: 'root 根目录 filesystem', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/bin', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '基础用户命令（ls/cp/mv；现代发行版多软链到 /usr/bin）', en: 'Essential user commands (ls/cp/mv; symlinked to /usr/bin on modern distros)',
      tags: '命令 command binary 可执行', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/sbin', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '系统管理命令（mount/reboot/fsck；多软链到 /usr/sbin）', en: 'System admin commands (mount/reboot/fsck; usually symlinked to /usr/sbin)',
      tags: '管理 admin sbin', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/boot', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '内核、initramfs 与 GRUB 引导文件', en: 'Kernel, initramfs and GRUB boot files',
      tags: '引导 内核 boot kernel grub', cmd: '', danger: DangerLevel.CAUTION, intents: 'boot' },
    { path: '/dev', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '设备文件（/dev/sda、/dev/null、/dev/tty）', en: 'Device files (/dev/sda, /dev/null, /dev/tty)',
      tags: '设备 device', cmd: '', danger: DangerLevel.NORMAL, intents: 'hardware' },
    { path: '/etc', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '系统级配置中心，最重要的配置目录', en: 'System-wide configuration center, the most important config directory',
      tags: '配置 etc config', cmd: '', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/home', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '普通用户家目录（如 /home/alice）', en: 'Home directories of regular users (e.g. /home/alice)',
      tags: '用户 home 家目录', cmd: '', danger: DangerLevel.NORMAL, intents: 'userfile' },
    { path: '/root', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: 'root 用户的家目录（不在 /home 下）', en: 'Home directory of the root user (not under /home)',
      tags: 'root 家目录', cmd: '', danger: DangerLevel.NORMAL, intents: 'userfile' },
    { path: '/lib', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '共享库与内核模块（多软链到 /usr/lib）', en: 'Shared libraries and kernel modules (usually symlinked to /usr/lib)',
      tags: '库 lib library so 模块', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/lib64', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '64 位共享库（多软链到 /usr/lib64）', en: '64-bit shared libraries (usually symlinked to /usr/lib64)',
      tags: '库 lib64 library', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/media', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '可移动介质自动挂载点（U 盘/光盘）', en: 'Auto mount point for removable media (USB sticks, optical discs)',
      tags: '挂载 media u盘 光盘', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/mnt', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '手动临时挂载点', en: 'Manual temporary mount point',
      tags: '挂载 mnt mount', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/opt', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '第三方独立软件（自包含安装）', en: 'Third-party self-contained software',
      tags: '软件 opt 第三方', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/proc', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '虚拟文件系统：进程与内核实时状态（不占磁盘）', en: 'Virtual filesystem: live process & kernel state (uses no disk)',
      tags: '进程 内核 proc virtual 虚拟', cmd: '', danger: DangerLevel.NORMAL, intents: 'process' },
    { path: '/run', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '本次启动以来的运行时数据（pid/socket，替代旧 /var/run）', en: 'Runtime data since boot (pids/sockets; replaces old /var/run)',
      tags: '运行时 run pid socket', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/srv', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '本机服务对外提供的数据（Web/FTP 数据）', en: 'Data served by this machine (web/ftp data)',
      tags: '服务 srv web ftp', cmd: '', danger: DangerLevel.NORMAL, intents: 'servicedata' },
    { path: '/sys', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '虚拟文件系统：设备/驱动/内核对象', en: 'Virtual filesystem: devices, drivers and kernel objects',
      tags: '设备 驱动 sys kernel 虚拟', cmd: '', danger: DangerLevel.NORMAL, intents: 'hardware' },
    { path: '/tmp', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '临时文件，重启常被清空', en: 'Temporary files, usually cleared on reboot',
      tags: '临时 tmp temp', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/usr', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '用户态程序/库/文档（/usr/bin、/usr/lib、/usr/share、/usr/local）', en: 'User-space programs, libs and docs (/usr/bin, /usr/lib, /usr/share, /usr/local)',
      tags: 'usr 程序 local share', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/var', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'fhs',
      zh: '可变数据：日志/缓存/数据库/队列；磁盘写满优先从这里查', en: 'Variable data: logs, caches, databases, queues; check here first when the disk fills up',
      tags: '日志 缓存 var variable 队列', cmd: 'du -xh /var --max-depth=1 | sort -h', danger: DangerLevel.NORMAL, intents: 'logs servicedata' },

    // ===== /etc 系统配置 =====
    { path: '/etc/passwd', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '用户基本信息（UID/GID/家目录/shell）', en: 'User account info (UID/GID/home/shell)',
      tags: '用户 密码 账号 user passwd uid', cmd: 'getent passwd alice', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/shadow', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '密码哈希与过期策略，仅 root 可读', en: 'Password hashes and policies, readable by root only',
      tags: '密码 shadow hash 哈希', cmd: '', danger: DangerLevel.HIGH, intents: 'config' },
    { path: '/etc/group', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '组名与组成员关系', en: 'Group names and membership',
      tags: '组 group gid 用户组', cmd: 'getent group sudo', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/gshadow', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '组密码信息，仅 root 可读', en: 'Group password info, readable by root only',
      tags: '组密码 gshadow', cmd: '', danger: DangerLevel.HIGH, intents: 'config' },
    { path: '/etc/sudoers', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: 'sudo 权限定义；必须用 visudo 编辑，直接改极易锁死自己', en: 'sudo privilege definitions; always edit with visudo or you may lock yourself out',
      tags: 'sudo 提权 visudo 权限', cmd: 'visudo', danger: DangerLevel.HIGH, intents: 'config' },
    { path: '/etc/login.defs', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '账号默认策略（密码有效期、UID 分配范围等）', en: 'Default account policies (password aging, UID ranges)',
      tags: '登录 密码策略 login', cmd: '', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/security/limits.conf', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '用户资源限制（最大打开文件数 nofile、进程数 nproc）', en: 'Per-user resource limits (open files nofile, processes nproc)',
      tags: '限制 limits ulimit nofile nproc 资源', cmd: 'ulimit -n', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/pam.d/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'etc',
      zh: 'PAM 认证栈：各服务（login/sshd/sudo）的可插拔认证配置', en: 'PAM stacks: pluggable authentication config per service (login/sshd/sudo)',
      tags: '认证 pam 登录 鉴权', cmd: '', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/hosts', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '本地主机名/IP 静态映射，优先于 DNS', en: 'Static local hostname/IP mappings, takes precedence over DNS',
      tags: 'dns hosts 域名 解析 ip', cmd: '', danger: DangerLevel.NORMAL, intents: 'network config' },
    { path: '/etc/resolv.conf', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: 'DNS 服务器列表', en: 'DNS resolver configuration',
      tags: 'dns resolv nameserver 域名解析', cmd: '', danger: DangerLevel.NORMAL, intents: 'network config' },
    { path: '/etc/hostname', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '静态主机名', en: 'Static hostname',
      tags: '主机名 hostname', cmd: 'hostnamectl set-hostname web01', danger: DangerLevel.NORMAL, intents: 'network config' },
    { path: '/etc/nsswitch.conf', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '名称解析顺序（files/dns/ldap）', en: 'Name service switch resolution order (files/dns/ldap)',
      tags: '解析 nsswitch 查找顺序', cmd: '', danger: DangerLevel.NORMAL, intents: 'network config' },
    { path: '/etc/netplan/*.yaml', type: PathType.FILE, distro: PathDistro.DEBIAN, cat: 'etc',
      zh: 'Ubuntu 18+ 网络配置（Netplan，渲染后交给 systemd-networkd 执行）', en: 'Ubuntu 18+ network config (Netplan, rendered to systemd-networkd)',
      tags: '网络 netplan ubuntu ip 地址 网卡', cmd: 'netplan apply', danger: DangerLevel.NORMAL, intents: 'network config' },
    { path: '/etc/sysconfig/network-scripts/ifcfg-*', type: PathType.FILE, distro: PathDistro.RHEL, cat: 'etc',
      zh: 'RHEL/CentOS 系网络接口配置（旧版本）', en: 'RHEL/CentOS network interface configs (legacy)',
      tags: '网络 ifcfg rhel centos 网卡 接口', cmd: 'nmcli con show', danger: DangerLevel.NORMAL, intents: 'network config' },
    { path: '/etc/hosts.allow', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: 'TCP Wrapper 允许列表（配合 hosts.deny 使用）', en: 'TCP Wrapper allow list (paired with hosts.deny)',
      tags: 'tcp wrapper 允许 白名单', cmd: '', danger: DangerLevel.NORMAL, intents: 'network config' },
    { path: '/etc/hosts.deny', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: 'TCP Wrapper 拒绝列表；写错可能把自己挡在门外', en: 'TCP Wrapper deny list; mistakes can lock you out',
      tags: 'tcp wrapper 拒绝 黑名单', cmd: '', danger: DangerLevel.CAUTION, intents: 'network config' },
    { path: '/etc/fstab', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '开机挂载表；写错可能导致系统起不来，改完务必先校验', en: 'Boot mount table; errors can break booting, always verify after edits',
      tags: '挂载 fstab mount 开机 启动', cmd: 'findmnt --verify', danger: DangerLevel.HIGH, intents: 'boot config' },
    { path: '/etc/default/grub', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: 'GRUB 内核启动参数；改完需重新生成 GRUB 配置', en: 'GRUB default kernel parameters; regenerate GRUB config after edits',
      tags: 'grub 引导 内核参数 启动', cmd: 'update-grub', danger: DangerLevel.CAUTION, intents: 'boot config' },
    { path: '/etc/systemd/system/*.service', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '管理员自定义的 systemd 服务单元（开机自启在这里配）', en: 'Admin-defined systemd service units (enable startup services here)',
      tags: '服务 systemd service 开机自启 单元', cmd: 'systemctl daemon-reload', danger: DangerLevel.NORMAL, intents: 'boot config' },
    { path: '/usr/lib/systemd/system/*.service', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '软件包安装的 systemd 服务单元（一般不改原件，用 override）', en: 'Package-provided systemd units (override rather than edit)',
      tags: '服务 systemd service 包', cmd: 'systemctl cat nginx', danger: DangerLevel.NORMAL, intents: 'boot config' },
    { path: '/etc/rc.local', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '旧式开机脚本（新系统建议改用 systemd 单元）', en: 'Legacy boot script (prefer systemd units on modern systems)',
      tags: '开机 rc.local 启动脚本', cmd: '', danger: DangerLevel.CAUTION, intents: 'boot config' },
    { path: '/etc/sysctl.conf', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '内核参数主配置（等同写 /proc/sys/；新参数建议放 sysctl.d/）', en: 'Main kernel parameter config (mirrors /proc/sys/; prefer sysctl.d/ drop-ins)',
      tags: '内核参数 sysctl tcp 转发 内核', cmd: 'sysctl -p', danger: DangerLevel.CAUTION, intents: 'config boot' },
    { path: '/etc/sysctl.d/*.conf', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '内核参数分片配置（优先放这里而不是 sysctl.conf）', en: 'Drop-in kernel parameter configs (preferred over sysctl.conf)',
      tags: '内核参数 sysctl 分片 drop-in', cmd: 'sysctl --system', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/profile', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '登录 shell 全局环境脚本', en: 'Global login shell script',
      tags: '环境变量 profile shell 登录', cmd: '', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/bashrc', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '非登录 bash 全局配置（Debian/Ubuntu 为 /etc/bash.bashrc）', en: 'Global non-login bash config (/etc/bash.bashrc on Debian/Ubuntu)',
      tags: 'bashrc bash 别名 alias', cmd: '', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/environment', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '系统级环境变量（只认 KEY=VALUE，不解析命令）', en: 'System-wide env vars (plain KEY=VALUE, no command parsing)',
      tags: '环境变量 environment path 全局', cmd: '', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/profile.d/*.sh', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '登录时自动加载的环境分片脚本', en: 'Environment drop-in scripts sourced at login',
      tags: '环境变量 分片 profile.d', cmd: '', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/crontab', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '系统级 crontab（带运行用户列）', en: 'System crontab (includes run-as user column)',
      tags: '定时 crontab cron 计划任务 调度', cmd: '', danger: DangerLevel.NORMAL, intents: 'cron config' },
    { path: '/etc/cron.d/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'etc',
      zh: '软件包/管理员放置的定时任务分片', en: 'Drop-in cron entries from packages/admins',
      tags: '定时 cron 分片 调度', cmd: '', danger: DangerLevel.NORMAL, intents: 'cron' },
    { path: '/etc/cron.daily/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'etc',
      zh: '每天执行的周期任务（另有 cron.weekly/、cron.monthly/）', en: 'Daily periodic jobs (also cron.weekly/, cron.monthly/)',
      tags: '定时 每日 周期 cron daily weekly monthly', cmd: '', danger: DangerLevel.NORMAL, intents: 'cron' },
    { path: '/etc/apt/sources.list', type: PathType.FILE, distro: PathDistro.DEBIAN, cat: 'etc',
      zh: 'Debian/Ubuntu 软件源主配置', en: 'Main APT sources on Debian/Ubuntu',
      tags: '软件源 apt sources 源', cmd: 'apt update', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/apt/sources.list.d/', type: PathType.DIR, distro: PathDistro.DEBIAN, cat: 'etc',
      zh: 'APT 第三方源分片', en: 'APT third-party sources drop-ins',
      tags: '软件源 apt 源 ppa 镜像', cmd: '', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/yum.repos.d/', type: PathType.DIR, distro: PathDistro.RHEL, cat: 'etc',
      zh: 'RHEL/CentOS（yum/dnf）软件源配置', en: 'RHEL/CentOS yum/dnf repo configs',
      tags: '软件源 yum dnf repo 仓库', cmd: 'dnf repolist', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/logrotate.conf', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: '日志轮转主配置', en: 'Main logrotate configuration',
      tags: '日志轮转 logrotate 切割', cmd: '', danger: DangerLevel.NORMAL, intents: 'logs config' },
    { path: '/etc/logrotate.d/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'etc',
      zh: '各服务自己的日志轮转规则', en: 'Per-service logrotate rules',
      tags: '日志轮转 logrotate 分片', cmd: '', danger: DangerLevel.NORMAL, intents: 'logs config' },
    { path: '/etc/ssh/sshd_config', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: 'SSH 服务端配置（端口/密钥/登录限制）；改完先做语法检查', en: 'SSH server config (port/keys/login policy); syntax-check after edits',
      tags: 'ssh sshd 远程 登录 端口', cmd: 'sshd -t', danger: DangerLevel.CAUTION, intents: 'config network' },
    { path: '/etc/nginx/nginx.conf', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: 'nginx 主配置', en: 'Main nginx configuration',
      tags: 'nginx web 反向代理 负载均衡', cmd: 'nginx -t', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/nginx/conf.d/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'etc',
      zh: 'nginx 扩展配置分片（server 块常放这里）', en: 'nginx drop-in configs (server blocks)',
      tags: 'nginx web conf 配置', cmd: '', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/nginx/sites-enabled/', type: PathType.DIR, distro: PathDistro.DEBIAN, cat: 'etc',
      zh: 'nginx 已启用站点（软链自 sites-available/，Debian 风格）', en: 'Enabled nginx sites (symlinks from sites-available/, Debian style)',
      tags: 'nginx 站点 sites 虚拟主机', cmd: '', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/apache2/', type: PathType.DIR, distro: PathDistro.DEBIAN, cat: 'etc',
      zh: 'Apache 配置目录（Debian/Ubuntu）', en: 'Apache config directory (Debian/Ubuntu)',
      tags: 'apache apache2 web httpd', cmd: 'apachectl configtest', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/httpd/', type: PathType.DIR, distro: PathDistro.RHEL, cat: 'etc',
      zh: 'Apache 配置目录（RHEL/CentOS）', en: 'Apache config directory (RHEL/CentOS)',
      tags: 'apache httpd web 服务器', cmd: 'httpd -t', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/letsencrypt/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'etc',
      zh: 'Let\u0027s Encrypt 证书与续期配置', en: 'Let\u0027s Encrypt certificates and renewal config',
      tags: '证书 https tls ssl certbot 加密', cmd: 'certbot renew --dry-run', danger: DangerLevel.NORMAL, intents: 'config' },
    { path: '/etc/docker/daemon.json', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'etc',
      zh: 'Docker 守护进程配置（镜像加速/数据目录/日志）；改完需重启 docker', en: 'Docker daemon config (mirrors/data-root/log); restart docker after edits',
      tags: 'docker 容器 daemon 镜像 加速', cmd: 'systemctl restart docker', danger: DangerLevel.CAUTION, intents: 'config' },
    { path: '/etc/skel/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'etc',
      zh: '新用户家目录模板（新建用户时复制一份）', en: 'Skeleton for new user home directories (copied at user creation)',
      tags: '模板 skel 新用户 家目录', cmd: '', danger: DangerLevel.NORMAL, intents: 'userfile config' },

    // ===== /var 日志与可变数据 =====
    { path: '/var/log/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'var',
      zh: '日志总目录，排障第一站；磁盘写满优先查 /var 体积', en: 'Log directory, first stop for troubleshooting; check /var size when the disk fills',
      tags: '日志 log 目录 排障', cmd: 'du -xh /var --max-depth=1 | sort -h', danger: DangerLevel.NORMAL, intents: 'logs' },
    { path: '/var/log/syslog', type: PathType.FILE, distro: PathDistro.DEBIAN, cat: 'var',
      zh: '通用系统日志（Debian/Ubuntu）', en: 'General system log (Debian/Ubuntu)',
      tags: '日志 syslog 系统 debian ubuntu', cmd: 'tail -f /var/log/syslog', danger: DangerLevel.NORMAL, intents: 'logs' },
    { path: '/var/log/messages', type: PathType.FILE, distro: PathDistro.RHEL, cat: 'var',
      zh: '通用系统日志（CentOS/RHEL）', en: 'General system log (CentOS/RHEL)',
      tags: '日志 messages 系统 centos rhel', cmd: 'tail -f /var/log/messages', danger: DangerLevel.NORMAL, intents: 'logs' },
    { path: '/var/log/auth.log', type: PathType.FILE, distro: PathDistro.DEBIAN, cat: 'var',
      zh: '认证/授权日志：登录、sudo（Debian/Ubuntu）', en: 'Authentication log: logins, sudo (Debian/Ubuntu)',
      tags: '认证 登录 sudo auth 安全 审计', cmd: 'grep sudo /var/log/auth.log', danger: DangerLevel.NORMAL, intents: 'logs' },
    { path: '/var/log/secure', type: PathType.FILE, distro: PathDistro.RHEL, cat: 'var',
      zh: '认证日志：登录、sudo（RHEL/CentOS）', en: 'Authentication log (RHEL/CentOS)',
      tags: '认证 登录 secure 安全 审计', cmd: '', danger: DangerLevel.NORMAL, intents: 'logs' },
    { path: '/var/log/kern.log', type: PathType.FILE, distro: PathDistro.DEBIAN, cat: 'var',
      zh: '内核日志', en: 'Kernel log',
      tags: '内核 kernel 日志', cmd: '', danger: DangerLevel.NORMAL, intents: 'logs' },
    { path: '/var/log/dmesg', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'var',
      zh: '本次启动的内核环形缓冲快照（驱动/硬件探测）', en: 'Boot kernel ring buffer snapshot (driver/hardware probe)',
      tags: 'dmesg 内核 启动 驱动 硬件', cmd: 'dmesg -T | grep -i error', danger: DangerLevel.NORMAL, intents: 'logs' },
    { path: '/var/log/boot.log', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'var',
      zh: '开机过程服务启动日志', en: 'Boot-time service startup log',
      tags: '启动 boot 日志 服务', cmd: '', danger: DangerLevel.NORMAL, intents: 'logs boot' },
    { path: '/var/log/cron', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'var',
      zh: '定时任务执行日志，cron 没跑先看这里', en: 'Cron execution log, check here when jobs do not run',
      tags: 'cron 定时 日志 调度', cmd: 'grep CRON /var/log/cron', danger: DangerLevel.NORMAL, intents: 'logs cron' },
    { path: '/var/log/wtmp', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'var',
      zh: '登录历史（二进制文件，用 last 查看）', en: 'Login history (binary, view with last)',
      tags: '登录历史 last wtmp 谁', cmd: 'last', danger: DangerLevel.NORMAL, intents: 'logs' },
    { path: '/var/log/btmp', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'var',
      zh: '失败登录记录（二进制，用 lastb 查看）；突然暴增说明被爆破', en: 'Failed login attempts (binary, view with lastb); spikes mean brute force',
      tags: '失败登录 lastb btmp 爆破 安全', cmd: 'lastb | head', danger: DangerLevel.CAUTION, intents: 'logs' },
    { path: '/var/log/lastlog', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'var',
      zh: '每用户最后登录时间（二进制，用 lastlog 查看）', en: 'Last login per user (binary, view with lastlog)',
      tags: '最后登录 lastlog', cmd: 'lastlog | head', danger: DangerLevel.NORMAL, intents: 'logs' },
    { path: '/var/log/nginx/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'var',
      zh: 'nginx 访问与错误日志', en: 'nginx access & error logs',
      tags: 'nginx 日志 access error 访问', cmd: 'tail -f /var/log/nginx/error.log', danger: DangerLevel.NORMAL, intents: 'logs' },
    { path: '/var/log/apache2/', type: PathType.DIR, distro: PathDistro.DEBIAN, cat: 'var',
      zh: 'Apache 访问与错误日志（RHEL 系在 /var/log/httpd/）', en: 'Apache access & error logs (/var/log/httpd/ on RHEL)',
      tags: 'apache 日志 access error 访问', cmd: '', danger: DangerLevel.NORMAL, intents: 'logs' },
    { path: '/var/spool/cron/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'var',
      zh: '用户 crontab 落地文件（crontab -e 编辑的就是这里；Debian 在 crontabs/ 子目录）', en: 'On-disk user crontabs (what crontab -e edits; Debian uses crontabs/ subdir)',
      tags: '定时 crontab 用户 spool', cmd: 'crontab -l', danger: DangerLevel.NORMAL, intents: 'cron' },
    { path: '/var/cache/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'var',
      zh: '应用缓存（apt/yum 包缓存在这里，可安全清理）', en: 'Application caches (apt/yum package caches, safe to clean)',
      tags: '缓存 cache apt yum 清理', cmd: 'apt clean', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/var/lib/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'var',
      zh: '服务持久化状态数据', en: 'Persistent service state data',
      tags: '服务 状态 数据 lib 持久化', cmd: '', danger: DangerLevel.NORMAL, intents: 'servicedata' },
    { path: '/var/lib/mysql/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'var',
      zh: 'MySQL/MariaDB 数据文件目录；误操作会直接丢数据', en: 'MySQL/MariaDB data directory; wrong operations lose data',
      tags: 'mysql mariadb 数据库 数据', cmd: '', danger: DangerLevel.CAUTION, intents: 'servicedata' },
    { path: '/var/lib/postgresql/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'var',
      zh: 'PostgreSQL 数据目录', en: 'PostgreSQL data directory',
      tags: 'postgresql pg 数据库 数据', cmd: '', danger: DangerLevel.CAUTION, intents: 'servicedata' },
    { path: '/var/lib/docker/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'var',
      zh: '容器/镜像/卷元数据（误删丢所有容器）', en: 'Container/image/volume metadata (deleting loses all containers)',
      tags: 'docker 容器 镜像 volume 卷', cmd: 'docker system df', danger: DangerLevel.CAUTION, intents: 'servicedata' },
    { path: '/var/lib/dpkg/', type: PathType.DIR, distro: PathDistro.DEBIAN, cat: 'var',
      zh: 'dpkg 包数据库（Debian/Ubuntu 包状态）', en: 'dpkg package database (Debian/Ubuntu)',
      tags: 'dpkg 包 数据库 状态', cmd: 'dpkg -l | head', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/var/lib/rpm/', type: PathType.DIR, distro: PathDistro.RHEL, cat: 'var',
      zh: 'rpm 包数据库（RHEL/CentOS 包状态）', en: 'rpm package database (RHEL/CentOS)',
      tags: 'rpm 包 数据库 状态', cmd: 'rpm -qa | head', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/var/spool/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'var',
      zh: '队列数据（mail/cron/cups 打印）', en: 'Spooled queues (mail/cron/cups printing)',
      tags: '队列 spool mail 邮件 打印', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/var/tmp/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'var',
      zh: '跨重启保留的临时文件（与 /tmp 的区别）', en: 'Temporary files preserved across reboots (unlike /tmp)',
      tags: '临时 tmp', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/var/www/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'var',
      zh: '常见 Web 根目录（非 FHS 强制，约定俗成）', en: 'Conventional web document root (not mandated by FHS)',
      tags: 'web www 网站 根目录 html 静态', cmd: '', danger: DangerLevel.NORMAL, intents: 'servicedata' },

    // ===== /proc 进程与内核 =====
    { path: '/proc/cpuinfo', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'proc',
      zh: 'CPU 型号/核数/特性', en: 'CPU model, cores and flags',
      tags: 'cpu 处理器 核数', cmd: 'lscpu', danger: DangerLevel.NORMAL, intents: 'process' },
    { path: '/proc/meminfo', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'proc',
      zh: '内存与 swap 实时使用情况', en: 'Live memory & swap usage',
      tags: '内存 memory mem swap', cmd: 'free -h', danger: DangerLevel.NORMAL, intents: 'process' },
    { path: '/proc/loadavg', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'proc',
      zh: '1/5/15 分钟负载均值', en: '1/5/15-minute load average',
      tags: '负载 load 均值 压力', cmd: 'uptime', danger: DangerLevel.NORMAL, intents: 'process' },
    { path: '/proc/uptime', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'proc',
      zh: '系统已运行秒数', en: 'System uptime in seconds',
      tags: '运行时长 uptime 开机时长', cmd: '', danger: DangerLevel.NORMAL, intents: 'process' },
    { path: '/proc/version', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'proc',
      zh: '内核版本与编译信息', en: 'Kernel version and build info',
      tags: '内核 版本 kernel version', cmd: 'uname -r', danger: DangerLevel.NORMAL, intents: 'process' },
    { path: '/proc/cmdline', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'proc',
      zh: '内核启动参数（排查引导/参数问题时看）', en: 'Kernel boot parameters (check when debugging boot args)',
      tags: '启动参数 内核 cmdline grub', cmd: 'cat /proc/cmdline', danger: DangerLevel.NORMAL, intents: 'process boot' },
    { path: '/proc/<PID>/', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'proc',
      zh: '每个进程一个目录：cmdline、exe、fd/、status、environ', en: 'One directory per process: cmdline, exe, fd/, status, environ',
      tags: '进程 pid exe fd environ 环境变量', cmd: 'ls /proc/$$/fd', danger: DangerLevel.NORMAL, intents: 'process' },
    { path: '/proc/net/tcp', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'proc',
      zh: 'TCP 连接表（ss/netstat 的数据源）', en: 'TCP connection table (data source of ss/netstat)',
      tags: 'tcp 连接 网络 connection socket', cmd: 'ss -tunlp', danger: DangerLevel.NORMAL, intents: 'process network' },
    { path: '/proc/sys/', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'proc',
      zh: '可读写的内核参数树（等同 sysctl）', en: 'Readable/writable kernel parameter tree (same as sysctl)',
      tags: '内核参数 sysctl proc sys 可写', cmd: 'sysctl net.ipv4.ip_forward', danger: DangerLevel.CAUTION, intents: 'config process' },

    // ===== /sys 设备与内核对象 =====
    { path: '/sys/class/net/', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'sys',
      zh: '网卡设备视图', en: 'Network interface view',
      tags: '网卡 nic eth net 网络 接口', cmd: 'ip link show', danger: DangerLevel.NORMAL, intents: 'hardware network' },
    { path: '/sys/block/', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'sys',
      zh: '块设备视图', en: 'Block device view',
      tags: '磁盘 块设备 disk block', cmd: 'lsblk', danger: DangerLevel.NORMAL, intents: 'hardware' },
    { path: '/sys/devices/', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'sys',
      zh: '完整设备树（按总线层级组织）', en: 'Full device tree (organized by bus hierarchy)',
      tags: '设备树 devices 硬件 总线', cmd: '', danger: DangerLevel.NORMAL, intents: 'hardware' },
    { path: '/sys/fs/cgroup/', type: PathType.VIRTUAL, distro: PathDistro.BOTH, cat: 'sys',
      zh: 'cgroup 挂载点（容器资源限制的基础）', en: 'cgroup mount point (basis of container resource limits)',
      tags: 'cgroup 容器 限制 资源', cmd: '', danger: DangerLevel.NORMAL, intents: 'process hardware' },

    // ===== /dev 设备文件 =====
    { path: '/dev/null', type: PathType.DEV, distro: PathDistro.BOTH, cat: 'dev',
      zh: '黑洞设备：丢弃一切写入', en: 'Black hole device: discards all writes',
      tags: '黑洞 null 丢弃 静默', cmd: 'cmd > /dev/null 2>&1', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/dev/zero', type: PathType.DEV, distro: PathDistro.BOTH, cat: 'dev',
      zh: '无限零字节流（造空文件/擦除磁盘）', en: 'Endless zero bytes (create empty files/erase disks)',
      tags: 'zero 零 填充 擦除', cmd: 'dd if=/dev/zero of=f.img bs=1M count=100', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/dev/random', type: PathType.DEV, distro: PathDistro.BOTH, cat: 'dev',
      zh: '高质量随机数（熵不足时会阻塞）', en: 'High-quality random (blocks when entropy is low)',
      tags: '随机 random 熵', cmd: '', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/dev/urandom', type: PathType.DEV, distro: PathDistro.BOTH, cat: 'dev',
      zh: '非阻塞伪随机数（日常首选）', en: 'Non-blocking pseudo-random (everyday choice)',
      tags: '随机 urandom', cmd: 'head -c 16 /dev/urandom | od -x', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/dev/tty', type: PathType.DEV, distro: PathDistro.BOTH, cat: 'dev',
      zh: '当前控制终端', en: 'The current controlling terminal',
      tags: '终端 tty console 控制台', cmd: 'tty', danger: DangerLevel.NORMAL, intents: '' },
    { path: '/dev/sda', type: PathType.DEV, distro: PathDistro.BOTH, cat: 'dev',
      zh: '第一块 SCSI/SATA/USB 磁盘（整盘）', en: 'First SCSI/SATA/USB disk (whole disk)',
      tags: '磁盘 sata scsi usb disk', cmd: 'lsblk /dev/sda', danger: DangerLevel.CAUTION, intents: 'hardware' },
    { path: '/dev/nvme0n1', type: PathType.DEV, distro: PathDistro.BOTH, cat: 'dev',
      zh: '第一块 NVMe 固态盘', en: 'First NVMe SSD',
      tags: 'nvme ssd 磁盘 固态', cmd: 'lsblk /dev/nvme0n1', danger: DangerLevel.CAUTION, intents: 'hardware' },
    { path: '/dev/sda1', type: PathType.DEV, distro: PathDistro.BOTH, cat: 'dev',
      zh: '磁盘第一个分区', en: 'First partition of the disk',
      tags: '分区 partition', cmd: 'blkid /dev/sda1', danger: DangerLevel.CAUTION, intents: 'hardware' },
    { path: '/dev/shm', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'dev',
      zh: '共享内存 tmpfs（默认一半物理内存）', en: 'Shared-memory tmpfs (half of RAM by default)',
      tags: '共享内存 shm tmpfs 内存盘', cmd: 'df -h /dev/shm', danger: DangerLevel.NORMAL, intents: '' },

    // ===== 用户家目录 =====
    { path: '~/.bashrc', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'home',
      zh: '交互式 bash 配置（别名/提示符/补全）', en: 'Interactive bash config (aliases/prompt/completion)',
      tags: 'bashrc 别名 alias 补全 提示符', cmd: 'source ~/.bashrc', danger: DangerLevel.NORMAL, intents: 'userfile config' },
    { path: '~/.bash_profile', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'home',
      zh: '登录 shell 配置（RHEL 系；Debian 系多用 ~/.profile）', en: 'Login shell config (RHEL; Debian usually uses ~/.profile)',
      tags: '登录 bash_profile profile shell', cmd: '', danger: DangerLevel.NORMAL, intents: 'userfile config' },
    { path: '~/.profile', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'home',
      zh: '登录 shell 配置（Debian/Ubuntu 风格）', en: 'Login shell config (Debian/Ubuntu style)',
      tags: '登录 profile 环境 shell', cmd: '', danger: DangerLevel.NORMAL, intents: 'userfile config' },
    { path: '~/.bash_history', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'home',
      zh: '命令历史记录', en: 'Command history',
      tags: '历史 history 命令 记录', cmd: 'history | tail', danger: DangerLevel.NORMAL, intents: 'userfile' },
    { path: '~/.ssh/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'home',
      zh: 'SSH 密钥与配置目录（目录权限应为 700，私钥必须 600）', en: 'SSH keys and configs (dir must be 700, private keys 600)',
      tags: 'ssh 密钥 key 目录', cmd: 'chmod 700 ~/.ssh', danger: DangerLevel.CAUTION, intents: 'userfile network' },
    { path: '~/.ssh/id_ed25519', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'home',
      zh: 'ED25519 私钥（泄露等于服务器沦陷，权限务必 600）', en: 'ED25519 private key (leak = server compromised; keep chmod 600)',
      tags: '私钥 密钥 ssh id_ed25519 id_rsa', cmd: 'chmod 600 ~/.ssh/id_ed25519', danger: DangerLevel.CAUTION, intents: 'userfile network' },
    { path: '~/.ssh/authorized_keys', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'home',
      zh: '允许免密登录的公钥列表（一行一个）', en: 'Public keys allowed to log in without a password (one per line)',
      tags: '公钥 免密 登录 authorized_keys', cmd: '', danger: DangerLevel.CAUTION, intents: 'userfile network' },
    { path: '~/.ssh/config', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'home',
      zh: 'SSH 客户端配置（主机别名/默认端口/跳板机）', en: 'SSH client config (host aliases/default port/jump hosts)',
      tags: 'ssh config 别名 主机 跳板', cmd: '', danger: DangerLevel.NORMAL, intents: 'userfile network' },
    { path: '~/.ssh/known_hosts', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'home',
      zh: '已连接主机的指纹记录（指纹变化会拒绝连接）', en: 'Fingerprints of known hosts (login refused when changed)',
      tags: 'known_hosts 指纹 主机', cmd: '', danger: DangerLevel.NORMAL, intents: 'userfile network' },
    { path: '~/.config/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'home',
      zh: 'XDG 标准配置目录（多数 GUI/CLI 工具放这里）', en: 'XDG config directory (most GUI/CLI tools live here)',
      tags: '配置 config xdg 工具', cmd: '', danger: DangerLevel.NORMAL, intents: 'userfile config' },
    { path: '~/.local/bin/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'home',
      zh: '用户自装可执行文件（建议加入 PATH）', en: 'User-installed executables (add to PATH)',
      tags: 'bin path 脚本 可执行 自装', cmd: 'echo $PATH', danger: DangerLevel.NORMAL, intents: 'userfile' },
    { path: '~/.gnupg/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'home',
      zh: 'GPG 密钥环与信任数据库', en: 'GPG keyrings and trust database',
      tags: 'gpg 密钥 签名 加密', cmd: 'gpg --list-keys', danger: DangerLevel.CAUTION, intents: 'userfile' },
    { path: '~/.aws/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'home',
      zh: 'AWS CLI 凭证与配置（credentials 含访问密钥）', en: 'AWS CLI credentials and config (credentials holds access keys)',
      tags: 'aws 云凭证 credentials 密钥', cmd: '', danger: DangerLevel.CAUTION, intents: 'userfile' },
    { path: '~/.kube/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'home',
      zh: 'kubectl 配置与集群凭证（config 等同集群管理员）', en: 'kubectl config and cluster credentials (config = cluster admin)',
      tags: 'kube k8s kubernetes 集群 凭证', cmd: 'kubectl config get-contexts', danger: DangerLevel.CAUTION, intents: 'userfile' },
    { path: '~/.docker/', type: PathType.DIR, distro: PathDistro.BOTH, cat: 'home',
      zh: 'Docker 客户端配置（config.json 存有镜像仓库登录凭证）', en: 'Docker client config (config.json holds registry login)',
      tags: 'docker 容器 登录 凭证', cmd: '', danger: DangerLevel.CAUTION, intents: 'userfile' },
    { path: '~/.vimrc', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'home',
      zh: 'Vim 个人配置', en: 'Personal Vim config',
      tags: 'vim 编辑器 配置', cmd: '', danger: DangerLevel.NORMAL, intents: 'userfile config' },
    { path: '~/.gitconfig', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'home',
      zh: 'Git 全局配置（用户名/邮箱/别名）', en: 'Global Git config (name/email/aliases)',
      tags: 'git 配置 邮箱 别名', cmd: 'git config --global user.name me', danger: DangerLevel.NORMAL, intents: 'userfile config' },
    { path: '~/.npmrc', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'home',
      zh: 'npm 配置（可含 registry 访问 token）', en: 'npm config (may contain registry access token)',
      tags: 'npm node 包 token', cmd: '', danger: DangerLevel.CAUTION, intents: 'userfile config' },
    { path: '~/.cargo/config.toml', type: PathType.FILE, distro: PathDistro.BOTH, cat: 'home',
      zh: 'Rust/Cargo 配置（镜像源/编译目标）', en: 'Rust/Cargo config (mirrors/build targets)',
      tags: 'cargo rust 镜像 编译', cmd: '', danger: DangerLevel.NORMAL, intents: 'userfile config' }
  ];

  static count(): number {
    return PathStore.entries.length;
  }

  /**
   * 组合过滤：关键词按空白分词后 AND 匹配（路径/中英用途/标签/示例命令），
   * 意图键命中 entries 的 intents 字段，cat 限定单个分类；
   * 结果按分类顺序分组返回。
   */
  static filter(query: string, intent: string, cat: string): PathGroup[] {
    const q = query.trim().toLowerCase();
    const tokens: string[] = [];
    if (q !== '') {
      const parts = q.split(' ');
      for (let i = 0; i < parts.length; i++) {
        if (parts[i] !== '') {
          tokens.push(parts[i]);
        }
      }
    }
    const groups: PathGroup[] = [];
    for (let c = 0; c < PathStore.cats.length; c++) {
      const catDef = PathStore.cats[c];
      if (cat !== '' && catDef.key !== cat) {
        continue;
      }
      const matched: PathEntry[] = [];
      for (let i = 0; i < PathStore.entries.length; i++) {
        const e = PathStore.entries[i];
        if (e.cat !== catDef.key) {
          continue;
        }
        if (intent !== '' && !PathStore.hasIntent(e, intent)) {
          continue;
        }
        if (tokens.length > 0 && !PathStore.matchTokens(e, tokens)) {
          continue;
        }
        matched.push(e);
      }
      if (matched.length > 0) {
        groups.push({ cat: catDef, entries: matched });
      }
    }
    return groups;
  }

  private static hasIntent(e: PathEntry, key: string): boolean {
    const parts = e.intents.split(' ');
    for (let i = 0; i < parts.length; i++) {
      if (parts[i] === key) {
        return true;
      }
    }
    return false;
  }

  private static matchTokens(e: PathEntry, tokens: string[]): boolean {
    const blob = `${e.path} ${e.zh} ${e.en} ${e.tags} ${e.cmd}`.toLowerCase();
    for (let i = 0; i < tokens.length; i++) {
      if (!blob.includes(tokens[i])) {
        return false;
      }
    }
    return true;
  }
}
