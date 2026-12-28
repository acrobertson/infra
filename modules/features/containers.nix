{ ... }:

{
  den.aspects.containers.homeManager =
    { lib, pkgs, ... }:
    {
      services.colima.enable = pkgs.stdenv.hostPlatform.isDarwin;

      home.packages = lib.optionals pkgs.stdenv.hostPlatform.isDarwin (
        with pkgs;
        [
          unstable.container
          docker
          docker-credential-helpers
        ]
      );
    };
}
