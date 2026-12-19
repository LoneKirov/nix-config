{
  attic-client,
  dix,
  jq,
  linkFarm,
  nh,
  symlinkJoin,
  writeShellApplication,
}:
symlinkJoin {
  name = "kanto";
  paths = [
    (writeShellApplication {
      name = "kanto";
      runtimeInputs = [attic-client dix jq nh];
      text = builtins.readFile ./kanto.bash;
    })
    # devenv lists each package's share in XDG_DATA_DIRS, and the fish its
    # hook starts loads vendor completions from there
    (linkFarm "kanto-fish-completion" {
      "share/fish/vendor_completions.d/kanto.fish" = ./kanto.fish;
    })
  ];
  meta.mainProgram = "kanto";
}
