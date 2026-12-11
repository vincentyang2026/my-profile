# desktop（10.10.10.2）单机 NixOS flake 入口
# -----------------------------------------------------------------------------
# inputs 段与 nix-pc/flake.nix 完全一致；flake.lock 直接拷贝而来，首次构建零额外下载。
# 与 nix-pc/flake.nix 的区别：去掉三机共用的 mkHost 参数化，只保留 desktop 一个
# nixosConfiguration —— 单机 flake 不需要按主机名分发。
#
# 输入源说明：
#   - nixpkgs / nixpkgs-unstable：USTC 镜像 tarball，flake.lock 钉住修订号
#   - home-manager：ghproxy.net 加速的 github release-26.11 tarball（gh-proxy.com 2026-12-05 起缓存损坏返回截断包）
# 备选链：ghproxy.net -> ghfast.top(超时) -> gh-proxy.net(损坏) -> 直连github(慢但能用)
# 想升级 nixpkgs-unstable 时：如果改回github则改回："github:nix-community/home-manager/release-26.11";
#   nix flake update nixpkgs-unstable && nixos-rebuild switch --flake .#desktop
{
  description = "desktop: NixOS + niri + noctalia + fcitx5/rime-wubi";

  inputs = {
    # nixpkgs.url = "tarball+https://mirrors.ustc.edu.cn/nix-channels/nixos-26.05/nixexprs.tar.xz";
    # home-manager.url = "tarball+https://gh-proxy.com/https://github.com/nix-community/home-manager/archive/release-26.05.tar.gz";
    #
    nixpkgs.url = "tarball+https://releases.nixos.org/nixos/26.11/nixos-26.11.838.ddb397fda8b2/nixexprs.tar.zst";
    home-manager.url = "tarball+https://ghproxy.net/https://github.com/nix-community/home-manager/archive/release-26.11.tar.gz";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    # 仅用于个别新包（当前：noctalia、wpsoffice-cn、obsidian、opencode、desktop 的 ollama；wechat 已切独立钉死源）
    nixpkgs-unstable.url = "tarball+https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.xz";
    # wechat 专用：钉死修订（其钉定的安装包指纹与腾讯 CDN 现挂内容一致，可 CDN 直拉；
    # 不随 nixpkgs-unstable 更新，避免 wechat 堵住整次 switch）
    nixpkgs-wechat.url = "tarball+https://gh-proxy.com/https://github.com/NixOS/nixpkgs/archive/master.tar.gz";
    # Noctalia Greeter（登录界面）：26.05 stable 无此包/模块，故用官方项目 flake；
    # 其 nixpkgs 跟随我们已有的 USTC unstable（wlroots_0_20 等构建依赖都在），不新增下载源
    noctalia-greeter.url = "github:noctalia-dev/noctalia-greeter";
    noctalia-greeter.inputs.nixpkgs.follows = "nixpkgs-unstable";
    # pi coding agent（官方 earendil-works/pi，stable 分支）：源码走 gh-proxy 免 SNI；
    # 其自带 nixpkgs 跟随我们的 USTC unstable（rebuild 时不再从 github 拉 nixpkgs tarball）。
    # 其 nixpkgs-darwin-x64 input 仅 macOS 求值用到，x86_64-linux 不触发下载。
    # gh-proxy 等镜像对 >20MB tarball 会截断（2026-12-06 实测），pi 包 21.7MB，改直连 codeload；
    # 若直连失效可换回 tarball+https://gh-proxy.com/https://github.com/earendil-works/pi/archive/refs/heads/stable.tar.gz
    pi.url = "tarball+https://codeload.github.com/earendil-works/pi/tar.gz/refs/heads/stable";
    pi.inputs.nixpkgs.follows = "nixpkgs-unstable";
    # Luciole 文件管理器（Noctalia 出品）：走官方 cachix 分支，命中 noctalia.cachix.org 缓存免本地编译。
    # 注意：不要给 luciole 加 nixpkgs.follows，覆盖 input 会改 derivation 哈希导致缓存失效
    # 直连 github 下载会超时，故 git 克隆走 gh-proxy 镜像（保留 ref 以命中缓存）
    luciole.url = "git+https://gh-proxy.com/https://github.com/noctalia-dev/luciole.git?ref=cachix";
    umbriel.url = "git+https://gh-proxy.com/https://github.com/noctalia-dev/umbriel.git?ref=cachix";
    # Umbriel 合成器（Noctalia 家族 Wayland 合成器，与 niri 并存，Greeter 登录界面可选会话）。
    # 走官方 cachix 分支命中 noctalia.cachix.org 免本地编译（同 luciole 策略：勿加 nixpkgs.follows，
    # 覆盖 input 会改 derivation 哈希导致缓存失效）；cachix 分支领先 2026-12-08 的 v1.0.0 tag。
    # git 克隆走 gh-proxy 镜像（直连 github 超时）。
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-unstable,
      nixpkgs-wechat,
      home-manager,
      noctalia-greeter,
      pi,
      luciole,
      umbriel,
    }:
    let
      system = "x86_64-linux";
      # pi coding agent 包（official flake stable 分支），经 specialArgs 下发
      pi-pkg = pi.packages.${system}.default;
      # 单包借用 unstable 的 pkgs（只给需要新版本的包用）
      pkgs-unstable = import nixpkgs-unstable {
        inherit system;
        config.allowUnfree = true;
      };
      # wechat 专用 pkgs（钉死修订 → 哈希永不变化，命中本地 store 或腾讯 CDN 直拉）
      pkgs-wechat = import nixpkgs-wechat {
        inherit system;
        config.allowUnfree = true;
      };
    in
    {
      nixosConfigurations.desktop = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = {
          inherit
            pkgs-unstable
            pkgs-wechat
            pi-pkg
            luciole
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