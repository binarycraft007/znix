{ pkgs, llvmPackages }:

let
  clangMajor = pkgs.lib.versions.major llvmPackages.clang-unwrapped.version;
  clangResourceDir = "${llvmPackages.clang-unwrapped.lib}/lib/clang/${clangMajor}";
in
{
  inherit clangResourceDir;
  targetCC = target: "clang -target ${target} -resource-dir=${clangResourceDir}";

  mkHostCFlags = extraIncludes:
    let
      incFlags = pkgs.lib.concatMapStringsSep " " (p: "-I${p}/include") extraIncludes;
    in
    "-isystem ${clangResourceDir}/include -isystem ${pkgs.glibc.dev}/include -isystem ${pkgs.linuxHeaders}/include ${incFlags}";

  mkHostLdFlags = extraLibs:
    let
      libFlags = pkgs.lib.concatMapStringsSep " " (p: "-L${p}/lib") extraLibs;
    in
    "-B${pkgs.glibc}/lib -B${pkgs.gcc.cc}/lib/gcc/x86_64-unknown-linux-gnu/${pkgs.gcc.cc.version} -L${pkgs.glibc}/lib -L${pkgs.gcc.cc}/lib/gcc/x86_64-unknown-linux-gnu/${pkgs.gcc.cc.version} -L${pkgs.gcc.cc.lib}/lib ${libFlags} -Wl,-dynamic-linker,${pkgs.glibc}/lib/ld-linux-x86-64.so.2 -fuse-ld=lld";
}
