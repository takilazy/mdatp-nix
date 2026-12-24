{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.microsoft-defender;

  package = cfg.package;
  mde = "${package}/opt/microsoft/mdatp";

  installDir = "/opt/microsoft/mdatp";
  stateDir = "/var/opt/microsoft/mdatp";
  configDir = "/etc/opt/microsoft/mdatp";
  logDir = "/var/log/microsoft/mdatp";

in
{
  options.services.microsoft-defender = {
    enable = lib.mkEnableOption "Microsoft Defender for Endpoint";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ./package.nix { };
      description = "Microsoft Defender package";
    };
  };

  config = lib.mkIf cfg.enable {

    users.groups.mdatp = { };

    users.users.mdatp = {
      isSystemUser = true;
      group = "mdatp";
      createHome = false;
    };

    environment.systemPackages = [
      package
    ];

    systemd.tmpfiles.rules = [
      "d /opt/microsoft 0755 root root -"
      "d ${installDir} 0755 root root -"

      "d ${installDir}/sbin 0755 root root -"
      "L+ ${installDir}/lib - - - - ${mde}/lib"
      "L+ ${installDir}/conf - - - - ${mde}/conf"
      "L+ ${installDir}/resources - - - - ${mde}/resources"
      "L+ ${installDir}/ml_model - - - - ${mde}/ml_model"
      "L+ ${installDir}/tools - - - - ${mde}/tools"
      "L+ ${installDir}/definitions - - - - ${mde}/definitions"

      "d /var/opt/microsoft 0755 root root -"
      "d ${stateDir} 0755 root root -"
      "d /var/log/microsoft 0755 root root -"
      "d ${stateDir}/definitions.noindex 0755 root root -"

      "d ${configDir} 0755 root root -"
      "d ${configDir}/managed 0755 root root -"
      "d ${configDir}/tmp 0700 root root -"

      "d ${logDir} 0775 root mdatp -"
      "d ${installDir}/log 0775 root mdatp -"
    ];

    systemd.mounts = [
      {
        description = "Microsoft Defender immutable binaries";

        what = "${mde}/sbin";
        where = "${installDir}/sbin";

        type = "none";
        options = "bind,ro";

        unitConfig = {
          DefaultDependencies = false;
          Conflicts = "umount.target";
          Before = "umount.target";
        };

        after = [
          "local-fs.target"
          "systemd-tmpfiles-setup.service"
        ];

        requires = [
          "systemd-tmpfiles-setup.service"
        ];
      }
    ];

    systemd.services.mdatp = {
      description = "Microsoft Defender";

      after = [
        "network.target"
        "systemd-tmpfiles-setup.service"
        "opt-microsoft-mdatp-sbin.mount"
      ];

      requires = [
        "opt-microsoft-mdatp-sbin.mount"
      ];

      wantedBy = [ "multi-user.target" ];

      path = with pkgs; [
        systemd
        coreutils
        util-linux
        procps
        iproute2
        iptables
        gnugrep
        gnused
        gawk
        findutils
        bash
        kmod
      ];

      environment = {
        LD_LIBRARY_PATH = "${mde}/lib";
        LD_PRELOAD = "";
        LD_AUDIT = "";
        MALLOC_ARENA_MAX = "2";
        ENABLE_CRASHPAD = "1";
      };

      unitConfig = {
        StartLimitIntervalSec = 120;
        StartLimitBurst = 3;
      };

      preStart = ''
        set -eu

        definitions="${stateDir}/definitions.noindex"
        initial="$definitions/00000000-0000-0000-0000-000000000000"

        if [ ! -e "${stateDir}/wdavstate" ] && [ ! -e "$initial" ]; then
          echo "Initializing Microsoft Defender definitions"

          staging="$(mktemp -d "$definitions/.initial.XXXXXX")"
          trap 'rm -rf "$staging"' EXIT

          for file in \
            libmpengine.so \
            libmpengine.so.sig \
            mpavbase.vdm \
            mpasbase.vdm \
            mpavdlta.vdm \
            mpasdlta.vdm
          do
            install -m 0444 \
              "${mde}/definitions/$file" \
              "$staging/$file"
          done

          chmod 0755 "$staging"
          mv -T "$staging" "$initial"

          trap - EXIT
        fi
      '';

      serviceConfig = {
        Type = "simple";
        WorkingDirectory = "${installDir}/sbin";
        ExecStart = "${installDir}/sbin/wdavdaemon";

        NotifyAccess = "main";
        LimitNOFILE = 65536;
        Restart = "always";
        RestartSec = 5;
        Delegate = true;
        BindReadOnlyPaths = [
          "${pkgs.pam}/lib/libpam.so.0:/usr/lib/x86_64-linux-gnu/libpam.so.0"
          "${pkgs.glibc}/lib/libc.so.6:/usr/lib/x86_64-linux-gnu/libc.so.6"
          "${pkgs.systemd}/bin/systemctl:/usr/bin/systemctl"
        ];
      };
    };
  };
}
