[[- if var "enable_update" . ]]
job "[[ var "job_name" . ]]-update" {
  region      = "[[ var "region" . ]]"
  datacenters = [[ var "datacenters" . | toJson ]]
  namespace   = "[[ var "namespace" . ]]"
  type        = "batch"

  periodic {
    crons            = ["[[ var "update_cron_schedule" . ]]"]
    time_zone        = "[[ var "timezone" . ]]"
    prohibit_overlap = true
  }

  group "update" {
    count = 1

    restart {
      attempts = 2
      interval = "5m"
      delay    = "30s"
      mode     = "fail"
    }

    reschedule {
      attempts  = 0
      unlimited = false
    }

    task "fetch-version" {
      driver = "podman"

      config {
        image = "docker.io/debian:bookworm-slim"
        args  = ["/bin/sh", "-c", "sleep 1 && /bin/sh /local/update-fileflows-version.sh"]
      }

      template {
        data = <<EOF
#!/bin/sh
set -e

echo "Starting FileFlows version update job..."

# Install required tools
apt-get update -qq && apt-get install -y -qq curl jq unzip >/dev/null 2>&1

# Fetch latest stable container version from Docker Hub.
# Only numeric YY.MM(.N) tags - never 'latest', 'preview' or 'modded'.
# sort -V picks the highest version, not the most recently pushed tag (an
# older tag that is re-pushed must not look like the newest release).
TAG=$(curl -s "https://hub.docker.com/v2/repositories/revenz/fileflows/tags?page_size=100" | \
  jq -r '.results[].name' | \
  grep -E '^[0-9]+\.[0-9]+(\.[0-9]+)?$' | \
  sort -V | \
  tail -1)

if [ -z "$TAG" ]; then
  echo "Error: Failed to find stable container tag from Docker Hub"
  exit 1
fi

echo "Latest revenz/fileflows tag: $TAG"

# Fetch and install Nomad CLI
NOMAD_VERSION=$(curl -s https://checkpoint-api.hashicorp.com/v1/check/nomad | jq -r '.current_version')
curl -sL "https://releases.hashicorp.com/nomad/${NOMAD_VERSION}/nomad_${NOMAD_VERSION}_linux_amd64.zip" -o /tmp/nomad.zip
unzip -q /tmp/nomad.zip -d /tmp/
chmod +x /tmp/nomad

VAR_PATH="[[ var "nomad_variable_path" . ]]"
JOB_NAME="[[ var "job_name" . ]]"

# The image tag currently deployed in the running job is the source of truth
CURRENT_TAG=$(/tmp/nomad job inspect "$JOB_NAME" | \
  jq -r '.Job.TaskGroups[].Tasks[].Config.image' | \
  sed 's/.*://')

echo "Currently deployed tag: $CURRENT_TAG"

# Running application version. The web UI needs no API token, so this works
# even when the REST API is locked down. Consul DNS works from any node;
# localhost and the node hostname are fallbacks.
RUNNING_APP_VERSION=""
for url in "http://fileflows.service.consul:5000/" "http://localhost:5000/" "http://polaris.lan.eventide.network:5000/"; do
  RUNNING_APP_VERSION=$(curl -s -m 10 "$url" | \
    grep -o 'meta name="app-version" content="[^"]*"' | \
    sed 's/.*content="//;s/"//' | head -1 || true)
  if [ -n "$RUNNING_APP_VERSION" ]; then break; fi
done
echo "Running application version: $RUNNING_APP_VERSION"

# Latest released application version from the official news feed. Only
# stable "Version YY.MM.N" titles - never previews.
LATEST_APP_VERSION=$(curl -s -m 15 "https://fileflows.com/news/feed.json" | \
  jq -r '.items[].title' 2>/dev/null | \
  grep -E '^Version [0-9]+\.[0-9]+\.[0-9]+$' | \
  head -1 | \
  grep -oE '[0-9]+\.[0-9]+\.[0-9]+' || true)
echo "Latest released application version: $LATEST_APP_VERSION"

# Preserve rollback info from the existing variable
EXISTING=$(/tmp/nomad var get -out=json "$VAR_PATH" 2>/dev/null | sed -n '1,/^}/p')
PREV_VERSION=$(printf '%s' "$EXISTING" | jq -r '.Items.previous_version // empty' 2>/dev/null || true)
PREV_APP_VERSION=$(printf '%s' "$EXISTING" | jq -r '.Items.previous_app_version // empty' 2>/dev/null || true)

# Values to record when there is nothing new to apply
APP_VERSION_TO_RECORD="$LATEST_APP_VERSION"
if [ -z "$APP_VERSION_TO_RECORD" ]; then APP_VERSION_TO_RECORD="$RUNNING_APP_VERSION"; fi
PREV_VERSION_TO_RECORD="$PREV_VERSION"
if [ -z "$PREV_VERSION_TO_RECORD" ]; then PREV_VERSION_TO_RECORD="$CURRENT_TAG"; fi

# A new YY.MM tag is a full upgrade. A newer app version under the same tag
# is a patch release: the tag is re-pushed, so re-submitting the job cannot
# pull it (force_pull is off).
UPDATE_KIND="none"
if [ "$TAG" != "$CURRENT_TAG" ]; then
  UPDATE_KIND="tag"
elif [ -n "$LATEST_APP_VERSION" ] && [ -n "$RUNNING_APP_VERSION" ]; then
  case "$RUNNING_APP_VERSION" in
    "$LATEST_APP_VERSION"|"$LATEST_APP_VERSION".*) ;;
    *)
      HIGHER=$(printf '%s\n%s\n' "$RUNNING_APP_VERSION" "$LATEST_APP_VERSION" | sort -V | tail -1)
      if [ "$HIGHER" = "$LATEST_APP_VERSION" ]; then UPDATE_KIND="patch"; fi
      ;;
  esac
fi

if [ "$UPDATE_KIND" = "none" ]; then
  echo "Already up to date, nothing to do."
  /tmp/nomad var put -force "$VAR_PATH" \
    version="$TAG" \
    app_version="$APP_VERSION_TO_RECORD" \
    running_app_version="$RUNNING_APP_VERSION" \
    previous_version="$PREV_VERSION_TO_RECORD" \
    previous_app_version="$PREV_APP_VERSION"
  exit 0
fi

if [ "$UPDATE_KIND" = "patch" ]; then
  echo "Patch release available: app $RUNNING_APP_VERSION -> $LATEST_APP_VERSION (image tag $TAG is re-pushed)"
  /tmp/nomad var put -force "$VAR_PATH" \
    version="$TAG" \
    app_version="$LATEST_APP_VERSION" \
    running_app_version="$RUNNING_APP_VERSION" \
    previous_version="$PREV_VERSION_TO_RECORD" \
    previous_app_version="$RUNNING_APP_VERSION"
  echo "Patch releases re-use the same image tag, so auto-apply cannot pull them."
  echo "To apply on the FileFlows host:"
  echo "  sudo podman pull docker.io/revenz/fileflows:$TAG"
  echo "  nomad job restart $JOB_NAME"
  exit 0
fi

echo "New version available: $CURRENT_TAG -> $TAG"

# Record the new version and the previous ones (for rollback)
/tmp/nomad var put -force "$VAR_PATH" \
  version="$TAG" \
  app_version="$LATEST_APP_VERSION" \
  running_app_version="$RUNNING_APP_VERSION" \
  previous_version="$CURRENT_TAG" \
  previous_app_version="$RUNNING_APP_VERSION"
echo "Updated Nomad variable $VAR_PATH: version=$TAG previous_version=$CURRENT_TAG"

AUTO_APPLY="[[ var "auto_apply_update" . ]]"
if [ "$AUTO_APPLY" != "true" ]; then
  echo "auto_apply_update is false - NOT applying. To upgrade, redeploy the fileflows pack with:"
  echo "  nomad-pack run packs/fileflows --name=fileflows -var image=docker.io/revenz/fileflows:$TAG"
  echo "To roll back if an upgrade breaks: use previous_version from the Nomad variable."
  exit 0
fi

echo "Applying new image tag by re-submitting the running job spec..."
/tmp/nomad job inspect "$JOB_NAME" | \
  jq --arg image "docker.io/revenz/fileflows:$TAG" '.Job.TaskGroups[].Tasks[].Config.image = $image' | \
  /tmp/nomad job run -

echo "Submitted job with image docker.io/revenz/fileflows:$TAG"
EOF
        destination = "local/update-fileflows-version.sh"
        perms       = "0755"
      }

      env {
        NOMAD_ADDR = "http://${attr.unique.network.ip-address}:4646"
      }

      resources {
        cpu    = 200
        memory = 256
      }
    }
  }
}
[[- end ]]
