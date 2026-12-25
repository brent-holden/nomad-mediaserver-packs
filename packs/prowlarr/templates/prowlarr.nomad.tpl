job "[[ var "job_name" . ]]" {
  region      = "[[ var "region" . ]]"
  datacenters = [[ var "datacenters" . | toJson ]]
  namespace   = "[[ var "namespace" . ]]"
  type        = "service"

  update {
    progress_deadline = "87600h"
  }

  group "prowlarr" {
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

    volume "prowlarr-config" {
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

    task "prowlarr" {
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
      }

      volume_mount {
        volume      = "prowlarr-config"
        destination = "/config"
      }

      template {
        data = <<EOH
TZ=[[ var "timezone" . ]]
PUID=[[ var "prowlarr_uid" . ]]
PGID=[[ var "prowlarr_gid" . ]]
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
          path     = "/ping"
          interval = "30s"
          timeout  = "10s"
        }
      }
[[- end ]]
    }
  }
}
