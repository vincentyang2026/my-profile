# ibm（192.168.3.12，ThinkPad i5-7200U / 8G / Intel HD620）单机 NixOS flake 入口
# -----------------------------------------------------------------------------
# v2（2026-12-13）：配置自包含（shared.nix 已并入 configuration.nix 并删除）；
#   新增 umbriel 输入（版本与 wu 一致并钉死 rev），供 programs.umbriel 使用。
#
# 输入源说明：
#   - nixpkgs：USTC 镜像 tarball，lock 钉住 narHash。注意这是**滚动 URL**，
#     镜像一前进 narHash 就对不上；靠 configuration.nix 的 keep-outputs +
#     nix-flake-input-roots 把源码钉成 GC root，避免被回收后被迫重下。
#     若要长期免疫，可改 releases.nixos.org 的 26.11 不可变快照（代价：重下一次 nixpkgs）。
#   - nixpkgs-unstable：channels.nixos.org（302 到 releases.nixos.org 带 rev 的不可变快照）
#   - home-manager：github: 直连（lock 里写死 rev，URL 不可变）
#   - noctalia-greeter / pi / luciole / umbriel：外部项目 flake，均在 lock 里钉死 rev
#
# 部署（ibm 本机）：
#   cd ~/my-profile && git pull
#   sudo nixos-rebuild switch --flake ~/my-profile/nixos/ibm#ibm
#
# 想升级 nixpkgs-unstable：
#   cd ~/my-profile/nixos/ibm && nix flake update nixpkgs-unstable
{
  description = "ibm: NixOS + niri + umbriel + noctalia + fcitx5/rime-wubi";

  inputs = {
    nixpkgs.url = "tarball+https://mirrors.ustc.edu.cn/nix-channels/nixos-26.11/nixexprs.tar.zst";
    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    # 仅用于个别新包（当前：noctalia、obsidian、opencode）
    nixpkgs-unstable.url = "tarball+https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.xz";
    # Noctalia Greeter（登录界面）：其 nixpkgs 跟随我们的 unstable，不新增下载源
    noctalia-greeter.url = "github:noctalia-dev/noctalia-greeter";
    noctalia-greeter.inputs.nixpkgs.follows = "nixpkgs-unstable";
    # pi coding agent（官方 stable 分支）：源码直连 codeload（gh-proxy 对 >20MB tarball 会截断）
    pi.url = "tarball+https://codeload.github.com/earendil-works/pi/tar.gz/refs/heads/stable";
    pi.inputs.nixpkgs.follows = "nixpkgs-unstable";
    # Luciole 文件管理器（Noctalia 出品）：走官方 cachix 分支，命中 noctalia.cachix.org 缓存免编译。
    # 注意：不要给 luciole 加 nixpkgs.follows，覆盖 input 会改 derivation 哈希导致缓存失效。
    luciole.url = "git+https://gh-proxy.com/https://github.com/noctalia-dev/luciole.git?ref=cachix&rev=793ec86fee62f35a057785e106a3e7b38516ff5d";
    # Umbriel 合成器（Noctalia 家族 Wayland 合成器，与 niri 并存，Greeter 可选会话）。
    # 与 wu 同一份输入：URL 形式完全一致（?ref=cachix），具体版本由 flake.lock 钉死
    # 在 rev 211c436f25cc64b1fd2201e0e9c1118e39f9bb21（与 wu 的 lock 同一 rev）。
    #   - 走 gh-proxy git 克隆（直连 github 超时）
    #   - 勿加 nixpkgs.follows：覆盖 input 会改 derivation 哈希，noctalia.cachix.org 缓存失效
    #   - 它自带 nixpkgs（lock 里的 nixpkgs_3）与 xdg-desktop-portal-umbriel，均为额外输入源
    umbriel.url = "git+https://gh-proxy.com/https://github.com/noctalia-dev/umbriel.git?ref=cachix";
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-unstable,
      home-manager,
      noctalia-greeter,
      pi,
      luciole,
      umbriel,
    }:
    let
      system = "x86_64-linux";
      # pi coding agent 包（official flake stable 分支），经 specialArgs 下发本机可用
      pi-pkg = pi.packages.${system}.default;
      # 单包借用 unstable 的 pkgs（只给需要新版本的包用）
      pkgs-unstable = import nixpkgs-unstable {
        inherit system;
        config.allowUnfree = true;
      };
      # 各输入的源码 store 路径，交给 configuration.nix 钉成 GC root（防 GC 后重下）
      flakeInputPaths = map toString [
        nixpkgs
        nixpkgs-unstable
        home-manager
        noctalia-greeter
        pi
        luciole
        umbriel
      ];
    in
    {
      nixosConfigurations.ibm = nixpkgs.lib.nixosSystem {
        system = system;
        specialArgs = {
          inherit
            pkgs-unstable
            pi-pkg
            flakeInputPaths
            ;
        };
        modules = [
          ./configuration.nix
          noctalia-greeter.nixosModules.default
          umbriel.nixosModules.default
          home-manager.nixosModules.home-manager
          {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            # 既有用户文件冲突时自动改名保留（.hm-bak 后缀）
            home-manager.backupFileExtension = "hm-bak";
            # home.nix 是 home-manager 子模块，拿不到 NixOS 的 specialArgs，需单独下发 luciole
            home-manager.extraSpecialArgs = { inherit luciole; };
            home-manager.users.yang = import ./home.nix;
          }
        ];
      };
    };
}
