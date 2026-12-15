# ibm（192.168.3.12，ThinkPad i5-7200U / 8G / Intel HD620）单机 NixOS flake 入口
# -----------------------------------------------------------------------------
# v4（2026-12-15）：与 desktop / wu 同构 —— luciole / umbriel / greeter 从"钉死 rev"
#   改回"可滚动"（只保留 ref），升级统一交给 `nix flake update`。仍钉 commit 的只剩
#   home-manager 和 pi（二者走 codeload tarball，钉 rev 才能保证字节不可变，理由见下）。
# -----------------------------------------------------------------------------
# v3（2026-12-15）：stable 走频道指针 + 应用频道分层 + 其余输入改不可变引用。
# -----------------------------------------------------------------------------
# v2（2026-12-13）：配置自包含（shared.nix 已并入 configuration.nix 并删除）；
#   新增 umbriel 输入（版本与 wu 一致并钉死 rev），供 programs.umbriel 使用。
#
# 输入源形态（v4，三台统一）：
#   - nixpkgs：`channels.nixos.org/nixos-26.11` 指针，首 fetch 被 302 到
#     releases.nixos.org 的不可变快照，lock 记 final URL + rev。
#     【v2 及以前是 USTC 的 nixos-26.11 滚动镜像 URL】—— 镜像一前进 narHash 就对不上，
#     当年靠 keep-outputs + flakeInputPaths 钉 GC root 打补丁（提交 103c216）。
#     治本还是换指针：lock 固化到带 rev 的路径后，镜像怎么变都与已锁定的构建无关。
#   - nixpkgs-unstable：`channels.nixos.org/nixpkgs-unstable` 指针，同上。
#   - home-manager：codeload 直连 + 钉 commit 3be7d9ff（与 wu / desktop 同一 commit）。
#     【v2 是 `github:nix-community/home-manager/release-26.11`】—— github: 形式要解析
#     分支就得调 api.github.com，匿名 60 次/小时，实测 HTTP 403；且镜像重打包的 archive
#     字节会变（narHash mismatch）。带 rev 的 codeload 两者都免疫。
#   - noctalia-greeter：裸 `github:owner/repo`（v4 起不钉 rev，追 upstream main）。
#     nix 取 github.com/…/archive/<rev>.tar.gz；该域名解析出的 IP 国内会抽签
#     （20.205.243.166 常被墙、20.6.7.17 通），update 报 timeout 时重试或临时改
#     `git+https://gh-proxy.com/https://github.com/...git?ref=main` 形式。
#   - pi：codeload + 钉 commit 23b38e6（= pi 1.10.0，与 wu / desktop 同版本）。
#     【v2 是 `refs/heads/stable` 滚动靶】—— 每次 update 都前进，且 gh-proxy 对
#     21.7MB 的 tarball 会截断（2026-12-06 实测），故直连 codeload。
#   - luciole / umbriel：`git+gh-proxy…?ref=cachix`（v4 起去掉 &rev=，可 update 前进）。
#     cachix 分支必须保留 ref，否则 derivation 哈希变、noctalia.cachix.org 命中失效
#     （勿加 nixpkgs.follows，同理会掉缓存）。升级前必须 dry-run 确认新 rev 已构建：
#       nix build --dry-run --no-link .#nixosConfigurations.ibm.config.system.build.toplevel 2>&1 | tail -12
#     若 luciole / umbriel 出现在 `will be built` 列表，说明缓存未跟上，等上游 CI 再升
#     （8G 的 i5-7200U 编译 umbriel 不现实）。
#
# GC root（flakeInputPaths → nix-flake-input-roots）：keep-outputs 已够，
#   该机制保留作冗余（8G 机上 GC 更频繁，多一道保险无害）。
#
# 升级：
#   cd ~/my-profile/nixos/ibm
#   nix flake update nixpkgs nixpkgs-unstable           # 指针型：解析到当时最新快照
#   nix flake update luciole umbriel noctalia-greeter   # ref 型：前进到分支最新
#   nix flake update home-manager pi                    # 钉死型：需先改下面的 sha
#   sudo nixos-rebuild switch --flake ~/my-profile/nixos/ibm#ibm
{
  description = "ibm: NixOS + niri + umbriel + noctalia + fcitx5/rime-wubi";

  inputs = {
    # nixpkgs（stable）：频道指针，lock 落 26.11.2320.ff8c1669a92f（与 wu / desktop 同一快照）
    # 应急回退：releases.nixos.org/nixos/26.11/nixos-26.11.838.ddb397fda8b2/nixexprs.tar.zst
    nixpkgs.url = "tarball+https://channels.nixos.org/nixos-26.11/nixexprs.tar.xz";
    # codeload 直连 + 钉 commit（勿换镜像 archive，字节会变）
    home-manager.url = "tarball+https://codeload.github.com/nix-community/home-manager/tar.gz/3be7d9ff828ecc71ea5f1228ccaa235e59c510a0";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    # 仅用于 stable 跟不上的包（当前：noctalia、opencode）
    # 判据：stable 版本相同 = 纯负担，回 stable；只有确实缺 backport 才留这里
    nixpkgs-unstable.url = "tarball+https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.xz";
    # Noctalia Greeter（登录界面）：v4 起不钉 rev，追 upstream main，升级靠 nix flake update。
    # nixpkgs 跟随我们的 unstable 指针（wlroots 等构建依赖都在），不新增下载源。
    noctalia-greeter.url = "github:noctalia-dev/noctalia-greeter";
    noctalia-greeter.inputs.nixpkgs.follows = "nixpkgs-unstable";
    # pi coding agent（官方 stable 分支）：钉 commit = 1.10.0
    pi.url = "tarball+https://codeload.github.com/earendil-works/pi/tar.gz/23b38e60d3506a7fefc2b31db65e680f4d7a8350";
    pi.inputs.nixpkgs.follows = "nixpkgs-unstable";
    # Luciole 文件管理器（Noctalia 出品）：走官方 cachix 分支，命中 noctalia.cachix.org 缓存免编译。
    # v4 起不钉 rev，追 cachix 分支。注意：不要加 nixpkgs.follows，覆盖 input 会改
    # derivation 哈希导致缓存失效。
    luciole.url = "git+https://gh-proxy.com/https://github.com/noctalia-dev/luciole.git?ref=cachix";
    # Umbriel 合成器（Noctalia 家族 Wayland 合成器，与 niri 并存，Greeter 可选会话）。
    # v4 起不钉 rev，追 cachix 分支；走 gh-proxy git 克隆（直连 github 超时）；
    # 勿加 nixpkgs.follows（同理会掉 cachix 命中）；它自带 nixpkgs 与 xdg-desktop-portal-umbriel。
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
      # 单包借用 unstable 的 pkgs（只给 stable 缺 backport 的包用）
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
