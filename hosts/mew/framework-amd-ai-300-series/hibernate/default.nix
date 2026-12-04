{pkgs, ...}: {
  # The RTC alarm can resume mew a fraction of a second before HibernateDelaySec
  # runs out. systemd only checks whether its timer has already fired, takes
  # the early resume for a manual wakeup and stays awake.
  # https://github.com/systemd/systemd/issues/38193
  # https://github.com/systemd/systemd/pull/44650, which the patch backports to v262
  system.replaceDependencies.replacements = with pkgs; [
    {
      oldDependency = systemd;
      newDependency = systemd.overrideAttrs (oldAttrs: {
        patches = oldAttrs.patches ++ [./sleep-wait-for-timer-about-to-expire.patch];
      });
    }
  ];
  # Hibernation shrinks the image to image_size before freezing devices, and
  # on mew it then grows by up to ~4 GiB while they freeze. The final image
  # has to fit in half of RAM, and the default image_size (2/5 of RAM) leaves
  # too little room for that, so hibernate fails with ENOMEM.
  boot.kernel.sysfs.power.image_size = 8 * 1024 * 1024 * 1024;

  services.logind.settings.Login.HandleLidSwitch = "suspend-then-hibernate";
  systemd.sleep.settings.Sleep = {
    HibernateDelaySec = "3h";
  };
}
