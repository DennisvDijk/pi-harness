{ stdenvNoCC, bash }:
stdenvNoCC.mkDerivation {
  pname = "pi-harness";
  version = "0.1.0";
  src = ./..;
  nativeBuildInputs = [ bash ];
  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin $out/share/pi-harness
    cp -a agent core profiles sandbox container workspace-template project-template \
      docs bin harness test selftest.sh install.sh versions.env evals deploy \
      $out/share/pi-harness/
    chmod -R a+rX $out/share/pi-harness
    cat > $out/bin/pi-harness <<EOF
#!/bin/sh
export PI_HARNESS_NIX=1
export HARNESS_SHARE=$out/share/pi-harness
export HARNESS_CORE_DIR=$out/share/pi-harness/core
exec ${bash}/bin/bash $out/share/pi-harness/bin/pi-harness "\$@"
EOF
    chmod 755 $out/bin/pi-harness
    runHook postInstall
  '';
}
