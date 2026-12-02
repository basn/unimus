{
  callPackage,
  fetchurl,
}:

callPackage ./mk-unimus-package.nix {
  pname = "unimus";
  version = "2.10.0";
  jar = fetchurl {
    url = "https://download.unimus.net/unimus/2.10.0/Unimus.jar";
    hash = "sha256-AqnOt3+TKVZlvMWX5Kk8uAi+U83WUzGEx6BRdg0vxsI=";
  };
  jarName = "Unimus.jar";
}
