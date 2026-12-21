# =============================================================================
# desktop（10.10.10.2）单机 NixOS 配置 · 整合版
# -----------------------------------------------------------------------------
# 自包含：本文件含本机全部手写配置，不 import 任何跨机共享模块。
#   flake.nix                    输入源 + nixosSystem 装配
#   configuration.nix            本文件
#   hardware-configuration.nix   nixos-generate-config 产物（勿手改）
#   home.nix + niri/ umbriel/    home-manager 用户层
#
# 分区按「开机到桌面」的因果链排列，顺序阅读即可理解整机：
#    1 引导                 2 硬件与显卡        3 网络
#    4 存储                 5 桌面环境          6 输入法与字体
#    7 应用与工具           8 系统服务          9 Nix 与 GC
#   10 用户与会话          11 本机特化服务     12 stateVersion
#
# 本文件 = 原 nix-pc/desktop-configuration.nix + nix-pc/shared.nix 的合并结果，
# 语义等价；可用 system.build.toplevel 的 store 路径逐字符比对验证。
# 可选优化一律以「建议：」注释标出，未改变任何行为。
# =============================================================================
{
  config,
  lib,
  pkgs,
  pkgs-unstable,
  pi-pkg,
  ...
}:
let
  # NFS 挂载点（NAS 侧为 /mnt/nas/<同名>）。三处 options 完全一致，故集中声明，
  # 避免手抄三份后漏改其中一份。
  nfsMounts = [
    "company"
    "family"
    "runtine" # 照抄 NAS 侧真实目录名；疑似 runtime 拼错，勿「顺手修正」
  ];
  nfsOptions = [
    "_netdev"
    "nofail"
    "noatime"
    "x-systemd.automount"
    "x-systemd.idle-timeout=600"
    "x-systemd.mount-timeout=15"
    "vers=4.2"
  ];
in
{
  imports = [
    ./hardware-configuration.nix # nixos-generate-config 生成，勿手抄
  ];

  # ===========================================================================
  # 1. 引导
  # ===========================================================================
  networking.hostName = "desktop";

  # UEFI + systemd-boot（Windows 双系统共存；p5 作 NixOS 的 ESP，不碰 p1）
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 3; # 最多保留 3 个启动项

  # ===========================================================================
  # 2. 硬件与显卡
  # ===========================================================================
  # 24G 内存：不启用 zram。
  #
  # 蓝牙：无蓝牙硬件可删下面一行，省掉 bluetoothd。
  hardware.bluetooth.enable = true;

  # NVIDIA RTX 5060 Ti（Blackwell，纯独显台式机）
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.nvidia = {
    modesetting.enable = true; # Wayland/niri 必需
    open = true; # Blackwell 必须（专有内核模块不支持 RTX 50 系）
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.stable; # 需 570+；若需最新 CUDA 再评估 beta
    powerManagement.enable = true; # Wayland 下休眠/唤醒黑屏的常见对策
    powerManagement.finegrained = false; # 纯独显台式机
  };
  # 可选退路：specialisation 一个 nouveau/无驱动 项，驱动翻车时从启动菜单进入救援。

  # ===========================================================================
  # 3. 网络
  # ===========================================================================
  # 无线由 NetworkManager/DHCP 管理
  networking.networkmanager.enable = true;

  # rtw89 无线网卡（RTL8852BE）三项调优：
  # 1) 关闭 802.11 省电（PS）。台式机市电供电，PS 省的 0.2-0.8W 对整机无意义；
  #    射频休眠后要等下次信标才唤醒，ping 网关会偶发 10-100ms 尖峰。写在模块参数
  #    层是全局兜底（NM 的 wifi.powersave=2 只管 NM 管理的连接）。
  # 2) 关闭 PCIe ASPM（L1/L1SS）：链路空闲进低功耗态，唤醒延迟导致抖动。2026-12-18
  #    实测（PS 已关、ASPM 仍开、country 00）：网关 ping avg 44ms / max 206ms、
  #    公网下载 48-53Mbps、TX PHY 仅 HE-NSS1 34Mbps，故关掉 ASPM。
  # 3) 监管域 CN：country 00（world）下 5GHz 多信道 PASSIVE-SCAN、功率上限被压，
  #    设 CN 让 5G 扫描/漫游与功率上限按国内规则正常化。
  boot.kernelParams = [ "cfg80211.ieee80211_regdom=CN" ];
  boot.extraModprobeConfig = ''
    options rtw89_core disable_ps_mode=1
    options rtw89_pci disable_aspm_l1=1 disable_aspm_l1ss=1
  '';

  # 有线 enp131s0：固定 10.10.10.2，脱离 NM 管理（NM 继续管无线）
  networking.networkmanager.unmanaged = [ "enp131s0" ];
  networking.interfaces.enp131s0.useDHCP = false;
  networking.interfaces.enp131s0.ipv4.addresses = [
    {
      address = "10.10.10.2";
      prefixLength = 24;
    }
  ];

  # SSH：允许局域网内其它机器 ssh/scp/rsync 访问本机（openssh 模块自动放行 22 端口）
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = true; # 建议：改用密钥登录后置为 false
  };

  # mDNS：让其它机器能用 <主机名>.local 这样的主机名访问本机
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
    settings.publish = {
      "disable-publishing" = false;
      publish-addresses = true;
      publish-workstation = true;
    };
  };

  # 防火墙：本文件不声明全局 firewall，NixOS 默认启用（ssh 由 openssh 模块自动放行）。
  # 本机额外对外端口集中在第 11 段与对应服务同处声明，避免「服务注释掉了端口还开着」。

  # ===========================================================================
  # 4. 存储：NFS 自动挂载（NAS 10.10.10.1）
  # ===========================================================================
  boot.supportedFilesystems = [ "nfs" ];

  # 10.10.10.0/24 的直连路由只随有线静态 IP 产生 → 去往 NAS 的流量（NFS）只走有线，
  # 无线网上永远不存在这条路由；有线断开时挂载失败（nofail），不漂移到无线。
  fileSystems = lib.listToAttrs (
    map (
      n:
      lib.nameValuePair "/mnt/${n}" {
        device = "10.10.10.1:/mnt/nas/${n}";
        fsType = "nfs";
        options = nfsOptions;
      }
    ) nfsMounts
  );

  # ===========================================================================
  # 5. 桌面环境：niri / umbriel / Noctalia Greeter
  # ===========================================================================
  programs.niri.enable = true;
  programs.umbriel.enable = true;

  # 登录管理器：greetd + Noctalia Greeter（官方版式登录界面，风格与 noctalia 一致）
  # 模块自动完成：启用 greetd、创建 greeter 用户与状态目录、AccountsService(头像)、polkit；
  # greeter 包由 noctalia-greeter flake 自带构建（flake.nix 中已加该输入）。
  # 注意：不能同时保留 services.greetd.settings.default_session.command（会覆盖本 greeter），
  #       也不能留 tuigreet/gtkgreet 等其它 greeter——一台机器只应启用一个 greeter。
  services.displayManager.noctalia-greeter.enable = true;
  # 可选：允许 yang 在 noctalia shell 里同步壁纸/光标外观到登录界面时免密授权
  #  passwordless-sync-users = [ "yang" ];
  # 备选：GDM（如 greetd 有问题可换用下面这行，二选一）
  # services.displayManager.gdm.enable = true;

  # 见官方 Wiki：避免默认 PATH 注入影响 niri 会话
  systemd.user.services.niri.enableDefaultPath = false;

  # ===========================================================================
  # 6. 输入法与字体
  # ===========================================================================
  time.timeZone = "Asia/Shanghai";
  i18n.defaultLocale = "zh_CN.UTF-8";

  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5.addons = with pkgs; [
      fcitx5-rime
      fcitx5-gtk
      qt6Packages.fcitx5-configtool
    ];
  };
  # Wayland 原生应用走输入法协议，无需 GTK_IM_MODULE/QT_IM_MODULE；XMODIFIERS 供 XWayland 应用使用
  environment.variables.XMODIFIERS = "@im=fcitx";
  # Qt 应用跟随桌面配色：qt6ct 先试（Qt6 应用），回落 qt5ct（Qt5 应用）
  environment.variables.QT_QPA_PLATFORMTHEME = "qt6ct:qt5ct";

  # 中文字体
  fonts.packages = with pkgs; [
    noto-fonts-cjk-sans
    noto-fonts-cjk-serif
    source-han-sans # 思源黑体
    source-han-serif # 思源宋体
    lxgw-wenkai # 霞鹜文楷
    noto-fonts-color-emoji
  ];

  # ===========================================================================
  # 7. 应用与工具
  # ===========================================================================
  programs.firefox.enable = true;

  # 文件管理器：Thunar + U 盘/可移动设备支持
  programs.thunar.enable = true;
  programs.thunar.plugins = with pkgs; [
    thunar-volman # 可移动设备自动管理（插入 U 盘时挂载/弹出）
    # thunar-archive-plugin 已移除（2026-11-25）：其右键功能依赖 .tap wrapper，官方仅带
    # ark/engrampa/file-roller/peazip，xarchiver/file-roller 方案要么不支持要么多拖 943MB 依赖。
    # 压缩/解压改由 uca.xml 自定义动作承担（zip-here 压缩 + unar 解压），零额外依赖。
  ];
  services.gvfs.enable = true; # 回收站、挂载集成（Thunar 依赖）
  services.tumbler.enable = true; # 缩略图服务
  services.udisks2.enable = true; # 磁盘/U 盘挂载后端

  # Flatpak
  services.flatpak.enable = true;
  # packages = [ "org.example.App" ];   # 需声明式预装时在此列包 id

  # 系统包：按用途分组，不排序（排序会让每次加包产生大片 diff 噪音）
  environment.systemPackages = with pkgs; [
    # --- 终端与桌面基础 ---
    git
    btop
    wget
    pciutils
    usbutils
    xwayland-satellite # niri 的 XWayland 兼容层
    alacritty # niri 默认 Super+T 打开的终端；也是 helix.desktop 的启动终端
    fuzzel # niri 默认 Super+D 应用启动器兜底
    adw-gtk3 # GTK3 暗色基础主题（noctalia App Theming GTK 模板前置）
    adwaita-icon-theme # GTK 图标主题（缺失时回退 hicolor）
    glib # 提供 gsettings，用于应用 GTK 主题设置
    libsForQt5.qt5ct # Qt5 平台主题插件：应用 noctalia 生成的 ~/.config/qt5ct/colors 配色
    qt6Packages.qt6ct # Qt6 平台主题插件：应用 ~/.config/qt6ct/colors 配色
    llama-cpp-cuda
    # --- 频道归属（2026-12-15 按「stable 版本相同 = 纯负担」重排，与 wu 同判据） ---
    # 回 stable：版本与 unstable / master 一致，留在 unstable 只会让每次 update 多滚一层，
    # 且多一份 nixpkgs 求值。若 stable 版本落后到不可接受，单包改回 pkgs-unstable.<pkg>
    # 即可，不必动整个 input。
    # wechat 原先单开 nixpkgs-wechat（钉 master 滚动分支）——输入本身就是移动靶，
    # 且 stable 主干版本已与之一致，2026-12-15 撤掉该 input，回 stable 频道。
    pkgs.wechat # 微信 Linux 官方客户端 (unfree)
    pkgs.wpsoffice-cn # WPS Office 中文版 (unfree)
    pkgs.obsidian # Obsidian (unfree)
    # 留 unstable：stable 无对应 backport，回迁会降级或构建失败
    pkgs-unstable.noctalia
    pkgs-unstable.opencode
    pi-pkg # pi coding agent（官方 flake stable 分支；升级只动 flake.lock 的 pi 节点）

    # --- 压缩/解压 ---
    unar # 解压：自动识别 Windows zip 的 GBK 文件名，零乱码（含 RAR 支持）
    zip # Windows 互传压缩
    p7zip # .7z 格式命令行
    zstd # 本地备份打包（tar -I zstd）

    # --- Thunar 右键动作后端（与 home.nix 的 uca.xml 配套） ---
    (writeShellScriptBin "zip-here" ''
      # Thunar「压缩为 zip」后端：cd 到选中文件目录，用 basename 打包（正确处理空格/多选/目录）
      dir=$(dirname "$1"); cd "$dir" || exit 1
      base=$(basename "$1"); base="''${base%.*}"   # 归档名取第一个文件的主名
      files=(); for f in "$@"; do files+=("$(basename "$f")"); done
      exec zip -r "$base.zip" "''${files[@]}"
    '')
    (writeShellScriptBin "terminal-here" ''
      # Thunar「在此处打开终端」（Thunar 4.20 已移除内置项，改由 uca.xml 动作承担）：
      # $1 = %d（首文件目录 / 空白处右键时为当前目录），$2... = %F（选中文件）
      target=$1
      if [ $# -ge 2 ] && [ -d "$2" ]; then target=$2; fi   # 右键目录时打开该目录本身
      exec alacritty --working-directory "$target"
    '')

    # --- 本机特化：开机唤醒 NAS（第 11 段 wake-nas 服务调用） ---
    # 顺序保持在列表末尾，与原配置（shared 列表 + 主机文件追加）一致。
    wakeonlan
  ];

  # ===========================================================================
  # 8. 系统服务
  # ===========================================================================
  # 打印：CUPS（支持局域网打印机）。
  # 建议：本机不用打印机时整块删掉，gutenprint 的依赖闭包不小。
  services.printing.enable = true;
  services.printing.drivers = with pkgs; [
    gutenprint
  ];

  # Noctalia 功能依赖（wifi/蓝牙/电池/电源插件）
  services.upower.enable = true;
  services.power-profiles-daemon.enable = true;

  # 授权弹窗（polkit）与密钥环（secret service）
  security.polkit.enable = true;
  services.gnome.gnome-keyring.enable = true;

  # ===========================================================================
  # 9. Nix 与 GC
  # ===========================================================================
  # Flake 支持（Noctalia 需要用到）
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  # 允许安装专有软件（如 wechat）
  nixpkgs.config.allowUnfree = true;

  # 防 rebuild 炸：GC 不删构建依赖（含 flake input 源码）
  # 没有这两项时，nix-gc-generations 一跑就把 input 源码 GC 掉，下次求值被迫重下；
  # 若该 input 是滚动 URL，重下的内容已变 → narHash mismatch（2026-12-05/10/11 三次炸）。
  nix.settings.keep-outputs = true;
  nix.settings.keep-derivations = true;

  # 按数量保留最近 3 个系统代并 GC
  systemd.services.nix-gc-generations = {
    description = "Keep only the last 3 system generations, then GC";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "nix-gc-gens" ''
        ${pkgs.nix}/bin/nix-env -p /nix/var/nix/profiles/system --delete-generations +3
        ${pkgs.nix}/bin/nix-collect-garbage
      '';
    };
  };
  systemd.timers.nix-gc-generations = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "weekly";
      Persistent = true; # 关机错过的话，开机补跑
      RandomizedDelaySec = "1h";
    };
  };

  # SJTU / USTC 镜像与官方缓存使用相同签名，默认受信密钥即可
  nix.settings.substituters = [
    "https://mirror.tuna.tsinghua.edu.cn/nix-channels/store"
    "https://mirror.sjtu.edu.cn/nix-channels/store"
    "https://mirrors.ustc.edu.cn/nix-channels/store"
    "https://cache.nixos.org"
    # noctalia 官方二进制缓存（unstable 版对应包优先从这里拉，免本地编译）
    "https://noctalia.cachix.org"
  ];
  nix.settings.extra-trusted-public-keys = [
    "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
  ];

  # ===========================================================================
  # 10. 用户与会话
  # ===========================================================================
  # fish：灰字自动建议/智能 Tab 补全/语法高亮
  programs.fish.enable = true;

  users.users.yang = {
    isNormalUser = true;
    shell = pkgs.fish;
    description = "yang";
    extraGroups = [
      "wheel"
      "networkmanager"
      # "docker" # docker daemon 停用后组不存在，恢复 Docker 时一并解开
    ];
    # 建议：三机均已登录过，initialPassword 只在用户不存在时生效，
    # 可删掉下面一行（删后 toplevel 哈希会变，属预期，不影响已有账号）。
    initialPassword = "changeme";
  };
  # 允许 wheel 组使用 sudo（默认 true，显式写出便于理解）
  security.sudo.wheelNeedsPassword = true;

  # ===========================================================================
  # 11. 本机特化服务
  # ===========================================================================
  # --- 11.1 开机自动唤醒 NAS（10.10.10.1，仅 desktop 承担此职责） ---
  # NAS（192.168.3.9，有线 eno1 MAC 1c:69:7a:49:52:1c）每天 23:00 自动 suspend；
  # desktop 每次开机经 enp131s0 直连发 WOL 魔术包唤醒它。直连不经过路由/交换机，包必达。
  # 注意：目标必须写广播 10.10.10.255，不能写 10.10.10.1 —— NAS 睡眠时 ARP 无法解析，
  # 单播魔术包会被内核丢弃（曾因此开机唤醒失效，2026-11-28 复盘）。
  # wakeonlan 包见第 7 段 systemPackages；服务以 root 跑。
  systemd.services.wake-nas = {
    description = "Send WOL magic packet to NAS at boot";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # 2026-12-05 复盘：network-online.target 在 enp131s0 carrier up 之前就达成
      # （enp131s0 被 NetworkManager 标记为 unmanaged，nm-online -s -q 不等它）。
      # 此时 wakeonlan 的 sendto() 会成功，但物理链路未 up，帧不会真正上线，
      # NAS 收不到魔术包。故先等 carrier=1（最多 30 秒）再发。
      ExecStartPre = "${pkgs.writeShellScript "wait-enp131s0-up" ''
        for ((i = 0; i < 150; i++)); do
          if [[ -r /sys/class/net/enp131s0/carrier ]] && read -r carrier < /sys/class/net/enp131s0/carrier && [[ "$carrier" == 1 ]]; then
            exit 0
          fi
          ${pkgs.coreutils}/bin/sleep 0.2
        done
        echo "wake-nas: enp131s0 carrier not up after 30s, skip WOL" >&2
        exit 1
      ''}";
      ExecStart = "${pkgs.wakeonlan}/bin/wakeonlan -i 10.10.10.255 -p 9 1c:69:7a:49:52:1c";
      ExecStartPost = "${pkgs.wakeonlan}/bin/wakeonlan -i 10.10.10.255 -p 7 1c:69:7a:49:52:1c";
    };
  };

  # --- 11.2 本地大模型 ollama（当前停用） ---
  # 现状：服务整段注释、包未装；但 11434 端口仍对本机有线直连口放行（与原配置一致）。
  # 启用时：解开下面整块 + 保留端口放行；停用时：两者一起删，勿留半残状态。
  # 数据目录 /var/lib/ollama（换装时把旧 ~/.ollama 整目录 rsync 到 /var/lib/private/ollama/）。
  # 调用方：本机 pi/opencode（127.0.0.1）+ NAS 的 docker octop（10.10.10.1 → 10.10.10.2 直连）。
  # 11434 仅在有线直连口放行；无线口不暴露。
  networking.firewall.interfaces.enp131s0.allowedTCPPorts = [ 11434 ];

  # ollama-cuda：CUDA 运行库（cudart/libcublas/cccl…）随服务闭包整套而入，无全局 cuda、无 nvcc；
  # NVIDIA 内核模块与 libcuda 由第 2 段 hardware.nvidia 提供——二者缺一则 ollama 静默回退 CPU。
  # 分层锁定：驱动/内核随 stable 主干；ollama+CUDA 运行库随 nixpkgs-unstable 的 rev（flake.lock 各自独立）。
  # 两层接口 = libcuda.so + /dev/nvidia*，由 NVIDIA minor version compatibility 保证
  # （stable 580 驱动满足 Blackwell≥570 与 CUDA 13≥580）。
  # 若未来 unstable ollama 要求更高驱动：退路 nvidiaPackages.beta（stable 内）或锁 ollama rev 不 update。
  # 环境变量继承自 CachyOS 用户级单元，是 8G 显存跑 9B @32k 的调优组合（flash-attn + q8_0 KV），勿随意改。
  #services.ollama = {
  #  enable = true;
  #  package = pkgs-unstable.ollama-cuda; # 应用层借 unstable，与驱动/内核分层
  #  host = "0.0.0.0"; # 127.0.0.1 与 10.10.10.2 同时可达
  #  environmentVariables = {
  #    OLLAMA_CONTEXT_LENGTH = "32768";
  #    OLLAMA_KEEP_ALIVE = "15m";
  #    OLLAMA_NUM_PARALLEL = "1";
  #    OLLAMA_MAX_LOADED_MODELS = "1";
  #    OLLAMA_FLASH_ATTENTION = "1";
  #    OLLAMA_KV_CACHE_TYPE = "q8_0";
  #    OLLAMA_NOPRUNE = "1";
  #  };
  #};

  # --- 11.3 UPS：netclient，监控 NAS 上的 tgbox（山特 TG-BOX 850） ---
  # UPS 的 USB 通讯口接在 NAS（10.10.10.1，netserver + usbhid-ups）；本机不接 USB，
  # 只跑 upsmon 经 3493 读取状态。NAS 判定断电（FSD）时通知本机一并关机。
  # 注意：NAS 每天 23:00 自动 suspend 后 upsd 下线，本机届时会 NOCOMM，属预期。
  power.ups = {
    enable = true;
    mode = "netclient"; # 只起 upsmon，不跑驱动与 upsd
    upsmon.monitor.tgbox = {
      system = "tgbox@10.10.10.1";
      powerValue = 1;
      user = "desktop";
      passwordFile = "/etc/nut-secret/desktop.pass";
      type = "secondary"; # 非主控节点，只接收 FSD
    };
    upsmon.settings = {
      FINALDELAY = 0;
      NOCOMMWARNTIME = 600; # NAS 夜间 suspend 期间失联，不必频繁告警
    };
  };
  # 密码文件需手工创建（内容与 NAS 侧 users.desktop 的密码一致）：
  #   sudo install -d -m 700 /etc/nut-secret
  #   printf %s 'DESKTOP-PASS' | sudo tee /etc/nut-secret/desktop.pass >/dev/null
  #   sudo chmod 400 /etc/nut-secret/desktop.pass

  # ===========================================================================
  # 12. stateVersion
  # ===========================================================================
  # 以该机安装 ISO 的版本为准（26.11 统一换装时改为 "26.11"），安装后不要随意修改。
  system.stateVersion = "26.05";
}
