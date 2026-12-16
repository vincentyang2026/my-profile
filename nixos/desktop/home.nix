# yang 的 home-manager 配置
# 记家目录内以声明管理的文件；本例：
#   - default.custom.yaml 启用 schema：wubi_pinyin（五笔拼音混输）+ luna_pinyin（朙月拼音）；方案文件由 fcitx5-rime 自带的 rime-data 提供（26.05+ 含 rime-wubi），无需手动铺设
#   - niri 会话配置（niri/ 目录）+ umbriel 合成器配置（umbriel/ 目录）
#   - Helix 编辑器配置 + 文件管理器双击打开文本/代码文件的 MIME 关联
#   - Thunar 右键「unar 解压到此处」自定义动作（uca.xml，中文零乱码解压）
# Rime 自己运行时写入的 build/、userdb/、user.yaml 不在此管理，互不冲突。
# 注意：本文件引用 ./niri/ ./umbriel/ 相对路径，必须保持在仓库根目录。
{ pkgs, luciole, ... }:

# Helix(.desktop) 关联的全部 MIME 类型：文件管理器双击文本/代码文件直接用 Helix 打开。
# desktopEntries 与 mimeApps 共用此列表；增删类型后需 nixos-rebuild switch 生效。
let
  helixMimeTypes = [
    # 通用文本
    "text/plain" "text/x-log" "text/csv" "text/tab-separated-values"
    "text/org" "text/x-ini" "application/x-desktop"
    "text/x-diff" "text/x-patch" "text/x-makefile" "text/x-cmake"
    # 标记/配置
    "text/markdown" "text/x-toml" "text/yaml" "application/x-yaml"
    "text/x-tex" "text/xml" "application/xml" "application/json"
    "text/css"
    # Web / 脚本
    "text/javascript" "application/javascript" "text/x-typescript"
    "text/x-shellscript" "application/x-shellscript"
    "text/x-perl" "application/x-perl"
    # 编程语言
    "text/x-python" "text/x-python3" "text/x-go" "text/x-rust"
    "text/x-c" "text/x-csrc" "text/x-chdr" "text/x-c++src" "text/x-c++hdr"
    "text/x-java" "text/x-ruby" "text/x-php" "text/x-lua"
    "text/x-haskell" "text/x-sql" "application/sql"
  ];

  # WPS 五个桌面项的 Exec 覆盖：改走 wps-satellite（独立 xwayland-satellite），
  # 其余字段（Name/Comment/MimeType/多语言）原样保留 —— 从包里的 desktop 文件复制后只替 Exec。
  # 生成目录由下面的 home.file 逐项链接进 ~/.local/share/applications/。
  # 与 ibm 同构，唯一差异是本机保留 QT_FONT_DPI=128（台式机高 DPI；ibm 笔记本用默认）。
  wpsDesktopDir = pkgs.runCommandLocal "wps-desktop-overrides" { } ''
    mkdir -p "$out"
    mk() {
      name="$1"; comp="$2"
      src="${pkgs.wpsoffice-cn}/share/applications/wps-office-$name.desktop"
      [ -f "$src" ] || { echo "wps desktop 文件缺失: $src" >&2; return 0; }
      if [ -n "$comp" ]; then
        line="Exec=env QT_FONT_DPI=128 /home/yang/.local/bin/wps-satellite $comp %U"
      else
        line="Exec=env QT_FONT_DPI=128 /home/yang/.local/bin/wps-satellite %U"
      fi
      sed -E "s|^Exec=.*|$line|" "$src" > "$out/wps-office-$name.desktop"
    }
    mk wps wps
    mk et et
    mk wpp wpp
    mk pdf wpspdf
    mk prometheus ""
  '';
in

{
  home.stateVersion = "26.05";

  # 启用 xdg 模块：desktopEntries / mimeApps 依赖此项，否则声明会被静默忽略
  xdg.enable = true;

  # --- 本地大模型 llama-server（qwen3.5-9b，user unit） ---
  # 二进制由 configuration.nix 的 environment.systemPackages 里的 llama-cpp-cuda 提供。
  # --cache-ram 0 = 禁用 prompt KV 缓存：睡眠时不再留 ~2.7 GB 匿名内存（实测 RSS 3.4 GB → 1.05 GB），
  # 代价是每次长 prompt 需重新 prefill（48k token 约 17 s）。
  systemd.user.services.llama-server = {
    Unit = {
      Description = "llama-server qwen3.5-9b";
      After = [ "network.target" ];
    };
    Service = {
      ExecStart = "${pkgs.llama-cpp-cuda}/bin/llama-server -m %h/models/qwen3.5-9b.gguf -ngl 99 -c 65536 -fa on --cache-type-k q8_0 --cache-type-v q8_0 --alias qwen3.5-9b --jinja --parallel 1 --host 127.0.0.1 --port 8080 --sleep-idle-seconds 900 --cache-ram 0 --presence-penalty 1.5 --temperature 1 --top-k 20 --top-p 0.95 --reasoning-budget 512";
      Restart = "always";
      RestartSec = 3;
    };
    Install.WantedBy = [ "default.target" ];
  };

  # Luciole 文件管理器（Noctalia 出品，Wayland 原生）：
  # 官方 home 模块会安装程序并把 settings 声明式写到 ~/.config/luciole/config.toml。
  # GUI「设置」的覆盖值写在 settings.toml 并优先；重置该项即可回到这里的声明值。
  imports = [ luciole.homeModules.default ];

  programs.luciole = {
    enable = true;
    settings = {
      schema_version = 1;
      browser = {
        view_mode = "grid";
        show_hidden = true;
        show_preview = true;
        preview_width = 320;
        activation_mode = "double_click";
        typing_mode = "search";
        drop_action = "menu";
        sort_by = "name";
        directories_first = true;
        terminal_command = "alacritty";
        thumbnail_policy = "local";
        confirm_permanent_deletion = true;
        single_window = false;
      };
    };
  };

  home.file.".local/share/fcitx5/rime/default.custom.yaml".text = ''
    patch:
      schema_list:
        - schema: wubi_pinyin
        - schema: luna_pinyin
  '';

  # ===========================================================================
  # WPS 中文输入修复：独立 xwayland-satellite（2026-12-13 本机实测修复）
  # ===========================================================================
  # 根因：umbriel 内置 XWayland 不激活 X11 窗口（_NET_ACTIVE_WINDOW 恒 0x0），
  #   Qt/X11 应用拿不到激活态 → fcitx5 输入上下文不接管按键 → 中文无候选框、无光标；
  #   同版本 WPS 在 niri 下正常，证明是合成器 XWayland 策略问题。
  # 做法：给 WPS 单独起 xwayland-satellite :12，桌面项 Exec 指向下面的启动器。
  # 2026-12-15 起改为声明式（原先手工放在 ~/.local/bin + ~/.local/share/applications），
  # 与 ibm 同构；switch 时旧的同名文件会改名为 *.hm-bak 保留。
  # 回退：删掉本节 + configuration.nix 里的 wpsoffice-cn，即回到裸 Exec。
  home.file.".local/bin/wps-satellite" = {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      # WPS 全家桶启动器：走独立 xwayland-satellite :12，绕开 umbriel 内置 XWayland 的焦点策略。
      # 用法：wps-satellite [wps|et|wpp|wpspdf] [文件...]（缺省 wps）
      SAT_NUM=12
      SAT_DISPLAY=:$SAT_NUM
      if ! [ -S "/tmp/.X11-unix/X$SAT_NUM" ]; then
        setsid nohup xwayland-satellite "$SAT_DISPLAY" >/tmp/xwayland-satellite-wps.log 2>&1 < /dev/null &
        for _ in ''$(seq 1 20); do
          [ -S "/tmp/.X11-unix/X$SAT_NUM" ] && break
          sleep 0.5
        done
      fi
      case "''${1:-}" in
        wps|et|wpp|wpspdf) comp="$1"; shift ;;
        *) comp=wps ;;
      esac
      export DISPLAY="$SAT_DISPLAY"
      exec "$comp" "$@"
    '';
  };
  # 五个桌面项覆盖（Exec 已指向 wps-satellite，其余字段原样）
  home.file.".local/share/applications/wps-office-wps.desktop".source = "${wpsDesktopDir}/wps-office-wps.desktop";
  home.file.".local/share/applications/wps-office-et.desktop".source = "${wpsDesktopDir}/wps-office-et.desktop";
  home.file.".local/share/applications/wps-office-wpp.desktop".source = "${wpsDesktopDir}/wps-office-wpp.desktop";
  home.file.".local/share/applications/wps-office-pdf.desktop".source = "${wpsDesktopDir}/wps-office-pdf.desktop";
  home.file.".local/share/applications/wps-office-prometheus.desktop".source = "${wpsDesktopDir}/wps-office-prometheus.desktop";

  # niri + noctalia 会话集成：确保 autostart / 启动器绑定 / noctalia.kdl 始终存在
  # 源文件位于 /etc/nixos/niri/，修改后需 nixos-rebuild switch 生效
  xdg.configFile."niri/config.kdl".source = ./niri/config.kdl;
  xdg.configFile."niri/noctalia.kdl".source = ./niri/noctalia.kdl;

  # umbriel + noctalia 会话集成：声明 umbriel 合成器配置。
  # 内容 = umbriel 包自带默认配置 + general.autostart = ["noctalia"]（登录后自动拉起 shell，
  # 否则报 "noctalia is not running"）。umbriel 支持保存热加载，但声明后文件为只读，
  # 改配置须改仓库 umbriel/config.toml 后 nixos-rebuild switch 生效。
  xdg.configFile."umbriel/config.toml".source = ./umbriel/config.toml;

  # Thunar「在此处打开终端」的首选终端设置。
  # 系统未装 xfce4-settings，exo 4.20 走回退模式：
  # TerminalEmulator 的值按 PATH 中的可执行程序名查找，故写二进制名而非 .desktop 文件。
  xdg.configFile."xfce4/helpers.rc".text = ''
    [Default]
    TerminalEmulator=alacritty
  '';

  # Thunar 右键自定义动作（声明式，GUI 增删改会写失败，改这里）：
  # 1)「unar 解压到此处」：unar 自动识别 GBK/UTF-8 文件名，解 Windows zip 零乱码。
  # 2)「压缩为 zip」：zip-here 脚本打包选中文件/目录，与 Windows 互传。
  # 3)「在此处打开终端」：Thunar 4.20 上游移除了内置右键项（改做 F4 内嵌终端面板），
  #    故用 terminal-here 脚本补回；helpers.rc 仅保留给其他 Xfce 组件使用。
  # 注意：声明后本文件为只读，Thunar GUI「配置自定义动作」的增删改会写失败。
  xdg.configFile."Thunar/uca.xml".text = ''
    <?xml version="1.0" encoding="UTF-8"?>
    <actions>
      <action>
        <name>unar 解压到此处</name>
        <icon>package-x-generic</icon>
        <unique-id>1734900000000</unique-id>
        <command>unar %F</command>
        <description>自动识别中文编码，零乱码解压</description>
        <patterns>*.zip;*.rar;*.7z;*.tar.gz;*.tgz;*.tar.zst;*.tar.bz2;*.tar.xz</patterns>
        <directories/>
        <audio-files/>
        <image-files/>
        <other-files/>
        <text-files/>
        <video-files/>
      </action>
      <action>
        <name>压缩为 zip</name>
        <icon>package-x-generic</icon>
        <unique-id>1734900000001</unique-id>
        <command>zip-here %F</command>
        <description>打包选中文件/目录为 zip（Windows 互传）</description>
        <patterns>*</patterns>
        <directories/>
        <audio-files/>
        <image-files/>
        <other-files/>
        <text-files/>
        <video-files/>
      </action>
      <action>
        <name>在此处打开终端</name>
        <icon>utilities-terminal</icon>
        <unique-id>1734900000002</unique-id>
        <command>terminal-here %d %F</command>
        <description>用 alacritty 打开终端（空白处=当前目录，右键目录=该目录）</description>
        <patterns>*</patterns>
        <directories/>
        <audio-files/>
        <image-files/>
        <other-files/>
        <text-files/>
        <video-files/>
      </action>
    </actions>
  '';

  # 文件管理器双击文本/代码文件时，在 Alacritty 里运行 Helix 打开。
  # Helix 是终端编辑器，不能直接作为 GUI 程序启动，须经终端；
  # Exec 中 %F 支持一次打开多个选中文件。
  # （生成 ~/.local/share/applications/helix.desktop）
  xdg.desktopEntries.helix = {
    type = "Application";
    name = "Helix";
    genericName = "Text Editor";
    comment = "Edit text and code in the Helix editor";
    exec = "alacritty -e hx %F";
    terminal = false;
    startupNotify = true;
    categories = [ "Utility" "TextEditor" ];
    mimeType = helixMimeTypes;
  };

  # 各 MIME 类型的默认打开方式 → 上面的 helix.desktop
  # （生成 ~/.config/mimeapps.list 的 [Default Applications] 段）
  # 注意：mimeApps 有独立开关，默认关闭，必须显式启用
  xdg.mimeApps.enable = true;
  xdg.mimeApps.defaultApplications =
    builtins.listToAttrs (map (m: {
      name = m;
      value = [ "helix.desktop" ];
    }) helixMimeTypes);

  # helix配置
  programs.helix = {
    enable = true;
    defaultEditor = true;

    # 语言服务器 / 格式化 / Wayland 剪贴板工具
    extraPackages = with pkgs; [
      nil              # Nix 语言服务器（按需由 Helix 启动）
      nixfmt           # Nix 自动格式化
      wl-clipboard     # Wayland 下与系统剪贴板同步（niri）
    ];

    settings = {
      theme = "autumn_night";

      editor = {
        line-number = "relative";
        cursorline = true;
        color-modes = true;
        true-color = true;
        bufferline = "multiple";
        mouse = false;              # 适合 niri 平铺下的键盘工作流
        auto-format = true;         # 保存时自动格式化
        default-yank-register = "+"; # y 直接复制到系统剪贴板
        completion-trigger-len = 1; # 更灵敏的智能补全
        idle-timeout = 200;

        cursor-shape = {
          insert = "bar";
          normal = "block";
          select = "underline";
        };

        lsp = {
          display-messages = true;
          display-inlay-hints = true;
        };

        indent-guides = {
          render = true;
          character = "│";
        };

        soft-wrap = {
          enable = false;
        };

        statusline = {
          left = [ "mode" "spinner" "file-name" "read-only-indicator" "file-modification-indicator" ];
          center = [ ];
          right = [ "diagnostics" "selections" "register" "position" "file-encoding" "file-line-ending" "file-type" ];
        };
      };

    };

    languages = {
      language-server.nil = {
        command = "nil";
      };

      language = [
        {
          name = "nix";
          auto-format = true;
          formatter = { command = "nixfmt"; };
          language-servers = [ "nil" ]; # 跳转定义/补全/诊断由 nil 提供，按需启动
        }
      ];
    };
  };
}
