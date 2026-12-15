# wu（192.168.3.18 笔记本）单机 NixOS flake 入口
# -----------------------------------------------------------------------------
# v3（2026-12-15）：本机试点「stable 也走频道指针」+ 应用频道分层
# -----------------------------------------------------------------------------
# v2（2026-12-12）：inputs 段与 desktop 整合版（my-profile/nixos/desktop/flake.nix）
# 逐字节一致；flake.lock 亦整份取自 desktop —— 两机输入源与包版本完全对齐，
# 排障/二进制缓存可互相对照。
#
# 防炸机制（与 desktop 同为基准，v3 起本机先行）：
#   - nixpkgs（stable）：v3 起写 channels.nixos.org 指针，首 fetch 被 302 到
#     releases.nixos.org/nixos/26.11/nixos-26.11.<build>.<rev>/，lock 记 final URL+rev，
#     不 update 永不前进；v2 的写法是写死 26.11.838 点版本（升级要手抄版本号）；
#   - nixpkgs-unstable：channels.nixos.org 首次 fetch 被 302 重定向到带 rev 的
#     不可变快照 URL 并锁进 lock（desktop lock 即 27.05pre1138872.9215894a），
#     此后 rebuild 永远拉同一份快照；
#   - 配合 configuration.nix 的 keep-outputs/keep-derivations，input 源码不被 GC。
#
# home-manager（v3 二次修正，2026-12-15）：
#   2026-12-10 wu 用 gh-proxy archive 报 narHash mismatch（同 commit 不同字节）；
#   12-12 为与 desktop 对齐改回 ghproxy.net，12-15 switch 又复现同一错误 ——
#   build 以 yang 身份命中旧缓存所以通过，sudo switch 由 root 重新下载即失配。
#   定论：镜像重打包的 tarball 永远不能进 flake input（字节会变）。三种写法实测后取第三种：
#     ① ghproxy/gh-proxy 镜像  → 字节不稳，弃
#     ② github:nix-community/home-manager/release-26.11
#        → 需调 api.github.com 解析分支，匿名 60 次/小时，2026-12-15 实测 HTTP 403 限流，弃
#     ③ codeload 直连 + 钉 commit rev（当前写法）→ 不碰 API、内容不可变，narHash 稳定
#   升级 home-manager：先 `git ls-remote https://github.com/nix-community/home-manager refs/heads/release-26.11`
#   取新 rev 替换下一行，再 `nix flake update home-manager`（或整份 `nix flake update`）。
#
# 升级（v3 起 stable / unstable 都是一条命令）：
#   cd /etc/nixos && sudo nix flake update nixpkgs          # 或 nixpkgs-unstable
#   sudo nixos-rebuild switch --flake .#wu
# （update 把指针重新解析到当时最新快照并锁进 lock，仍是防炸形态）
{
  description = "wu: NixOS + niri + noctalia + fcitx5/rime-wubi";

  inputs = {
    # nixpkgs.url = "tarball+https://mirrors.ustc.edu.cn/nix-channels/nixos-26.05/nixexprs.tar.xz";
    # home-manager.url = "tarball+https://gh-proxy.com/https://github.com/nix-community/home-manager/archive/release-26.05.tar.gz";
    #
    # nixpkgs（stable）：写频道指针，不写点版本（2026-12-15 改）
    #   指针首次 fetch 被 302 到 releases.nixos.org/nixos/26.11/nixos-26.11.<build>.<rev>/，
    #   lock 记的是 302 之后的 final URL + rev → 不 update 就永不前进（不会被动漂移），
    #   升级只需 `nix flake update nixpkgs` 一条，不必手抄版本号。
    #   应急回退（上游指针不可靠时）：releases.nixos.org/nixos/26.11/nixos-26.11.838.ddb397fda8b2/nixexprs.tar.zst
    nixpkgs.url = "tarball+https://channels.nixos.org/nixos-26.11/nixexprs.tar.xz";
    home-manager.url = "tarball+https://codeload.github.com/nix-community/home-manager/tar.gz/3be7d9ff828ecc71ea5f1228ccaa235e59c510a0";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    # 仅用于 stable 跟不上的包（当前：noctalia、opencode）
    # 判据：stable 版本相同 = 纯负担，回 stable；只有确实缺 backport 才留这里
    nixpkgs-unstable.url = "tarball+https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.xz";
    # Noctalia Greeter（登录界面）：26.11 stable 无此包/模块，故用官方项目 flake；
    # 其 nixpkgs 跟随我们已有的 unstable 指针（wlroots 等构建依赖都在），不新增下载源
    noctalia-greeter.url = "github:noctalia-dev/noctalia-greeter";
    noctalia-greeter.inputs.nixpkgs.follows = "nixpkgs-unstable";
    # pi coding agent（官方 earendil-works/pi，stable 分支）：源码直连 codeload 免镜像截断；
    # 其自带 nixpkgs 跟随我们的 unstable 指针（rebuild 时不再从 github 拉 nixpkgs tarball）。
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
    in
    {
      nixosConfigurations = {
        ############ 本机：笔记本 wu ############
        wu = nixpkgs.lib.nixosSystem {
          system = system;
          specialArgs = { inherit pkgs-unstable pi-pkg luciole; };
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
    };
}
