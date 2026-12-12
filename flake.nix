{
  description = "Fluff Linux App Center";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }: {
    packages = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
        kde = pkgs.kdePackages;
      in {
        default = pkgs.rustPlatform.buildRustPackage {
          pname = "flufflinux-appcenter";
          version = pkgs.lib.trim (builtins.readFile ./VERSION);
          src = self;
          cargoLock.lockFile = ./Cargo.lock;

          nativeBuildInputs = [ pkgs.pkg-config kde.wrapQtAppsHook ];
          buildInputs = with kde; [
            qtbase qtdeclarative qtsvg qtwayland
            kcoreaddons kwindowsystem kjobwidgets kstatusnotifieritem kiconthemes
            kirigami qqc2-desktop-style
            pkgs.flatpak pkgs.ostree pkgs.glib
          ];

          # build.rs assumes these Frameworks share a single include prefix.
          env.NIX_CFLAGS_COMPILE = builtins.concatStringsSep " " [
            "-I${kde.kjobwidgets.dev}/include/KF6/KJobWidgets"
            "-I${kde.kstatusnotifieritem.dev}/include/KF6/KStatusNotifierItem"
            "-I${kde.kiconthemes.dev}/include/KF6/KIconThemes"
          ];

          postPatch = ''
            substituteInPlace src/backend/{process,source_removal,manager/apps}.rs \
              --replace-fail /usr/bin/flatpak ${pkgs.flatpak}/bin/flatpak
            substituteInPlace src/backend/process.rs \
              --replace-fail /usr/bin/sleep ${pkgs.coreutils}/bin/sleep
            substituteInPlace src/backend/repositories.rs \
              --replace-fail 'Command::new("/usr/bin/pkexec")' \
              'Command::new(if Path::new("/run/wrappers/bin/pkexec").exists() { "/run/wrappers/bin/pkexec" } else { "/usr/bin/pkexec" })'
          '';

          cargoTestFlags = [ "--lib" "--bins" ];
          installPhase = ''
            runHook preInstall
            ln -s ${pkgs.stdenv.hostPlatform.rust.rustcTarget}/release target/release
            make install DESTDIR=/ PREFIX="$out" SYSCONFDIR="$out/etc" EXCLUSIONS_FILE=data/exclusions.conf
            runHook postInstall
          '';

          dontWrapQtApps = true;
          postFixup = ''
            wrapQtApp "$out/bin/flufflinux-appcenter" --prefix PATH : ${pkgs.gzip}/bin
          '';

          meta.mainProgram = "flufflinux-appcenter";
        };
      });
  };
}
