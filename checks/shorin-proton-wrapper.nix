{ pkgs, package }:
pkgs.runCommand "shorin-proton-wrapper-steam-command-check"
  {
    nativeBuildInputs = [ pkgs.writableTmpDirAsHomeHook ];
  }
  ''
    mkdir -p "$TMPDIR/empty-system-path" "$TMPDIR/prefix/pfx" "$TMPDIR/stub"
    cat > "$TMPDIR/stub/proton" <<'EOF'
    #!${pkgs.lib.getExe pkgs.bash}
    set -euo pipefail
    case ":$PATH:" in
      *:/fake-steam-runtime/bin:*) exit 1 ;;
    esac
    command -v realpath > /dev/null
    command -v pasta > /dev/null
    command -v nsenter > /dev/null
    printf 'STUB_OK %s\n' "$*"
    EOF
    chmod +x "$TMPDIR/stub/proton"
    printf 'MZ' > "$TMPDIR/stub/test.exe"

    steam_out="$(
      env -i \
        HOME="$HOME" \
        LANG=C.UTF-8 \
        PATH="/fake-steam-runtime/bin" \
        SYSTEM_PATH="$TMPDIR/empty-system-path" \
        SHORIN_PROTON_WRAPPER_RUNTIME=0 \
        SHORIN_PROTON_WRAPPER_VCREDIST=0 \
        "${pkgs.lib.getExe package}" \
          -p "$TMPDIR/prefix" \
          --runner "$TMPDIR/stub/proton" \
          /fake-steam-runtime/steam-launch-wrapper \
          "$TMPDIR/stub/proton" \
          waitforexitandrun \
          "$TMPDIR/stub/test.exe" \
          --check-arg
    )"
    grep -Fq "STUB_OK waitforexitandrun $TMPDIR/stub/test.exe --check-arg" <<< "$steam_out"
    touch "$out"
  ''
