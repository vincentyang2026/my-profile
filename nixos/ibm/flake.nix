# ibm（192.168.3.12，ThinkPad i5-7200U / 8G / Intel HD620）单机 NixOS flake 入口
# -----------------------------------------------------------------------------
# v1（2026-12-13）：从 wu/desktop/ibm 三机共源平铺结构拆出单机目录，取源改为 git+file。
#
# 输入源说明（沿用拆分前的 ibm /etc/nixos/flake.nix，未改动）：
#   - nixpkgs：USTC 镜像 tarball，flake.lock 钉住 narHash
#   - nixpkgs-unstable：2026-12-13 从 USTC 活分支改 channels.nixos.org（该 URL 会
#     302 到 releases.nixos.org 带 rev 的不可变快照，并被锁进 lock；USTC 的
#     nixpkgs-unstable 路径是滚动内容，锁里的 narHash 一旦镜像前进就对不上）
#   - home-manager：2026-12-13 起改 github: 直连（原来走 ghproxy.net 的
#     release-26.11 tarball，该 URL 无 rev 会随分支移动，镜像缓存与 lock 里的
#     narHash 对不上，报 "narHash mismatch" / "Truncated tar archive"。
#     改 github: 后 nix 把解析到的 rev 写进 lock，URL 变不可变，永不再漂移）
#
# 部署（ibm 本机）：
#   cd ~/my-profile && git pull
#   sudo nixos-rebuild switch --flake ~/my-profile/nixos/ibm#ibm
#
# 想升级 nixpkgs-unstable：
#   cd ~/my-profile/nixos/ibm && nix flake update nixpkgs-unstable && sudo nixos-rebuild switch --flake .#ibm
{
  description = "ibm: NixOS + niri + noctalia + fcitx5/rime-wubi";

  inputs = {
    nixpkgs.url = "tarball+https://mirrors.ustc.edu.cn/nix-channels/nixos-26.11/nixexprs.tar.zst";
    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    # 仅用于个别新包（当前：noctalia、wpsoffice-cn、obsidian、opencode）
    nixpkgs-unstable.url = "tarball+https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.xz";
    # Noctalia Greeter（登录界面）：stable 无此包/模块，故用官方项目 flake；
    # 其 nixpkgs 跟随我们的 USTC unstable（wlroots 等构建依赖都在），不新增下载源
    noctalia-greeter.url = "github:noctalia-dev/noctalia-greeter";
    noctalia-greeter.inputs.nixpkgs.follows = "nixpkgs-unstable";
    # pi coding agent（官方 earendil-works/pi，stable 分支）：源码直连 codeload
    # （gh-proxy 等镜像对 >20MB tarball 会截断，pi 包 21.7MB）
    pi.url = "tarball+https://codeload.github.com/earendil-works/pi/tar.gz/refs/heads/stable";
    pi.inputs.nixpkgs.follows = "nixpkgs-unstable";
    # Luciole 文件管理器（Noctalia 出品）：走官方 cachix 分支，命中 noctalia.cachix.org 缓存免本地编译。
    # 注意：不要给 luciole 加 nixpkgs.follows，覆盖 input 会改 derivation 哈希导致缓存失效。
    # 修订已钉死（rev），与拆分前一致。
    luciole.url = "git+https://gh-proxy.com/https://github.com/noctalia-dev/luciole.git?ref=cachix&rev=793ec86fee62f35a057785e106a3e7b38516ff5d";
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
    in
    {
      nixosConfigurations.ibm = nixpkgs.lib.nixosSystem {
        system = system;
        specialArgs = {
          inherit
            pkgs-unstable
            pi-pkg
            luciole
            ;
        };
        modules = [
          ./configuration.nix
          noctalia-greeter.nixosModules.default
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
