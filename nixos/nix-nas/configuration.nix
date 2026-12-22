# NAS（192.168.3.9）NixOS 配置 · 单文件（独立仓库，不依赖 shared.nix）
# 目标形态：无头服务器；有线 eno1 静态 10.10.10.1（NFS 服务网段）；无线 NM/DHCP；
#           应用只经 Docker；每天 23:00 suspend，由 desktop(10.10.10.2) 开机 WOL 唤醒。
# 规划文档：~/download/nix规划/07-nas-初步方案.md（v2 定稿）
{ config, pkgs, ... }:
{
  imports = [ ./hardware-configuration.nix ]; # ★安装环境 nixos-generate-config 生成后替换

  networking.hostName = "nas";

  ############ UEFI + systemd-boot（单 NixOS，无 Windows） ############
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 3; # 最多保留 3 个启动项
  # 无线监管域：与 desktop 对齐显式设 CN，避免 world（country 00）对 5GHz 的发射功率/信道限制
  boot.kernelParams = [ "cfg80211.ieee80211_regdom=CN" ];

  ############ 网络 ############
  networking.useDHCP = false; # NM 自管 DHCP，显式关闭全局 dhcpcd 避免双客户端竞态
  # 有线 eno1 脱离 NM，NixOS 原生静态 IP；10.10.10.0/24 直连路由只随它产生
  networking.networkmanager = {
    enable = true; # 无线 wlan0 走 NM/DHCP（与其它机器一致）
    unmanaged = [ "eno1" ];
  };

  # 无线双卡：内置 ath10k（wlp4s0）+ USB MT7921AU（wlp2s0f0u4），均关闭 802.11 省电（PS）。
  # 台式机/常电主机上 PS 省的零点几瓦无意义，但射频休眠后要等下次信标才唤醒，
  # ping 网关会偶发百毫秒尖峰。实测关前 mdev 15.8ms / max 101ms，关后 7.2ms / max 29.8ms。
  # 与 desktop 的 rtw89 不同，ath10k 没有 disable_ps_mode 这类模块参数
  # （/sys/module/ath10k_core/parameters 里没有），只能用 iw 在接口 up 后设置；
  # NM profile 里的 wifi.powersave=2 是手改 nmcli 的、不在声明里，重装/恢复会丢，
  # 这里用 NM dispatcher hook 在每次接口 up 时兜底执行。
  #
  # 双卡现状（2026-12-18）：新卡 MT7921AU 为主出口（NM profile 手设 priority 100 /
  # route-metric 100 / powersave=2），内置卡 autoconnect=no 作备份（metric 600）。
  # 这些 profile 存在 /var/lib/NetworkManager，不在 Nix 声明里，重装或重建 profile 会
  # 回到默认（双卡都连、自动 metric 600/601 → 旧卡优先），届时需手动重设：
  #   nmcli con mod "HUAWEI-good_5G 1" connection.autoconnect-priority 100 \
  #     connection.autoconnect-retries 0 ipv4.route-metric 100 ipv6.route-metric 100
  #   nmcli con mod "HUAWEI-good_5G" connection.autoconnect no \
  #     connection.autoconnect-priority 0 ipv4.route-metric 600
  networking.networkmanager.dispatcherScripts = [
    {
      source = pkgs.writeShellScript "nm-wifi-powersave-off" ''
        # $1=接口名 $2=事件（NM dispatcher 约定）；只处理两张无线卡的 up
        [ "$2" = "up" ] || exit 0
        case "$1" in
          wlp4s0|wlp2s0f0u4) ${pkgs.iw}/bin/iw dev "$1" set power_save off ;;
        esac
      '';
      type = "basic";
    }
  ];
  networking.interfaces.eno1.useDHCP = false;
  networking.interfaces.eno1.ipv4.addresses = [
    {
      address = "10.10.10.1";
      prefixLength = 24;
    }
  ];
  networking.interfaces.eno1.wakeOnLan.enable = true; # suspend 后保持 wol g（硬件实测支持）

  ############ SSH ############
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = true; # 无头无 IPMI：先密钥+密码并存，确认密钥可登后再改为 false
  };

  # mDNS：让局域网用 nas.local 访问（沿用现状 avahi）
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
    publish = {
      enable = true;
      addresses = true;
    };
  };

  ############ NFS server：只服务 desktop（10.10.10.2），只在有线网段 ############
  # 语义与 CachyOS 现状完全一致（导出三目录、仅限 10.10.10.2）
  services.nfs.server = {
    enable = true;
    exports = ''
      /mnt/nas/company 10.10.10.2/32(rw,sync,no_subtree_check)
      /mnt/nas/family   10.10.10.2/32(rw,sync,no_subtree_check)
      /mnt/nas/runtine  10.10.10.2/32(rw,sync,no_subtree_check)
    '';
  };

  # 数据盘没挂上就拒绝启动/导出（/mnt/nas 是 nofail，掉盘时这里会露出根盘上的空目录，
  # 不拦住的话 desktop 挂上去看到"文件全没了"，谁往里写就落到 btrfs 根盘上）。
  systemd.services.nfs-server.unitConfig.RequiresMountsFor = "/mnt/nas";

  ############ 防火墙（复刻 ufw 语义） ############
  networking.firewall = {
    enable = true;
    allowedTCPPorts = [ 22 ]; # ssh 全源放行（家庭内网可接受；需收紧可按接口/源限定）
    # NFS 2049 / NUT upsd 3493 仅经直连有线网卡放行（eno1 为 10.10.10.1↔10.10.10.2 点对点）
    interfaces.eno1.allowedTCPPorts = [
      2049
      3493
    ];
    # docker 发布端口（immich 2283 等）经 FORWARD 链，默认可从局域网访问——与现状一致；
    # 如需收紧再配 DOCKER-USER 链规则
  };

  ############ Docker（应用只经 Docker） ############
  virtualisation.docker = {
    enable = true;
    autoPrune = {
      enable = true;
      dates = "weekly";
      flags = [ "--all" ];
    };
    daemon.settings.registry-mirrors = [
      "https://docker.m.daocloud.io"
      "https://docker.1ms.run"
    ];
  };

  ############ 基础工具（无头机器排障与容器管理） ############
  environment.systemPackages = with pkgs; [
    docker-compose
    helix
    git
    btop
    tmux
    nftables # nft 命令：看 NAT/防火墙规则、消除 dockerd 的 nft 清理警告
  ];

  ############ 磁盘挂载 ############
  #  boot.supportedFilesystems = [ "ntfs" ];
  # sda2 NTFS 数据盘（原 ntfs-3g → ntfs3；属性沿用现状）
  # fileSystems."/mnt/Data_drv" = {
  #   device = "/dev/disk/by-uuid/46D4423E0B9547EF";
  #   fsType = "ntfs3";
  #   options = [ "defaults" "nofail" "noatime" "windows_names" "uid=1000" "gid=1000" "x-systemd.device-timeout=10" ];
  #  };
  # sda1 ext4 → /mnt/nas（NFS 导出根，含 公司/个人/常用数据备份/immich 等）
  #   ★由 hardware-configuration.nix 生成；若安装时未扫到，手补：
  fileSystems."/mnt/nas" = {
    device = "/dev/disk/by-uuid/5e5f777d-f29e-4c29-94f8-3c265d4c0de0";
    fsType = "ext4";
    options = [
      "defaults"
      "nofail"
      "noatime"
      "errors=remount-ro"
      "x-systemd.device-timeout=10"
    ];
  };
  # sda3挂载 ext4
  fileSystems."/mnt/photo" = {
    device = "/dev/disk/by-uuid/cd5f7934-06d2-498d-8e06-adf794fb37ff";
    fsType = "ext4";
    options = [
      "noatime"
      "errors=remount-ro"
      "x-systemd.device-timeout=30"
    ];
    # 故意不加 nofail：盘不在就该让启动报错，而不是让 docker 静默造空目录
    # errors=remount-ro：ext4 默认 errors=continue，坏盘时继续写会把文件系统写烂，改只读至少还能拷数据
  };
  systemd.services.docker = {
    after = [ "mnt-photo.mount" ];
    requires = [ "mnt-photo.mount" ];
  };
  ############ 每天 23:00 自动 suspend（保留现状行为） ############
  # 唤醒通道：desktop 每次开机经 enp131s0 直连发 WOL 魔术包（MAC 1c:69:7a:49:52:1c）
  systemd.services.nas-suspend = {
    description = "NAS nightly suspend at 23:00";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.systemd}/bin/systemctl suspend";
    };
  };
  systemd.timers.nas-suspend = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-* 23:00:00";
      AccuracySec = "30s";
      Persistent = false;
    };
  };

  ############ 规避 UPS USB 与 suspend 的冲突（2026-12-22） ############
  # 2026-12-21 23:00 首次上线 NUT 后挂死：xhci 0d:00.3（UPS SANTAK TG-BOX 所在
  # USB 控制器，3-2）hcd_pci_suspend 返回 -EBUSY(-16) → 挂起中止 → 已挂起的
  # 无线网卡 mt7921u 恢复超时 -110 → systemd 回退 s2idle 时卡死，只能断电。
  # 处理：suspend 前停 usbhid-ups、临时关闭该控制器 wakeup 位（去掉 -EBUSY 路径），
  # 唤醒后恢复 wakeup 并重新拉起 upsdrv。关机流程不走 systemd-sleep，不受影响。
  environment.etc."systemd/system-sleep/50-ups-usb.sh" = {
    mode = "0755";
    text = ''
      #!/bin/sh
      PATH=/run/current-system/sw/bin:/run/wrappers/bin:/bin:/usr/bin
      HCD=/sys/bus/pci/devices/0000:0d:00.3/power/wakeup
      case "$1" in
        pre)
          systemctl stop upsdrv.service || true
          [ -w "$HCD" ] && echo disabled > "$HCD" || true
          ;;
        post)
          [ -w "$HCD" ] && echo enabled > "$HCD" || true
          systemctl start upsdrv.service || true
          ;;
      esac
    '';
  };

  ############ 每天 10:00 拉取 obsidian 库（desktop → NAS 数据盘） ############
  systemd.services.obsidian-pull = {
    description = "Pull obsidian-vault from desktop";
    unitConfig.RequiresMountsFor = "/mnt/nas"; # 数据盘 nofail：没挂上别跑，防导出空目录
    serviceConfig = {
      Type = "oneshot";
      User = "yang";
      ExecStart = "${pkgs.rsync}/bin/rsync -a --delete -e '${pkgs.openssh}/bin/ssh -o StrictHostKeyChecking=accept-new' yang@10.10.10.2:/home/yang/obsidian-vault/ /mnt/nas/obsidian-vault/";
    };
  };
  systemd.timers.obsidian-pull = {
    timerConfig = {
      OnCalendar = "*-*-* 10:00:00";
      AccuracySec = "30s";
      Persistent = true; # 23:00 挂起错过 10 点，唤醒后自动补跑（与 nas-suspend 的 false 恰好相反）
      Unit = "obsidian-pull.service";
    };
    wantedBy = [ "timers.target" ];
  };

  ############ immich 备份 cron（脚本回迁后此段与脚本一起生效） ############
  # 现状：22:30 /home/yang/bin/immich-backup.sh + @reboot 180s 后补跑
  # systemd.services.immich-backup = { … }  # 迁完系统后按脚本实况填写
  # systemd.timers.immich-backup  = { OnCalendar = "*-*-* 22:30:00"; … }

  ############ 硬盘健康监控（沿用现状 smartd 的两块盘） ############
  services.smartd = {
    enable = true;
    devices = [
      { device = "/dev/disk/by-id/ata-WDC_WD10EZEX-08WN4A0_WD-WCC6Y4NPKYLP"; }
      { device = "/dev/disk/by-id/nvme-UMIS_RPJTJ256MEE1OWX_SS0L25189X1RC08R21XH"; }
    ];
  };

  ############ SSD/NVMe 定期 TRIM ############
  services.fstrim.enable = true;

  ############ zram（16G 内存，沿用现状） ############
  zramSwap.enable = true;

  ############ 本地化 ############
  time.timeZone = "Asia/Shanghai";
  i18n.defaultLocale = "zh_CN.UTF-8";

  ############ Nix 设置（与 wu/desktop 同款镜像，但独立声明） ############
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  nix.settings.substituters = [
    "https://mirror.tuna.tsinghua.edu.cn/nix-channels/store"
    "https://mirror.sjtu.edu.cn/nix-channels/store"
    "https://mirrors.ustc.edu.cn/nix-channels/store"
    "https://cache.nixos.org"
  ];

  ############ UPS：山特 TG-BOX 850（USB HID 0463:ffff）→ NUT netserver ############
  # 实测 USB 描述符：0463:ffff "SANTAK TG-BOX" / EATON，接口类 03(HID) → 驱动必须是
  # usbhid-ups（Eaton/MGE HID 协议），不是 Megatec 的 nutdrv_qx / blazer_usb。
  # 本机直连 UPS 作 netserver；desktop(10.10.10.2) 作 netclient 经 3493 口监控。
  # 断电流程：市电断 → 状态 OB（仅告警）→ 电量/续航到阈值报 LB → upsmon FSD →
  #           本机与 desktop 各自 shutdown → 关机末尾 ups-killpower 发 killpower。
  power.ups = {
    enable = true;
    mode = "netserver";
    ups.tgbox = {
      driver = "usbhid-ups";
      port = "auto";
      description = "SANTAK TG-BOX 850 (850VA/510W)";
      directives = [
        "pollinterval = 5" # 断电后最迟 5s 内反映到 ups.status
        "offdelay = 60" # killpower 后等 60s 再切输出，给关机收尾留时间
        "ondelay = 70" # 必须 > offdelay
        "lowbatt = 60" # battery.charge.low = 60%
        "ignorelb" # 用软件阈值判 LB，忽略 UPS 固件过晚的 LB 位
        "override.battery.runtime.low = 120" # 剩余续航 ≤120s 也判 LB（默认 600s 太早）
        "allow_killpower" # 解锁 driver.killpower；不解锁 upsdrvctl shutdown 会被拒
        "sdcommands = shutdown.stayoff" # 2026-12-21 两次实测: stayoff 与 load.off.delay 均被固件当 return(报成功但来电即恢复输出); 选 stayoff 以用回 offdelay=60 的断电缓冲
      ];
    };
    upsd.listen = [
      { address = "127.0.0.1"; port = 3493; }
      { address = "10.10.10.1"; port = 3493; } # 仅直连有线网段（防火墙只放行 eno1）
    ];
    users = {
      upsmon = {
        passwordFile = "/etc/nut-secret/upsmon.pass";
        upsmon = "primary";
      };
      desktop = {
        passwordFile = "/etc/nut-secret/desktop.pass";
        upsmon = "secondary"; # netclient 侧只能发 FSD
      };
    };
    upsmon.monitor.tgbox = {
      # 必须写 127.0.0.1：upsd 只 LISTEN 127.0.0.1，localhost 可能先解析成 ::1 导致连不上
      system = "tgbox@127.0.0.1";
      powerValue = 1;
      user = "upsmon";
      passwordFile = "/etc/nut-secret/upsmon.pass";
      type = "primary";
    };
    # 后备时间短（450W 约 4 分钟）：FSD 后立即关机，不再等 FINALDELAY
    upsmon.settings = {
      FINALDELAY = 0;
      POLLFREQ = 5;
      POLLFREQALERT = 5;
    };
  };
  # 关机时 usbhid-ups 收到 SIGTERM 会卡住 -> systemd 默认等 90s 才 SIGKILL;
  # 实测 ups-killpower 会另行拉起驱动进程, 强杀无害. 2026-12-21 演练: NAS 关机 96s -> ~20s
  systemd.services.upsdrv.serviceConfig.TimeoutStopSec = 15;
  # 密码文件不在 Nix 声明内，需手工创建（NixOS 重装/恢复后同样要重建）：
  #   sudo install -d -m 700 /etc/nut-secret
  #   printf %s 'PRIMARY-PASS' | sudo tee /etc/nut-secret/upsmon.pass >/dev/null
  #   printf %s 'DESKTOP-PASS' | sudo tee /etc/nut-secret/desktop.pass >/dev/null
  #   sudo chmod 400 /etc/nut-secret/*.pass
  #
  # 2026-12-21 实测：upscmd -l 支持 shutdown.stayoff / shutdown.return / load.off / load.on，
  # 故用 sdcommands = shutdown.stayoff 走"关断后不恢复"路径（市电回来 UPS 仍无输出，
  # 人工按电源键 1 秒才恢复）。同时必须 allow_killpower，否则 shutdown 命令被驱动拒绝。
  # 仍建议保留主板 BIOS：Restore on AC Power Loss = Power Off，避免人工按键瞬间主机自启。

  ############ 用户 ############
  # fish：与 PC 三机一致（灰字自动建议/智能 Tab 补全/语法高亮）
  programs.fish.enable = true;
  users.users.yang = {
    isNormalUser = true;
    shell = pkgs.fish;
    description = "yang";
    uid = 1000; # 固定 uid，与 /mnt/Data_drv 的 uid=1000/gid=1000 对齐，防未来漂移
    extraGroups = [
      "wheel"
      "networkmanager"
      "docker"
    ];
    # openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAA... yang@..." ];  # 装机前填入你的公钥
    initialPassword = "changeme"; # 装好后 passwd；密钥验证可登后再把 PasswordAuthentication 关掉
  };

  ############ 显式不装（对照 CachyOS 现状刻意取舍） ############
  # 无桌面/登录管理器/输入法/字体/CUPS/flatpak/firefox/bluetooth
  # 无 pgyvpn / easytier / 1panel / searxng / hindsight（2026-11-14 决定）

  # 与安装 ISO 版本一致，装好后不要随意修改（26.11 统一换装时核对）
  system.stateVersion = "26.05";
}
