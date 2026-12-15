{config, ...}: let
  inherit (config.lib.quadlet) mkContainer userBind userBindRo containerUid containerGid;
  host-gid = toString config.users.groups.video.gid;
in {
  virtualisation.quadlet.builds.plex.buildConfig.file = "${./Containerfile}";
  virtualisation.quadlet.containers.plex = mkContainer {
    unitConfig = {
      Description = "Plex";
    };
    containerConfig = {
      image = config.virtualisation.quadlet.builds.plex.ref;
      networks = ["host"];
      userns = "auto:gidmapping=${containerGid}:${host-gid}:1";
      environments = {
        TZ = config.time.timeZone;
        ALLOWED_NETWORKS = "10.0.1.0/24";
        PLEX_UID = containerUid;
        PLEX_GID = containerGid;
      };
      shmSize = "6G";
      devices = ["/dev/dri"];
      volumes = [
        (userBind "/srv/arr/plex/config" "/config")
        (userBind "/srv/arr/plex/optimized" "/optimized")
        (userBindRo "/srv/arr/data/media" "/data/media")
        (userBindRo "/srv/arr/data/media.old" "/data/media.old")
        # syncthing owns these files, not the user the bind helpers map
        "/srv/syncthing/folders/Patreon:/data/patreon:ro,idmap=uids=@${toString config.ids.uids.syncthing}-${containerUid}-1"
      ];
      tmpfses = ["/transcode:size=10G"];
    };
    serviceConfig = {
      TimeoutStartSec = 900;
    };
  };

  services.caddy-podman.virtualHosts."plex.kanto.casa" = ''
    reverse_proxy host.containers.internal:32400
  '';
  # Plex logs each request only with debug logging on (Settings > General)
  services.crowdsec = {
    hub.collections = ["andrebrait/plex"];
    settings.acquisitions = [
      {
        source = "file";
        filenames = ["/srv/arr/plex/config/Library/Application Support/Plex Media Server/Logs/Plex Media Server.log"];
        labels.type = "plex";
      }
    ];
  };

  networking.firewall = {
    allowedTCPPorts = [32400];
    allowedUDPPorts = [32410 32412 32413 32414]; # GDM discovery
  };
}
