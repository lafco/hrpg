{ pkgs ? import <nixpkgs> { } }:

# Ambiente de build/execução da janela própria do hrpg (`--janela`, feature
# `janela` do crate `hrpg-server`): o webview é o WebKitGTK do sistema.
#
# Uso:
#   nix-shell --run 'cargo build -p hrpg-server --features embed,janela'
#   nix-shell --run 'cargo run -p hrpg-server --features janela -- --janela'
#
# Sem `rustc`/`cargo` daqui de propósito: usa o toolchain do perfil do usuário
# (o mesmo do resto do hrpg) e não reconstrói o `target/` a cada shell.
# O `hrpg-server` sem a feature não precisa deste shell.
let
  libs = with pkgs; [
    webkitgtk_4_1
    gtk3
    libsoup_3
    librsvg
    glib
    cairo
    pango
    gdk-pixbuf
    atk
    openssl
    dbus
    xorg.libX11
    xorg.libxcb
    wayland
  ];
in
pkgs.mkShell {
  nativeBuildInputs = with pkgs; [ pkg-config ];

  buildInputs = libs;

  shellHook = ''
    # Sem isto o binário compilado aqui não acha o WebKitGTK em tempo de execução.
    export LD_LIBRARY_PATH="${pkgs.lib.makeLibraryPath libs}:''${LD_LIBRARY_PATH:-}"

    # Em NVIDIA (ou se a janela abrir preta/borrada) descomente:
    # export WEBKIT_DISABLE_DMABUF_RENDERER=1
  '';
}
