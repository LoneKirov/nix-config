{lib, ...}: {
  hardware.bluetooth = {
    powerOnBoot = lib.mkDefault true;
    settings = {
      General = {
        # battery charge of connected devices
        Experimental = lib.mkDefault true;
        # faster connections, at some power cost
        FastConnectable = lib.mkDefault true;
      };
      Policy = {
        AutoEnable = lib.mkDefault true;
      };
    };
  };
}
