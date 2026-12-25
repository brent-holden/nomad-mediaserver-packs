job "[[ var "job_name" . ]]" {
  region      = "[[ var "region" . ]]"
  datacenters = [[ var "datacenters" . | toJson ]]
  namespace   = "[[ var "namespace" . ]]"
  type        = "service"

  update {
    progress_deadline = "87600h"
  }

  group "unmanic" {
    restart {
      attempts = 0
      mode     = "fail"
    }

    reschedule {
      delay          = "60s"
      delay_function = "constant"
      unlimited      = true
    }

    count = 1

    volume "media-drive" {
      type            = "csi"
      source          = "[[ var "media_volume_name" . ]]"
      access_mode     = "multi-node-multi-writer"
      attachment_mode = "file-system"
    }

    volume "unmanic-config" {
      type            = "host"
      source          = "[[ var "config_volume_name" . ]]"
      access_mode     = "single-node-multi-writer"
      attachment_mode = "file-system"
    }

    network {
      mode = "host"
      port "http" {
        static = [[ var "port" . ]]
      }
    }

    task "unmanic" {
      shutdown_delay = "10s"
      kill_timeout   = "30s"

      driver = "podman"

      resources {
        cpu    = [[ var "cpu" . ]]
        memory = [[ var "memory" . ]]
      }

      config {
        image        = "[[ var "image" . ]]"
        force_pull   = true
        ports        = ["http"]
        network_mode = "host"
[[- if var "gpu_transcoding" . ]]
        devices      = [[ var "gpu_devices" . | toJson ]]
[[- end ]]
[[- if var "use_tmpfs_cache" . ]]
        tmpfs        = ["/tmp/unmanic"]
[[- end ]]
        volumes      = [
[[- if not (var "use_tmpfs_cache" .) ]]
          "[[ var "cache_path" . ]]:/tmp/unmanic",
[[- end ]]
[[- if var "gpu_transcoding" . ]]
          "/usr/lib64/dri/iHD_drv_video.so:/usr/lib/x86_64-linux-gnu/dri/iHD_drv_video.so:ro",
          "/usr/lib64/libigdgmm.so.12.9.0:/usr/lib/x86_64-linux-gnu/libigdgmm.so.12:ro",
[[- end ]]
        ]
      }

      volume_mount {
        volume      = "unmanic-config"
        destination = "/config"
      }

      volume_mount {
        volume      = "media-drive"
        destination = "/library"
      }

      template {
        data = <<EOH
TZ=[[ var "timezone" . ]]
PUID=[[ var "unmanic_uid" . ]]
PGID=[[ var "unmanic_gid" . ]]
DOCKER_IMAGE_VERSION={{- with nomadVar "[[ var "nomad_variable_path" . ]]" -}}{{ .version }}{{- end }}
EOH
        destination = "local/env_vars"
        env         = true
      }

[[- if var "register_consul_service" . ]]
      service {
        name = "[[ var "consul_service_name" . ]]"
        port = "http"

        check {
          type     = "http"
          path     = "/"
          interval = "30s"
          timeout  = "10s"
        }
      }
[[- end ]]
    }
  }
}
