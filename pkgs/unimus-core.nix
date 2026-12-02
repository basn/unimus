{
  callPackage,
  fetchurl,
}:

callPackage ./mk-unimus-package.nix {
  pname = "unimus-core";
  version = "2.10.0";
  jar = fetchurl {
    url = "https://download.unimus.net/unimus-core/2.10.0/Unimus-Core.jar";
    hash = "sha256-CVUIjoD1SkWHGFfcFBKAYzMq8GtD7KNO3Sri19WPB3s=";
  };
  jarName = "Unimus-Core.jar";
}
