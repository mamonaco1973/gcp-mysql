#!/bin/bash
# ===============================================================================
# FILE: validate.sh
# ===============================================================================
# Waits for phpMyAdmin to become reachable, then prints everything needed to
# sign in: the phpMyAdmin URL, the MySQL host it is wired to, the user and
# password, and the command to SSH to the VM.
#
# The password is read back from Secret Manager, which stays the source of
# truth. If the lookup fails, the command to read it is printed instead.
# ===============================================================================

# Enable strict shell behavior:
#   -e  Exit immediately on error
#   -u  Treat unset variables as errors
#   -o pipefail  Fail pipelines if any command fails
set -euo pipefail


# ===============================================================================
# CONFIGURATION
# ===============================================================================
PHPMYADMIN_INSTANCE_NAME="phpmyadmin-vm"
PHPMYADMIN_ZONE="us-central1-a"
MYSQL_DNS_NAME="mysql.internal.mysql-zone.local"
SECRET_NAME="mysql-credentials"

MAX_ATTEMPTS=30
SLEEP_SECONDS=30


# ===============================================================================
# RESOLVE PHPMYADMIN PUBLIC IP
# ===============================================================================
PHPMYADMIN_IP="$(gcloud compute instances describe \
  "${PHPMYADMIN_INSTANCE_NAME}" \
  --zone="${PHPMYADMIN_ZONE}" \
  --format="value(networkInterfaces[0].accessConfigs[0].natIP)")"

if [ -z "${PHPMYADMIN_IP}" ]; then
  echo "ERROR: Could not resolve phpMyAdmin public IP."
  echo "ERROR: Ensure instance '${PHPMYADMIN_INSTANCE_NAME}' exists."
  exit 1
fi

PHPMYADMIN_URL="http://${PHPMYADMIN_IP}/phpmyadmin/"


# ===============================================================================
# WAIT FOR PHPMYADMIN TO BECOME REACHABLE
# ===============================================================================
# Checks /phpmyadmin/ itself: Apache answers / with a redirect page before
# phpMyAdmin is in place.
# ===============================================================================
echo "NOTE: Waiting for phpMyAdmin to become available:"

attempt=1
until curl -sS --fail "${PHPMYADMIN_URL}" >/dev/null 2>&1; do
  if [ "${attempt}" -ge "${MAX_ATTEMPTS}" ]; then
    echo "ERROR: phpMyAdmin did not become available after" \
         "${MAX_ATTEMPTS} attempts."
    echo "ERROR: Last checked URL: ${PHPMYADMIN_URL}"
    exit 1
  fi

  echo "NOTE: phpMyAdmin not reachable yet. Retry ${attempt}/${MAX_ATTEMPTS}."
  sleep "${SLEEP_SECONDS}"
  attempt=$((attempt + 1))
done


# ===============================================================================
# READ CREDENTIALS FROM SECRET MANAGER
# ===============================================================================
# The secret is JSON {username, password}.
# ===============================================================================
read -r DB_USER DB_PASSWORD <<<"$(gcloud secrets versions access latest \
  --secret="${SECRET_NAME}" 2>/dev/null \
  | jq -r '"\(.username) \(.password)"' 2>/dev/null || true)" || true

DB_USER="${DB_USER:-sysadmin}"
DB_PASSWORD="${DB_PASSWORD:-<unavailable> - run: gcloud secrets versions \
access latest --secret=${SECRET_NAME}}"


# ===============================================================================
# OUTPUT SUMMARY
# ===============================================================================
# phpMyAdmin is wired to the MySQL host, so its sign-in form only asks for
# the username and password.
# ===============================================================================
echo ""
echo "========================================"
echo "BUILD VALIDATION RESULTS"
echo "========================================"
echo ""
printf "%-24s %s\n" "NOTE: phpMyAdmin URL:" "${PHPMYADMIN_URL}"
echo ""
printf "%-24s %s\n" "NOTE: MySQL host:"     "${MYSQL_DNS_NAME}"
printf "%-24s %s\n" "NOTE: Username:"       "${DB_USER}"
printf "%-24s %s\n" "NOTE: Password:"       "${DB_PASSWORD}"
echo ""
printf "%-24s %s\n" "NOTE: VM SSH:" \
  "gcloud compute ssh ${PHPMYADMIN_INSTANCE_NAME} --zone ${PHPMYADMIN_ZONE}"
echo ""
