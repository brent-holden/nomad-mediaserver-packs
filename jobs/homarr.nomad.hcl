job "homarr" {
  datacenters = ["dc1"]
  namespace   = "default"
  type        = "service"

  # Keep retrying at boot even if the router/NAS is unavailable. A failed
  # deployment would otherwise stop rescheduling after 10 minutes.
  update {
    progress_deadline = "87600h"
  }

  group "homarr" {
    count = 1

    restart {
      attempts = 0
      mode     = "fail"
    }

    reschedule {
      delay          = "60s"
      delay_function = "constant"
      unlimited      = true
    }

    network {
      mode = "host"
      port "http" {
        static = 7575
      }
    }

    volume "homarr-config" {
      type            = "host"
      source          = "homarr-config"
      access_mode     = "single-node-multi-writer"
      attachment_mode = "file-system"
    }

    task "homarr" {
      shutdown_delay = "10s"
      kill_timeout   = "30s"

      driver = "podman"

      resources {
        cpu    = 300
        memory = 512
      }

      config {
        # v2.17.1. The v1->v2 migration required deleting the nine legacy
        # integration rows that v2 no longer supports (see packs/homarr
        # README); this was done on 2026-12-25 before deploying.
        image = "ghcr.io/homarr-labs/homarr:latest"
        ports = ["http"]
      }

      volume_mount {
        volume      = "homarr-config"
        destination = "/appdata"
      }

      template {
        data = <<EOH
TZ=America/New_York
PUID=1002
PGID=1001
SECRET_ENCRYPTION_KEY={{ with nomadVar "nomad/jobs/homarr" }}{{ .secret_encryption_key }}{{ end }}
EOH
        destination = "local/env_vars"
        env         = true
      }

      service {
        name = "homarr"
        port = "http"

        check {
          type     = "http"
          path     = "/"
          interval = "30s"
          timeout  = "10s"
        }
      }
    }
  }
}