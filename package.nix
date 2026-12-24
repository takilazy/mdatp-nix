{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  acl,
  libcap,
  elfutils,
  libuuid,
  zlib,
  xz,
  sqlite,
  systemd,
}:

let
  sources = builtins.fromJSON (builtins.readFile ./sources.json);
  source = sources.${stdenv.hostPlatform.system};
in

stdenv.mkDerivation rec {
  pname = "mdatp";
  inherit (sources) version;

  src = fetchurl {
    inherit (source) url hash;
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
  ];

  buildInputs = [
    stdenv.cc.cc.lib
    acl
    libcap
    elfutils
    libuuid
    zlib
    xz
    sqlite
    systemd
  ];

  dontUnpack = true;
  dontBuild = true;
  dontStrip = true;
  dontPatchELF = true;

  installPhase = ''
        runHook preInstall

        dpkg-deb -x "$src" unpacked

        mkdir -p "$out/opt/microsoft" "$out/bin"

        cp -a unpacked/opt/microsoft/mdatp \
          "$out/opt/microsoft/"

    cat > "$out/bin/mdatp" <<'EOF'
    #!${stdenv.shell}
    exec /opt/microsoft/mdatp/sbin/wdavdaemonclient "$@"
    EOF

    chmod 0755 "$out/bin/mdatp"

        runHook postInstall
  '';

  preFixup = ''
    mde="$out/opt/microsoft/mdatp"

    pushd "$mde/lib"

    ln -sfn libpcre2-8.so libpcre2-8.so.0
    ln -sfn libpcre2-posix.so.3.0.4 libpcre2-posix.so.3
    ln -sfn libnfnetlink.so.0.2.0 libnfnetlink.so.0
    ln -sfn libnetfilter_queue.so.1.5.0 libnetfilter_queue.so.1
    ln -sfn libmnl.so.0.2.0 libmnl.so.0
    ln -sfn libffi.so.8.1.0 libffi.so.8
    ln -sfn libglib-2.0.so.0.7302.0 libglib-2.0.so.0
    ln -sfn libz.so.1.2.13 libz.so.1

    popd

    addAutoPatchelfSearchPath "$mde/lib"
    addAutoPatchelfSearchPath "$mde/sbin"
  '';

  meta = {
    description = "Microsoft Defender for Endpoint";
    homepage = "https://www.microsoft.com/security";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "mdatp";
  };
}
