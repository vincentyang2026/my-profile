{
  config,
  pkgs,
  pkgs-unstable,
  ...
}:
{
  imports = [
    ./desktop-hardware-configuration.nix # 安装环境 nixos-generate-config 生成后补入（勿手抄）
    ./shared.nix
  ];

  networking.hostName = "desktop";

  ############ UEFI + systemd-boot（Windows 双系统共存；p5 作 NixOS 的 ESP，不碰 p1） ############
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 5; # 最多保留 5 个启动项

  # 24G 内存：不启用 zram（zram 属于各主机文件，shared 中无此项）

  ############ 有线网卡 enp131s0：固定 10.10.10.2 ############
  # 有线接口脱离 NM 管理，用 NixOS 原生静态地址；NM 继续管理无线（与其它机器一致）。
  # 10.10.10.0/24 的直连路由只随有线静态 IP 产生 → 去往 NAS 的流量（NFS）只走有线，
  # 无线网上永远不存在这条路由；有线断开时 NFS 挂载失败（nofail），不漂移到无线。
  networking.networkmanager.unmanaged = [ "enp131s0" ];
  networking.interfaces.enp131s0.useDHCP = false;
  networking.interfaces.enp131s0.ipv4.addresses = [
    {
      address = "10.10.10.2";
      prefixLength = 24;
    }
  ];

  ############ NFS 自动挂载（NAS 10.10.10.1；仅本机启用） ############
  boot.supportedFilesystems = [ "nfs" ];
  fileSystems."/mnt/company" = {
    device = "10.10.10.1:/mnt/nas/company";
    fsType = "nfs";
    options = [
      "_netdev"
      "nofail"
      "noatime"
      "x-systemd.automount"
      "x-systemd.idle-timeout=600"
      "x-systemd.mount-timeout=15"
      "vers=4.2"
    ];
  };
  fileSystems."/mnt/family" = {
    device = "10.10.10.1:/mnt/nas/family";
    fsType = "nfs";
    options = [
      "_netdev"
      "nofail"
      "noatime"
      "x-systemd.automount"
      "x-systemd.idle-timeout=600"
      "x-systemd.mount-timeout=15"
      "vers=4.2"
    ];
  };
  fileSystems."/mnt/runtine" = {
    device = "10.10.10.1:/mnt/nas/runtine";
    fsType = "nfs";
    options = [
      "_netdev"
      "nofail"
      "noatime"
      "x-systemd.automount"
      "x-systemd.idle-timeout=600"
      "x-systemd.mount-timeout=15"
      "vers=4.2"
    ];
  };

  ############ NVIDIA RTX 5060 Ti（Blackwell，纯独显台式机） ############
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.nvidia = {
    modesetting.enable = true; # Wayland/niri 必需
    open = true; # Blackwell 必须（专有内核模块不支持 RTX 50 系）
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.stable; # 需 570+；若需最新 CUDA 再评估 beta
    powerManagement.enable = true; # Wayland 下休眠/唤醒黑屏的常见对策
    powerManagement.finegrained = false; # 纯独显台式机
  };
  # 可选退路：specialisation 一个 nouveau/无驱动 项，驱动翻车时从启动菜单进入救援

  ############ 本地大模型 ollama（RTX 5060 Ti 8G，CUDA 推理） ############
  # ollama-cuda：CUDA 运行库（cudart/libcublas/cccl…）随服务闭包整套而入，无全局 cuda、无 nvcc；
  # NVIDIA 内核模块与 libcuda 由上方 hardware.nvidia 段提供——二者缺一则 ollama 静默回退 CPU。
  # 分层锁定：驱动/内核随 stable 主干；ollama+CUDA 运行库随 nixpkgs-unstable 的 rev（flake.lock 各自独立）。
  # 两层接口 = libcuda.so + /dev/nvidia*，由 NVIDIA minor version compatibility 保证（stable 580 驱动满足 Blackwell≥570 与 CUDA 13≥580）。
  # 若未来 unstable ollama 要求更高驱动：退路 nvidiaPackages.beta（stable 内）或锁 ollama rev 不 update。
  # 模型目录为服务数据 /var/lib/ollama（换装时把旧 ~/.ollama 整目录 rsync 到 /var/lib/private/ollama/）。
  # 调用方：desk 本机 pi/opencode（127.0.0.1）+ NAS 的 docker octop（10.10.10.1 → 10.10.10.2 直连）。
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
  # 11434 仅在有线直连口放行（NAS docker octop 的来向）；无线口不暴露。
  # shared.nix 未声明 firewall，NixOS 默认启用防火墙（ssh 由 openssh 模块自动放行），故此处必须显式开。
  networking.firewall.interfaces.enp131s0.allowedTCPPorts = [ 11434 ];

  ############ 开机自动唤醒 NAS（10.10.10.1，仅 desktop 承担此职责） ############
  # NAS（192.168.3.9，有线 eno1 MAC 1c:69:7a:49:52:1c）每天 23:00 自动 suspend；
  # desktop 每次开机经 enp131s0 直连发 WOL 魔术包唤醒它。直连不经过路由/交换机，包必达。
  # 注意：目标必须写广播 10.10.10.255，不能写 10.10.10.1 —— NAS 睡眠时 ARP 无法解析，
  # 单播魔术包会被内核丢弃（曾因此开机唤醒失效，2026-11-28 复盘）。
  # 仅 desktop 配置此项（wu 不参与唤醒）。etherwake 需 root 权限，服务以 root 跑即可。
  environment.systemPackages = [ pkgs.wakeonlan ];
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

  system.stateVersion = "26.05"; # 以该机安装 ISO 的版本为准（26.11 统一换装时改为 "26.11"）
}
