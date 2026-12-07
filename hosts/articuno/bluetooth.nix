{
  # The onboard MT7927's Bluetooth sometimes hangs during setup and then stays
  # stuck across warm reboots until the board loses power.
  hardware.facter.detected.bluetooth.enable = false;
  # bluez being off doesn't stop udev loading btusb, which would still set up
  # the adapter on every boot.
  boot.blacklistedKernelModules = ["btusb"];
}
