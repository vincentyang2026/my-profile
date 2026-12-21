# ibm（192.168.3.12，ThinkPad i5-7200U / 8G / Intel HD 620）单机 NixOS 配置 · 自包含
# -----------------------------------------------------------------------------
# v3（2026-12-15）：应用频道归属重排 —— obsidian 回 stable（1.15.1 与 unstable 同版本），
#   unstable 只留 noctalia / opencode；wechat / wps 本机不装（注释保留，按需解开）。
# v2（2026-12-13）：原 shared.nix 的多机共享内容整体并入本文件，ibm 目录自此自包含——
#   以后只改本目录，不再牵动 wu / desktop。shared.nix 同时从仓库删除。
#   文件名沿用拆分母版（/etc/nixos）的 arrangement：主机段 + 共享段合为一体。
# 部署：sudo nixos-rebuild switch --flake ~/my-profile/nixos/ibm#ibm
{
  config,
  lib,
  pkgs,
  pkgs-unstable,
  pi-pkg,
  # flake.nix 经 specialArgs 下发的 flake 输入源码路径，用于钉成 GC root（见第 11 节）
  flakeInputPaths ? [ ],
  ...
}:

{
  imports = [
    ./hardware-configuration.nix # 本机硬件扫描结果（p5 ESP F9D6-17B0 / p6 btrfs e0112cc5…，无磁盘 swap）
  ];

  # ===========================================================================
  # 1. 主机基础：引导、内存、数据盘、代数（机型相关）
  # ===========================================================================

  networking.hostName = "ibm";

  ############ UEFI + systemd-boot ############
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 3; # 最多保留 3 个启动项
  boot.loader.systemd-boot.consoleMode = "0"; # 0 / 1 / 2 / auto / max / keep

  ############ zram ############
  # 内存 8G：zram 作 OOM 兜底保留（原注释"内存较小(4G)"系从 wu 拷贝的遗留，已修正）
  zramSwap.enable = true;

  ############ 数据盘挂载（本机 nvme0n1p4，卷标"数据盘"） ############
  # p3（win10 系统）是 Windows C:，不挂载；只挂数据盘。挂载点沿 wu 命名风格。
  boot.supportedFilesystems = [ "ntfs" ];
  fileSystems."/mnt/Data" = {
    device = "/dev/disk/by-uuid/1AC205FAC205DAC1";
    fsType = "ntfs3";
    options = [
      "defaults"
      "nofail"
      "noatime"
      "windows_names"
      "uid=1000"
    ];
  };
  # 有线 enp0s31f6 闲置不用，无静态 IP/NFS 需求（NetworkManager 管无线即可）。

  ############ 显卡 ############
  # Intel HD 620 集显：无需声明，i915 自动加载。如需视频硬解可加：
  # hardware.graphics.extraPackages = [ pkgs.intel-media-driver ];

  # 本机已在 26.05 安装；26.11 统一升级时改为 "26.11"，安装代数不变原则
  system.stateVersion = "26.11";

  # ===========================================================================
  # 2. 网络：NetworkManager + SSH + mDNS
  # ===========================================================================

  networking.networkmanager.enable = true;

  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = true; # 更安全的做法是改用密钥登录
  };

  # 让其它机器能用 <主机名>.local 访问本机（mDNS）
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

  # ===========================================================================
  # 3. 打印、时区、本地化
  # ===========================================================================

  services.printing.enable = true;
  services.printing.drivers = with pkgs; [ gutenprint ];

  time.timeZone = "Asia/Shanghai";
  i18n.defaultLocale = "zh_CN.UTF-8";

  # ===========================================================================
  # 4. 桌面：niri / umbriel / Noctalia Greeter
  # ===========================================================================

  programs.niri.enable = true;

  # Umbriel（Noctalia 家族 Wayland 合成器，与 niri 并存）
  # 包与模块均来自官方 flake（flake.nix 的 umbriel 输入，cachix 分支，命中 noctalia.cachix.org 免编译）。
  # 模块自带 disabledModules 禁用 nixpkgs 同名模块避免冲突；自动补 polkit/dconf/graphical-desktop，
  # 注册 "Umbriel" 会话（Greeter 登录界面可选），portal 后端一并装好。该会话无 XWayland（纯 Wayland）。
  programs.umbriel.enable = true;

  # 登录管理器：greetd + Noctalia Greeter（风格与桌面 noctalia 一致）
  # 模块自动完成：启用 greetd、创建 greeter 用户与状态目录、AccountsService(头像)、polkit；
  # greeter 包由 noctalia-greeter flake 自带构建（flake.nix 中已加该输入）。
  # 注意：不能同时保留 services.greetd.settings.default_session.command，也不能留其它 greeter。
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
  # 5. 输入法：fcitx5 + rime（五笔/拼音）
  # ===========================================================================

  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5.addons = with pkgs; [
      fcitx5-rime
      fcitx5-gtk
      qt6Packages.fcitx5-configtool
    ];
  };
  # Wayland 原生应用走输入法协议，无需 GTK_IM_MODULE/QT_IM_MODULE；XMODIFIERS 供 XWayland 应用
  environment.variables.XMODIFIERS = "@im=fcitx";
  # Qt 应用跟随桌面配色：qt6ct 先试（Qt6），回落 qt5ct（Qt5）
  environment.variables.QT_QPA_PLATFORMTHEME = "qt6ct:qt5ct";

  # ===========================================================================
  # 6. 浏览器与字体
  # ===========================================================================

  programs.firefox.enable = true;

  fonts.packages = with pkgs; [
    noto-fonts-cjk-sans
    noto-fonts-cjk-serif
    source-han-sans # 思源黑体
    source-han-serif # 思源宋体
    lxgw-wenkai # 霞鹜文楷
    noto-fonts-color-emoji
  ];

  # ===========================================================================
  # 7. 基础工具（含借 nixpkgs-unstable / 外部 flake 的包）
  # ===========================================================================

  environment.systemPackages = with pkgs; [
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
    libsForQt5.qt5ct # Qt5 平台主题插件（noctalia 生成的 qt5ct 配色）
    qt6Packages.qt6ct # Qt6 平台主题插件（fcitx5-configtool 等 Qt 应用）

    # --- 频道归属（2026-12-15 按「stable 版本相同 = 纯负担」重排，判据同 wu / desktop） ---
    # 回 stable：版本与 unstable 一致，留在 unstable 只多滚一层 + 多一份 nixpkgs 求值
    # （8G 内存机上这点开销更明显）。若 stable 落后到不可接受，单包改回 pkgs-unstable.<pkg>。
    pkgs.obsidian # Obsidian (unfree)，stable 1.15.1 与 unstable 同版本
    # 留 unstable：stable 无对应 backport，回迁会降级或构建失败
    pkgs-unstable.noctalia
    pkgs-unstable.opencode
    pi-pkg # pi coding agent（官方 flake stable 分支；升级只动 flake.lock 的 pi 节点）
    # 2026-12-15 本机装：微信 / WPS（都在 stable 主干，不必借 unstable）
    # 微信闭包约 500 MiB（含 Electron 运行库）；WPS 约 1.2 GiB，本机 /nix 余量 38 G 够用。
    pkgs.wechat # 微信 Linux 客户端 (unfree)，4.1.13.29
    pkgs.wpsoffice-cn # WPS Office 中文版 (unfree)，12.1.2.29183；中文输入需 wps-satellite（见 home.nix）

    ############ 压缩/解压 ############
    unar # 解压：自动识别 Windows zip 的 GBK 文件名，零乱码（含 RAR）
    zip # Windows 互传压缩
    p7zip # .7z 命令行
    zstd # 本地备份打包（tar -I zstd）
    (writeShellScriptBin "zip-here" ''
      # Thunar「压缩为 zip」后端：cd 到选中文件目录，用 basename 打包（正确处理空格/多选/目录）
      dir=$(dirname "$1"); cd "$dir" || exit 1
      base=$(basename "$1"); base="''${base%.*}"   # 归档名取第一个文件的主名
      files=(); for f in "$@"; do files+=("$(basename "$f")"); done
      exec zip -r "$base.zip" "''${files[@]}"
    '')
    (writeShellScriptBin "terminal-here" ''
      # Thunar「在此处打开终端」（Thunar 4.20 已移除内置项）
      # $1 = %d（首文件目录 / 空白处右键时为当前目录），$2... = %F（选中文件）
      target=$1
      if [ $# -ge 2 ] && [ -d "$2" ]; then target=$2; fi
      exec alacritty --working-directory "$target"
    '')
  ];

  # ===========================================================================
  # 8. 文件管理器：Thunar + 可移动设备
  # ===========================================================================

  programs.thunar.enable = true;
  programs.thunar.plugins = with pkgs; [
    thunar-volman # 可移动设备自动管理（插入 U 盘时挂载/弹出）
    # thunar-archive-plugin 已移除（2026-11-25）：其右键功能依赖 .tap wrapper，
    # 压缩/解压改由 uca.xml 自定义动作承担（zip-here 压缩 + unar 解压），零额外依赖。
  ];
  services.gvfs.enable = true; # 回收站、挂载集成（Thunar 依赖）
  services.tumbler.enable = true; # 缩略图服务
  services.udisks2.enable = true; # 磁盘/U 盘挂载后端

  # ===========================================================================
  # 9. Noctalia 功能依赖（wifi/蓝牙/电池/电源插件）、polkit、keyring、Flatpak
  # ===========================================================================

  services.upower.enable = true;
  services.power-profiles-daemon.enable = true;
  hardware.bluetooth.enable = true; # 无蓝牙/电池的机器开着也无害

  security.polkit.enable = true;
  services.gnome.gnome-keyring.enable = true;

  services.flatpak.enable = true;

  # ===========================================================================
  # 10. Nix：flake、镜像缓存、防误删缓存
  # ===========================================================================

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  nixpkgs.config.allowUnfree = true;

  # SJTU / USTC / TUNA 镜像与官方缓存使用相同签名，默认受信密钥即可
  nix.settings.substituters = [
    "https://mirror.tuna.tsinghua.edu.cn/nix-channels/store"
    "https://mirror.sjtu.edu.cn/nix-channels/store"
    "https://mirrors.ustc.edu.cn/nix-channels/store"
    "https://cache.nixos.org"
    # noctalia 官方二进制缓存（unstable / luciole / umbriel 优先从这里拉，免本地编译）
    "https://noctalia.cachix.org"
  ];
  nix.settings.extra-trusted-public-keys = [
    "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
  ];

  # 关键：GC 不回收「被当前系统引用的构建产物 + 其依赖 drv」。
  # 没有这两项时，nix-collect-garbage 会把 flake 输入源码和编译中间产物一起删掉，
  # 下次 rebuild 就得重新下载（ibm 到 github/releases.nixos.org 极慢，实测 3 KB/s）。
  nix.settings.keep-outputs = true;
  nix.settings.keep-derivations = true;

  # 再把 flake 各输入的源码（tarball / git 快照）显式钉成 GC root。
  # keep-outputs 只覆盖「活着的 drv」的输出，输入源码本身没有 drv 引用链时仍会被回收，
  # 所以这里用 nix-store --add-root 逐个挂到 /nix/var/nix/gcroots/flake-inputs/ 下。
  systemd.services.nix-flake-input-roots = {
    description = "把 flake 输入源码钉成 GC root（防 nix-collect-garbage 删除后重新下载）";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      set -eu
      root=/nix/var/nix/gcroots/flake-inputs
      mkdir -p "$root"
      i=0
      ${lib.concatMapStringsSep "\n" (p: ''
        i=$((i + 1))
        ${pkgs.nix}/bin/nix-store --add-root "$root/input-$i" --indirect -r ${p} >/dev/null
      '') flakeInputPaths}
    '';
  };

  # ===========================================================================
  # 11. 系统代数保留：只留最近 3 代并 GC
  # ===========================================================================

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

  # ===========================================================================
  # 12. 用户（多机统一用户名 yang）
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
    ];
    # 初始密码（首次登录后建议执行 passwd 修改）
    initialPassword = "changeme";
  };
  security.sudo.wheelNeedsPassword = true;
}
