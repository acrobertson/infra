{
  den,
  inputs,
  lib,
  ...
}:
{
  imports = [ inputs.den.flakeModule ];

  # User aspects keep host-class content on their host's aspects instead of
  # relying on Den's transition default (#694), which ends 2027-01-01.
  den.migrations.user-host-content.acknowledged = true;

  # All hosts integrate Home Manager into their OS activation:
  # one output and one switch per host covers both system and home. Hosts
  # opting out override per host, e.g.
  #   den.hosts.<system>.<host>.users.<user>.classes = [ "user" ];
  den.schema.user.classes = lib.mkDefault [
    "user"
    "homeManager"
  ];
}
