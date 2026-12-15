# =============================================================================
# wu（192.168.3.18 笔记本）单机 NixOS 配置 · 整合版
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
#   10 用户与会话          11 stateVersion
#
# 本文件 = 原 nix-pc/wu-configuration.nix + nix-pc/shared.nix 的合并结果，
# 语义等价；可用 system.build.toplevel 的 store 路径比对验证。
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
{
  imports = [
    ./hardware-configuration.nix # nixos-generate-config 生成，勿手改
  ];

  # ===========================================================================
  # 1. 引导
  # ===========================================================================
  networking.hostName = "wu";

  # UEFI + systemd-boot
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 5; # 最多保留 5 个启动项
  boot.loader.systemd-boot.consoleMode = "0"; # 0 / 1 / 2 / auto / max / keep

  # ===========================================================================
  # 2. 硬件与显卡
  # ===========================================================================
  # 内存较小(4G)，启用 zram 交换
  zramSwap.enable = true;

  # 显卡：Intel 集显（HD 5500），无需任何声明，内核 i915 自动加载。
  # 如需视频硬件解码可加：
  # hardware.graphics.extraPackages = [ pkgs.intel-media-driver ];

  # ===========================================================================
  # 3. 网络
  # ===========================================================================
  # NetworkManager（无线由 NM/DHCP 管理；本机无静态 IP 需求，有线亦走 NM）
  networking.networkmanager.enable = true;

  # 局域网访问：SSH + mDNS
  # 允许局域网内其它机器 ssh/scp/rsync 访问本机（openssh 模块默认自动放行 22 端口）
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = true; # 更安全的做法是改用密钥登录
  };

  # 让其它机器能用 <主机名>.local 这样的主机名访问本机（mDNS）
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
    #publish = {
    #  enable = true;
    #  addresses = true;
    #  workstation = true;
    #};
    settings.publish = {
      "disable-publishing" = false;
      publish-addresses = true;
      publish-workstation = true;
    };
  };

  # ===========================================================================
  # 4. 存储
  # ===========================================================================
  # 数据盘挂载（本机 sda2，NTFS；Windows 共享数据分区）
  boot.supportedFilesystems = [ "ntfs" ];
  fileSystems."/mnt/Data2" = {
    device = "/dev/disk/by-uuid/2BC0359441F3FA49";
    fsType = "ntfs3";
    options = [
      "defaults"
      "nofail"
      "noatime"
      "windows_names"
      "uid=1000"
    ];
  };

  # ===========================================================================
  # 5. 桌面环境：niri / umbriel / Noctalia Greeter
  # ===========================================================================
  programs.niri.enable = true;

  # Umbriel（Noctalia 家族 Wayland 合成器，与 niri 并存）
  # 包与模块均来自官方 flake（flake.nix 的 umbriel 输入，cachix 分支，命中 noctalia.cachix.org 免编译）。
  # 模块自带 disabledModules 禁用 nixpkgs 同名模块避免冲突；自动补 polkit/dconf/graphical-desktop，
  # 注册 "Umbriel" 会话（Greeter 登录界面可选），portal 后端一并装好。该会话无 XWayland（纯 Wayland）。
  programs.umbriel.enable = true;

  # 登录管理器：greetd + Noctalia Greeter（官方版式登录界面，风格与桌面 noctalia 一致）
  # 模块自动完成：启用 greetd、创建 greeter 用户与状态目录、AccountsService(头像)、polkit；
  # greeter 包由 noctalia-greeter flake 自带构建（flake.nix 中已加该输入）。
  # 注意：不能同时保留 services.greetd.settings.default_session.command（会覆盖本 greeter），
  #       也不能留 tuigreet/gtkgreet 等其它 greeter——一台机器只应启用一个 greeter。
  services.displayManager.noctalia-greeter = {
    enable = true;
    # 可选：允许 yang 在 noctalia shell 里同步壁纸/光标外观到登录界面时免密授权
    # passwordless-sync-users = [ "yang" ];
  };
  # 见官方 Wiki：避免默认 PATH 注入影响 niri 会话
  systemd.user.services.niri.enableDefaultPath = false;

  # 备选：GDM（如 greetd 有问题可换用下面这行，二选一）
  # services.displayManager.gdm.enable = true;

  # ===========================================================================
  # 6. 输入法与字体
  # ===========================================================================
  time.timeZone = "Asia/Shanghai";
  i18n.defaultLocale = "zh_CN.UTF-8";

  # 输入法：fcitx5
  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5.addons = with pkgs; [
      fcitx5-rime
      fcitx5-gtk
      qt6Packages.fcitx5-configtool
    ];
  };
  # Wayland 原生应用走输入法协议，无需 GTK_IM_MODULE/QT_IM_MODULE；
  # XMODIFIERS 供 XWayland 应用使用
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
  # 浏览器
  programs.firefox.enable = true;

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
    qt6Packages.qt6ct # Qt6 平台主题插件：应用 ~/.config/qt6ct/colors 配色（fcitx5-configtool 等 Qt 应用）

    # --- 频道归属（2026-12-15 按「stable 版本相同 = 纯负担」重排） ---
    # 回 stable：版本与 unstable / master 一致，留在 unstable 只会让每次 update 多滚一层，
    # 且多一份 nixpkgs 求值（内存 4G 的机器上更明显）。若 stable 版本落后到不可接受，
    # 单包改回 pkgs-unstable.<pkg> 即可，不必动整个 input。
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
  ];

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

  # ===========================================================================
  # 8. 系统服务
  # ===========================================================================
  # 打印：CUPS（支持局域网打印机）
  # 建议：本机不用打印机时整块删掉，gutenprint 的依赖闭包不小。
  services.printing.enable = true;
  services.printing.drivers = with pkgs; [
    gutenprint
  ];

  # Noctalia 功能依赖（wifi/蓝牙/电池/电源插件）
  services.upower.enable = true;
  services.power-profiles-daemon.enable = true;
  hardware.bluetooth.enable = true; # 无蓝牙/电池的机器开着也无害

  # 授权弹窗（polkit）与密钥环（secret service）
  security.polkit.enable = true;
  services.gnome.gnome-keyring.enable = true;

  # Flatpak
  services.flatpak.enable = true;
  # packages = [ "org.example.App" ];   # 需声明式预装时在此列包 id

  # AppImage(binfmt 注册,直接 ./xxx.AppImage 运行)
  #programs.appimage = {
  #  enable = true;
  #  binfmt = true;
  #};

  # Docker（daemon + 国内镜像加速 + 每周自动清理）
  #  virtualisation.docker = {
  #   enable = true;
  #   autoPrune = {
  #     enable = true;
  #     dates = "weekly";
  #     flags = [ "--all" ];
  #  };
  #  daemon.settings = {
  #   registry-mirrors = [
  #    "https://docker.m.daocloud.io"
  #    "https://docker.1ms.run"
  #  ];
  #};
  #};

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

  # 按时间删旧代的 GC 已让位给下面的按代数保留（与 desktop 对齐，2026-12-12）
  #nix.gc = {
  #  automatic = true;
  #  dates = "weekly";
  #  options = "--delete-older-than 7d";
  #};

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
  # 国内镜像只放这里，永不写进 flake.nix 的 input（2026-12-15 固化原则）
  #   理由：镜像返回 200 直接给文件、不返回 302/rev，lock 只能记 narHash；镜像一 rsync
  #   内容滚动，hash 永久失配（nix-channels 三次炸的根因）。substituters 只取二进制
  #   缓存，命中与否都由官方签名 + narHash 校验，不参与 lock，安全。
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
  # fish：CachyOS 时期的终端体验（灰字自动建议/智能 Tab 补全/语法高亮）来自它，换 NixOS 后显式声明回来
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
    # 初始密码（首次登录后建议执行 passwd 修改）
    initialPassword = "changeme";
  };
  # 允许 wheel 组使用 sudo（默认 true，显式写出便于理解）
  security.sudo.wheelNeedsPassword = true;

  # ===========================================================================
  # 11. stateVersion
  # ===========================================================================
  # 与安装时使用的 NixOS 版本一致（ISO: nixos-graphical-26.05.13936... → "26.05"），
  # 安装后不要随意修改！
  system.stateVersion = "26.05";
}
